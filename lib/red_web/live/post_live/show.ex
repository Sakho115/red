defmodule RedWeb.PostLive.Show do
  @moduledoc """
  Post detail view with visibility/block checks, poll voting, author editing/deletion,
  quote reposting, and 3-level nested comment replies.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Notifications
  alias Red.Social.Timeline
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns[:current_user]

    {:ok,
     socket
     |> assign(:page_title, "Post")
     |> assign(:post, nil)
     |> assign(:access_error, nil)
     |> assign(:comments, [])
     |> assign(:editing?, false)
     |> assign(:quoting?, false)
     |> assign(:replying_to_id, nil)
     |> assign(:comment_form, to_form(%{"body" => ""}, as: :comment))
     |> assign(:reply_form, to_form(%{"body" => ""}, as: :reply))
     |> assign(:edit_form, nil)
     |> assign(:quote_form, to_form(%{"body" => ""}, as: :quote))
     |> assign(:unread_count, if(user, do: Notifications.get_unread_count(user.id), else: 0))}
  end

  @impl true
  def handle_params(%{"id" => post_id} = params, _uri, socket) do
    viewer = socket.assigns[:current_user]
    viewer_id = viewer && viewer.id

    case Timeline.get_post_for_viewer(post_id, viewer_id) do
      {:ok, post} ->
        if connected?(socket) do
          Timeline.subscribe_post(post.id)
        end

        comments = Timeline.list_post_comments(post.id)
        is_author? = viewer_id == post.user_id

        {:noreply,
         socket
         |> assign(:page_title, "@#{post.user.username}'s post")
         |> assign(:post, post)
         |> assign(:access_error, nil)
         |> assign(:comments, comments)
         |> assign(:editing?, is_author? and params["edit"] == "1")
         |> assign(:quoting?, not is_nil(viewer) and params["quote"] == "1")
         |> assign(:edit_form, to_form(Timeline.change_post(post)))}

      {:error, reason} ->
        {:noreply,
         socket
         |> assign(:post, nil)
         |> assign(:access_error, reason)}
    end
  end

  @impl true
  def handle_event("toggle_edit", _params, socket) do
    post = socket.assigns.post
    current = socket.assigns[:current_user]

    if current && post && current.id == post.user_id do
      {:noreply, assign(socket, :editing?, !socket.assigns.editing?)}
    else
      {:noreply, put_flash(socket, :error, "Only the author can edit this post.")}
    end
  end

  def handle_event("save_edit", %{"post" => params}, socket) do
    post = socket.assigns.post
    current = socket.assigns[:current_user]

    case current && Timeline.update_post_authorized(post, current.id, params) do
      {:ok, updated} ->
        {:ok, reloaded} = Timeline.get_post_for_viewer(updated.id, current.id)

        {:noreply,
         socket
         |> assign(:post, reloaded)
         |> assign(:editing?, false)
         |> assign(:edit_form, to_form(Timeline.change_post(reloaded)))
         |> put_flash(:info, "Post updated.")}

      {:error, %Ecto.Changeset{} = cs} ->
        {:noreply, assign(socket, :edit_form, to_form(cs))}

      _ ->
        {:noreply, put_flash(socket, :error, "Not authorized to edit this post.")}
    end
  end

  def handle_event("delete_post", %{"id" => _post_id}, socket) do
    post = socket.assigns.post
    current = socket.assigns[:current_user]

    case current && Timeline.delete_post_authorized(post, current) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Post deleted.")
         |> push_navigate(to: ~p"/")}

      _ ->
        {:noreply, put_flash(socket, :error, "You are not authorized to delete this post.")}
    end
  end

  def handle_event("toggle_quote", _params, socket) do
    if socket.assigns[:current_user] do
      {:noreply, assign(socket, :quoting?, !socket.assigns.quoting?)}
    else
      {:noreply, put_flash(socket, :error, "Sign in to quote this post.")}
    end
  end

  def handle_event("submit_quote", %{"quote" => %{"body" => body}}, socket) do
    current = socket.assigns[:current_user]
    post = socket.assigns.post

    case current &&
           Timeline.quote_post(current.id, post.id, %{"body" => body, "visibility" => "public"}) do
      {:ok, quote_post} ->
        {:noreply,
         socket
         |> put_flash(:info, "Quote post published.")
         |> push_navigate(to: ~p"/posts/#{quote_post.id}")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not publish quote post.")}
    end
  end

  def handle_event("create_comment", %{"comment" => %{"body" => body}}, socket) do
    submit_comment(socket, body, nil)
  end

  def handle_event("start_reply", %{"parent-id" => parent_id}, socket) do
    {:noreply,
     socket
     |> assign(:replying_to_id, parent_id)
     |> assign(:reply_form, to_form(%{"body" => ""}, as: :reply))}
  end

  def handle_event("cancel_reply", _params, socket) do
    {:noreply, assign(socket, :replying_to_id, nil)}
  end

  def handle_event("create_reply", %{"reply" => %{"body" => body}}, socket) do
    submit_comment(socket, body, socket.assigns.replying_to_id)
  end

  def handle_event("delete_comment", %{"id" => comment_id}, socket) do
    current = socket.assigns[:current_user]
    post = socket.assigns.post

    case current && Timeline.delete_post_comment(comment_id, current) do
      {:ok, _} ->
        {:ok, reloaded} = Timeline.get_post_for_viewer(post.id, current.id)

        {:noreply,
         socket
         |> assign(:post, reloaded)
         |> assign(:comments, Timeline.list_post_comments(post.id))
         |> put_flash(:info, "Comment removed.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Not authorized to delete this comment.")}
    end
  end

  def handle_event("toggle_like", %{"id" => post_id}, socket) do
    current = socket.assigns[:current_user]

    if current do
      _ = Timeline.toggle_reaction(post_id, current.id, "like")
      {:ok, reloaded} = Timeline.get_post_for_viewer(post_id, current.id)
      {:noreply, assign(socket, :post, reloaded)}
    else
      {:noreply, put_flash(socket, :error, "Sign in to react.")}
    end
  end

  def handle_event("vote_poll", %{"id" => post_id, "option" => opt_str}, socket) do
    current = socket.assigns[:current_user]

    with true <- not is_nil(current),
         {idx, ""} <- Integer.parse(opt_str),
         {:ok, _vote} <- Timeline.vote_poll(post_id, current.id, idx) do
      {:ok, reloaded} = Timeline.get_post_for_viewer(post_id, current.id)

      {:noreply,
       socket
       |> assign(:post, reloaded)
       |> put_flash(:info, "Vote recorded.")}
    else
      false ->
        {:noreply, put_flash(socket, :error, "Sign in to vote.")}

      {:error, :poll_expired} ->
        {:noreply, put_flash(socket, :error, "This poll has closed.")}

      _ ->
        {:noreply, put_flash(socket, :error, "You have already voted on this poll.")}
    end
  end

  def handle_event("repost", %{"id" => post_id}, socket) do
    current = socket.assigns[:current_user]

    case current && Timeline.repost_post(current.id, post_id) do
      {:ok, _} ->
        {:ok, reloaded} = Timeline.get_post_for_viewer(post_id, current.id)
        {:noreply, socket |> assign(:post, reloaded) |> put_flash(:info, "Reposted.")}

      {:error, :already_reposted} ->
        {:noreply, put_flash(socket, :info, "Already reposted.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not repost.")}
    end
  end

  def handle_event("pin_post", %{"id" => post_id}, socket) do
    current = socket.assigns[:current_user]

    case current && Accounts.pin_post_for_user(current, post_id) do
      {:ok, updated_user} ->
        {:noreply,
         socket
         |> assign(:current_user, updated_user)
         |> put_flash(:info, "Pinned post to your profile.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not pin post.")}
    end
  end

  def handle_event("toggle_bookmark", %{"id" => post_id}, socket) do
    current = socket.assigns[:current_user]

    case current && Timeline.toggle_bookmark(post_id, current.id) do
      {:ok, :bookmarked, _} -> {:noreply, put_flash(socket, :info, "Saved to bookmarks.")}
      {:ok, :removed, _} -> {:noreply, put_flash(socket, :info, "Removed from bookmarks.")}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("request_ipfs_pin", %{"id" => post_id}, socket) do
    current = socket.assigns[:current_user]

    case current && Red.Repo.get(Red.Social.Post, post_id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Post not found.")}

      false ->
        {:noreply, put_flash(socket, :error, "Sign in to manage IPFS pinning.")}

      %Red.Social.Post{user_id: owner_id} when owner_id != current.id ->
        {:noreply, put_flash(socket, :error, "You can only pin your own posts.")}

      post ->
        case Timeline.request_post_ipfs_pin(post) do
          {:ok, _} ->
            {:noreply, put_flash(socket, :info, "Queued for IPFS pinning.")}

          {:error, :ipfs_not_configured} ->
            {:noreply, put_flash(socket, :error, "IPFS not configured.")}

          {:error, :private_post_not_pinned} ->
            {:noreply, put_flash(socket, :error, "Private posts are not pinned.")}

          _ ->
            {:noreply, put_flash(socket, :error, "Could not queue IPFS pin.")}
        end
    end
  end

  def handle_event("report_post", %{"id" => post_id}, socket) do
    current = socket.assigns[:current_user]

    if current do
      _ =
        Timeline.create_report(%{
          reporter_id: current.id,
          target_type: "post",
          target_id: post_id,
          reason: "Reported from post detail view"
        })

      {:noreply, put_flash(socket, :info, "Report submitted for moderator review.")}
    else
      {:noreply, socket}
    end
  end

  def handle_event("hide_post", %{"id" => post_id}, socket) do
    if current = socket.assigns[:current_user] do
      _ = Timeline.hide_post(post_id, current.id)
      {:noreply, socket |> put_flash(:info, "Post hidden.") |> push_navigate(to: ~p"/")}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info({:comment_created, _comment}, socket) do
    post = socket.assigns.post
    viewer_id = socket.assigns[:current_user] && socket.assigns.current_user.id

    if post do
      {:ok, reloaded} = Timeline.get_post_for_viewer(post.id, viewer_id)

      {:noreply,
       socket
       |> assign(:post, reloaded)
       |> assign(:comments, Timeline.list_post_comments(post.id))}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:post_updated, _}, socket) do
    post = socket.assigns.post
    viewer_id = socket.assigns[:current_user] && socket.assigns.current_user.id

    if post do
      case Timeline.get_post_for_viewer(post.id, viewer_id) do
        {:ok, reloaded} -> {:noreply, assign(socket, :post, reloaded)}
        _ -> {:noreply, assign(socket, :post, nil)}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  defp submit_comment(socket, body, parent_id) do
    current = socket.assigns[:current_user]
    post = socket.assigns.post

    cond do
      is_nil(current) ->
        {:noreply, put_flash(socket, :error, "Sign in to reply.")}

      true ->
        case Timeline.create_post_comment(%{
               post_id: post.id,
               user_id: current.id,
               parent_id: parent_id,
               body: body
             }) do
          {:ok, _comment} ->
            {:ok, reloaded} = Timeline.get_post_for_viewer(post.id, current.id)

            {:noreply,
             socket
             |> assign(:post, reloaded)
             |> assign(:comments, Timeline.list_post_comments(post.id))
             |> assign(:replying_to_id, nil)
             |> assign(:comment_form, to_form(%{"body" => ""}, as: :comment))
             |> assign(:reply_form, to_form(%{"body" => ""}, as: :reply))
             |> put_flash(:info, "Reply posted.")}

          {:error, :max_reply_depth} ->
            {:noreply,
             put_flash(
               socket,
               :error,
               "Maximum reply depth reached (3 levels). Reply to an earlier comment."
             )}

          {:error, _} ->
            {:noreply, put_flash(socket, :error, "Reply cannot be blank.")}
        end
    end
  end

  defp build_comment_tree(comments) do
    by_parent = Enum.group_by(comments, & &1.parent_id)
    roots = Map.get(by_parent, nil, [])
    attach_children(roots, by_parent, 1)
  end

  defp attach_children(nodes, by_parent, depth) do
    Enum.map(nodes, fn node ->
      children = Map.get(by_parent, node.id, [])
      %{comment: node, depth: depth, children: attach_children(children, by_parent, depth + 1)}
    end)
  end

  attr :node, :map, required: true
  attr :current_user, :map, default: nil
  attr :post, :map, required: true
  attr :replying_to_id, :string, default: nil
  attr :reply_form, :any, required: true

  defp comment_thread(assigns) do
    can_delete? =
      not is_nil(assigns.current_user) and
        (assigns.current_user.id == assigns.node.comment.user_id or
           assigns.current_user.id == assigns.post.user_id or
           assigns.current_user.role in ["admin", "moderator"])

    assigns = assign(assigns, :can_delete?, can_delete?)

    ~H"""
    <div id={"comment-#{@node.comment.id}"} class="space-y-3">
      <div class="red-surface rounded-xl p-4 space-y-2">
        <div class="flex items-center justify-between gap-2 text-xs">
          <div class="flex items-center gap-2 min-w-0">
            <.link
              navigate={~p"/u/#{@node.comment.user.username}"}
              class="font-semibold text-[var(--color-text)] hover:underline"
            >
              {@node.comment.user.display_name || @node.comment.user.username}
            </.link>
            <span class="text-[var(--color-text-subtle)]">@{@node.comment.user.username}</span>
            <span class="text-[var(--color-text-subtle)]">
              · {Calendar.strftime(@node.comment.inserted_at, "%b %d · %H:%M")}
            </span>
          </div>

          <div class="flex items-center gap-2">
            <%= if @current_user && @node.depth < 3 do %>
              <button
                type="button"
                phx-click="start_reply"
                phx-value-parent-id={@node.comment.id}
                class="text-xs font-medium text-[var(--color-primary)] hover:underline cursor-pointer"
              >
                Reply
              </button>
            <% end %>
            <%= if @can_delete? do %>
              <button
                type="button"
                phx-click="delete_comment"
                phx-value-id={@node.comment.id}
                class="text-xs text-[var(--color-danger)] hover:underline cursor-pointer"
              >
                Delete
              </button>
            <% end %>
          </div>
        </div>

        <p class="text-sm text-[var(--color-text)] whitespace-pre-wrap break-words">
          {@node.comment.body}
        </p>

        <%= if @replying_to_id == @node.comment.id do %>
          <.form
            for={@reply_form}
            id="reply-comment-form"
            phx-submit="create_reply"
            class="pt-2 space-y-2"
          >
            <.input
              field={@reply_form[:body]}
              type="textarea"
              placeholder={"Replying to @#{@node.comment.user.username}..."}
              required
            />
            <div class="flex justify-end gap-2">
              <button
                type="button"
                phx-click="cancel_reply"
                class="red-btn-secondary px-3 py-1.5 text-xs cursor-pointer"
              >
                Cancel
              </button>
              <button type="submit" class="red-btn-primary px-3.5 py-1.5 text-xs cursor-pointer">
                Reply
              </button>
            </div>
          </.form>
        <% end %>
      </div>

      <%= if @node.children != [] do %>
        <div class="pl-4 sm:pl-6 border-l-2 border-[var(--color-border)] space-y-3">
          <%= for child <- @node.children do %>
            <.comment_thread
              node={child}
              current_user={@current_user}
              post={@post}
              replying_to_id={@replying_to_id}
              reply_form={@reply_form}
            />
          <% end %>
        </div>
      <% end %>
    </div>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <%= if @current_user do %>
          <RedWeb.Sidebar.render
            current_user={@current_user}
            active_tab={:home}
            unread_count={@unread_count}
          />
        <% end %>

        <div class="flex-1 min-w-0 max-w-3xl mx-auto px-4 sm:px-6 py-6 space-y-6">
          <div class="flex items-center justify-between gap-2">
            <.link
              navigate={~p"/"}
              class="inline-flex items-center gap-1.5 text-xs font-medium text-[var(--color-text-muted)] hover:text-[var(--color-text)]"
            >
              <.icon name="hero-arrow-left" class="w-4 h-4" />
              <span>Back to feed</span>
            </.link>
            <%= if is_nil(@current_user) do %>
              <.link navigate={~p"/sign-in"} class="red-btn-primary px-3 py-1.5 text-xs">
                Sign in
              </.link>
            <% end %>
          </div>

          <%= if @access_error || is_nil(@post) do %>
            <DesignSystem.empty_state
              icon="hero-lock-closed"
              title="Post unavailable"
              description="This post was deleted, belongs to a private audience, or is hidden from your account."
            />
          <% else %>
            <DesignSystem.social_post_card
              id={"detail-post-#{@post.id}"}
              post={@post}
              current_user={@current_user}
            />

            <%= if @editing? && @edit_form do %>
              <.form
                for={@edit_form}
                id="edit-post-form"
                phx-submit="save_edit"
                class="red-surface rounded-xl p-5 space-y-3"
              >
                <h2 class="text-sm font-semibold">Edit post</h2>
                <.input field={@edit_form[:body]} type="textarea" label="Post content" required />
                <.input
                  field={@edit_form[:visibility]}
                  type="select"
                  label="Visibility"
                  options={[
                    {"Public", "public"},
                    {"Followers only", "followers"},
                    {"Private", "private"}
                  ]}
                />
                <div class="flex justify-end gap-2">
                  <button
                    type="button"
                    phx-click="toggle_edit"
                    class="red-btn-secondary px-3.5 py-2 text-xs cursor-pointer"
                  >
                    Cancel
                  </button>
                  <button type="submit" class="red-btn-primary px-4 py-2 text-xs cursor-pointer">
                    Save changes
                  </button>
                </div>
              </.form>
            <% end %>

            <%= if @quoting? do %>
              <.form
                for={@quote_form}
                id="quote-post-form"
                phx-submit="submit_quote"
                class="red-surface rounded-xl p-5 space-y-3"
              >
                <h2 class="text-sm font-semibold">Quote post</h2>
                <.input
                  field={@quote_form[:body]}
                  type="textarea"
                  placeholder="Add your commentary..."
                  required
                />
                <div class="flex justify-end gap-2">
                  <button
                    type="button"
                    phx-click="toggle_quote"
                    class="red-btn-secondary px-3.5 py-2 text-xs cursor-pointer"
                  >
                    Cancel
                  </button>
                  <button type="submit" class="red-btn-primary px-4 py-2 text-xs cursor-pointer">
                    Publish quote
                  </button>
                </div>
              </.form>
            <% end %>

            <%= if @current_user do %>
              <.form
                for={@comment_form}
                id="post-comment-form"
                phx-submit="create_comment"
                class="red-surface rounded-xl p-4 space-y-3"
              >
                <.input
                  field={@comment_form[:body]}
                  type="textarea"
                  label="Add a comment"
                  placeholder="Share thoughtful feedback or ask a question... Mention @developers"
                  required
                />
                <div class="flex justify-end">
                  <button type="submit" class="red-btn-primary px-4 py-2 text-xs cursor-pointer">
                    Comment
                  </button>
                </div>
              </.form>
            <% end %>

            <section id="comments-section" class="space-y-3">
              <h2 class="text-sm font-semibold text-[var(--color-text)]">
                Comments ({length(@comments)})
              </h2>
              <%= if @comments == [] do %>
                <p class="text-xs text-[var(--color-text-subtle)]">
                  No comments yet. Start the discussion above.
                </p>
              <% else %>
                <%= for node <- build_comment_tree(@comments) do %>
                  <.comment_thread
                    node={node}
                    current_user={@current_user}
                    post={@post}
                    replying_to_id={@replying_to_id}
                    reply_form={@reply_form}
                  />
                <% end %>
              <% end %>
            </section>
          <% end %>
        </div>

        <%= if @current_user do %>
          <DesignSystem.mobile_bottom_nav active_tab={:home} />
        <% end %>
      </div>
    </Layouts.app>
    """
  end
end
