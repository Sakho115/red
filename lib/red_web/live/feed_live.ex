defmodule RedWeb.FeedLive do
  @moduledoc """
  Main Project Red social feed LiveView.
  Supports `For You`, `Following`, `Latest`, `Trending`, and `Build Logs` tabs,
  post creation, real-time PubSub updates, cursor pagination, likes, bookmarks,
  optional IPFS pinning requests, and reporting.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Notifications
  alias Red.Social.Post
  alias Red.Social.Timeline
  alias RedWeb.DesignSystem

  @tabs [
    {:for_you, "For You"},
    {:following, "Following"},
    {:latest, "Latest"},
    {:trending, "Trending"},
    {:build_logs, "Build Logs"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    if connected?(socket) do
      Timeline.subscribe()
    end

    posts = Timeline.list_tab_feed(user.id, :for_you, limit: 20)
    next_cursor = cursor_for(posts)

    {:ok,
     socket
     |> assign(:page_title, "Home Feed")
     |> assign(:tabs, @tabs)
     |> assign(:active_tab, :for_you)
     |> assign(:composer_open, false)
     |> assign(:post_form, to_form(Timeline.change_post(%Post{})))
     |> assign(:next_cursor, next_cursor)
     |> assign(:posts_empty?, posts == [])
     |> assign(:trending_hashtags, Timeline.trending_hashtags(8))
     |> assign(:suggested_users, Accounts.list_suggested_users(user.id, 5))
     |> assign(:unread_count, Notifications.get_unread_count(user.id))
     |> stream(:posts, posts, reset: true)}
  end

  @impl true
  def handle_event("switch_tab", %{"tab" => tab_str}, socket) do
    tab = parse_tab(tab_str)
    posts = Timeline.list_tab_feed(socket.assigns.current_user.id, tab, limit: 20)

    {:noreply,
     socket
     |> assign(:active_tab, tab)
     |> assign(:next_cursor, cursor_for(posts))
     |> assign(:posts_empty?, posts == [])
     |> stream(:posts, posts, reset: true)}
  end

  def handle_event("toggle_composer", _params, socket) do
    {:noreply, assign(socket, :composer_open, !socket.assigns.composer_open)}
  end

  def handle_event("validate_post", %{"post" => params}, socket) do
    changeset =
      %Post{}
      |> Timeline.change_post(Map.put(params, "user_id", socket.assigns.current_user.id))
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, :post_form, to_form(changeset))}
  end

  def handle_event("create_post", %{"post" => params}, socket) do
    user = socket.assigns.current_user
    body = Map.get(params, "body", "")

    case Red.Oracle.evaluate_content(body) do
      {:flagged, reason} ->
        Red.Sentinel.record_threat(:content_flagged, %{user_id: user.id, reason: reason})

        {:noreply,
         put_flash(
           socket,
           :error,
           "Your post was held by automated safety rules (#{reason}). Please remove suspicious links or secret requests and try again."
         )}

      {:ok, :clean} ->
        attrs =
          params
          |> Map.put("user_id", user.id)
          |> Map.put_new("status", "published")

        case Timeline.create_post(attrs) do
          {:ok, post} ->
            preloaded = Red.Repo.preload(post, [:user, :project])

            {:noreply,
             socket
             |> assign(:composer_open, false)
             |> assign(:posts_empty?, false)
             |> assign(:post_form, to_form(Timeline.change_post(%Post{})))
             |> assign(:trending_hashtags, Timeline.trending_hashtags(8))
             |> stream_insert(:posts, preloaded, at: 0)
             |> put_flash(:info, "Post published.")}

          {:error, changeset} ->
            {:noreply, assign(socket, :post_form, to_form(changeset))}
        end
    end
  end

  def handle_event("load_more", _params, socket) do
    cursor = socket.assigns.next_cursor

    if is_binary(cursor) do
      more =
        Timeline.list_tab_feed(socket.assigns.current_user.id, socket.assigns.active_tab,
          limit: 20,
          cursor: cursor
        )

      {:noreply,
       socket
       |> assign(:next_cursor, cursor_for(more))
       |> stream(:posts, more)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("toggle_like", %{"id" => post_id}, socket) do
    case Timeline.toggle_reaction(post_id, socket.assigns.current_user.id, "like") do
      {:ok, _res} ->
        updated = Timeline.get_post!(post_id) |> Red.Repo.preload([:user, :project])
        {:noreply, stream_insert(socket, :posts, updated)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("toggle_bookmark", %{"id" => post_id}, socket) do
    case Timeline.toggle_bookmark(post_id, socket.assigns.current_user.id) do
      {:ok, :bookmarked, _} -> {:noreply, put_flash(socket, :info, "Saved to bookmarks.")}
      {:ok, :removed, _} -> {:noreply, put_flash(socket, :info, "Removed from bookmarks.")}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("request_ipfs_pin", %{"id" => post_id}, socket) do
    post = Timeline.get_post!(post_id)

    case Timeline.request_post_ipfs_pin(post) do
      {:ok, _job} ->
        {:noreply, put_flash(socket, :info, "Queued for IPFS pinning.")}

      {:error, :ipfs_not_configured} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "IPFS pinning is not configured on this server yet. Your post remains stored in PostgreSQL."
         )}

      {:error, :private_post_not_pinned} ->
        {:noreply,
         put_flash(socket, :error, "Private posts cannot be pinned to public IPFS storage.")}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Unable to queue IPFS pinning right now.")}
    end
  end

  def handle_event("report_post", %{"id" => post_id}, socket) do
    case Timeline.create_report(%{
           reporter_id: socket.assigns.current_user.id,
           target_type: "post",
           target_id: post_id,
           reason: "User reported post from feed"
         }) do
      {:ok, _report} ->
        {:noreply, put_flash(socket, :info, "Report submitted for moderator review.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not submit report.")}
    end
  end

  def handle_event("follow_user", %{"id" => target_id}, socket) do
    _ = Red.Social.follow_user(socket.assigns.current_user.id, target_id)
    {:noreply, put_flash(socket, :info, "Followed developer.")}
  end

  @impl true
  def handle_info({:post_created, post}, socket) do
    if socket.assigns.active_tab in [:for_you, :latest] do
      {:noreply,
       socket
       |> assign(:posts_empty?, false)
       |> stream_insert(:posts, post, at: 0)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:post_deleted, post}, socket) do
    {:noreply, stream_delete(socket, :posts, post)}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  defp parse_tab("following"), do: :following
  defp parse_tab("latest"), do: :latest
  defp parse_tab("trending"), do: :trending
  defp parse_tab("build_logs"), do: :build_logs
  defp parse_tab(_), do: :for_you

  defp cursor_for([]), do: nil
  defp cursor_for(posts) when length(posts) < 20, do: nil
  defp cursor_for(posts), do: List.last(posts).id

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render
          current_user={@current_user}
          active_tab={:home}
          unread_count={@unread_count}
        />

        <div class="flex-1 min-w-0">
          <div class="max-w-6xl mx-auto px-4 sm:px-6 py-6 grid grid-cols-1 lg:grid-cols-12 gap-6">
            <%!-- Center Feed Column --%>
            <section class="lg:col-span-8 space-y-5 min-w-0">
              <DesignSystem.page_header
                title="Home Feed"
                subtitle="Updates, build logs, and conversations from your network."
              >
                <:actions>
                  <button
                    type="button"
                    id="toggle-composer-btn"
                    phx-click="toggle_composer"
                    class="red-btn-primary px-4 py-2 text-sm inline-flex items-center gap-1.5 cursor-pointer"
                  >
                    <.icon name="hero-plus" class="w-4 h-4" />
                    <span>New post</span>
                  </button>
                </:actions>
              </DesignSystem.page_header>

              <%= if @composer_open do %>
                <.form
                  for={@post_form}
                  id="feed-post-form"
                  phx-change="validate_post"
                  phx-submit="create_post"
                  class="red-surface rounded-xl p-5 space-y-4"
                >
                  <.input
                    field={@post_form[:body]}
                    type="textarea"
                    label="Share an update, idea, or build log"
                    placeholder="What are you working on? Use #hashtags to help people discover it."
                    required
                  />
                  <div class="grid grid-cols-1 sm:grid-cols-3 gap-3">
                    <.input
                      field={@post_form[:post_type]}
                      type="select"
                      label="Post type"
                      options={[
                        {"Text", "text"},
                        {"Build Log", "build_log"},
                        {"Project Update", "project"},
                        {"Link Preview", "link_preview"},
                        {"Announcement", "announcement"}
                      ]}
                    />
                    <.input
                      field={@post_form[:visibility]}
                      type="select"
                      label="Visibility"
                      options={[
                        {"Public", "public"},
                        {"Followers only", "followers"},
                        {"Private", "private"}
                      ]}
                    />
                    <.input
                      field={@post_form[:content_warning]}
                      type="text"
                      label="Content warning (optional)"
                    />
                  </div>
                  <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                    <.input
                      field={@post_form[:github_url]}
                      type="text"
                      label="Repository / Link URL (optional)"
                    />
                    <.input
                      field={@post_form[:code_snippet]}
                      type="textarea"
                      label="Code snippet (optional)"
                    />
                  </div>
                  <div class="flex justify-end gap-2">
                    <button
                      type="button"
                      phx-click="toggle_composer"
                      class="red-btn-secondary px-4 py-2 text-sm cursor-pointer"
                    >
                      Cancel
                    </button>
                    <button type="submit" class="red-btn-primary px-5 py-2 text-sm cursor-pointer">
                      Publish
                    </button>
                  </div>
                </.form>
              <% end %>

              <%!-- Feed Tabs --%>
              <div
                role="tablist"
                aria-label="Feed categories"
                class="flex items-center gap-1 overflow-x-auto pb-1 border-b border-[var(--color-border)]"
              >
                <%= for {key, label} <- @tabs do %>
                  <button
                    type="button"
                    role="tab"
                    aria-selected={to_string(@active_tab == key)}
                    phx-click="switch_tab"
                    phx-value-tab={key}
                    class={[
                      "px-3.5 py-2 text-sm font-medium whitespace-nowrap border-b-2 transition-colors cursor-pointer",
                      if(@active_tab == key,
                        do: "border-[var(--color-primary)] text-[var(--color-primary)]",
                        else:
                          "border-transparent text-[var(--color-text-muted)] hover:text-[var(--color-text)]"
                      )
                    ]}
                  >
                    {label}
                  </button>
                <% end %>
              </div>

              <div id="feed-posts" phx-update="stream" class="space-y-4">
                <div :for={{dom_id, post} <- @streams.posts} id={dom_id}>
                  <DesignSystem.social_post_card
                    id={"post-card-#{post.id}"}
                    post={post}
                    current_user={@current_user}
                  />
                </div>
              </div>

              <%= if @posts_empty? do %>
                <DesignSystem.empty_state
                  icon="hero-newspaper"
                  title="No posts yet in this feed"
                  description="Share your first update or follow builders from Explore to fill your timeline."
                >
                  <:action>
                    <button
                      type="button"
                      phx-click="toggle_composer"
                      class="red-btn-primary px-4 py-2 text-sm cursor-pointer"
                    >
                      Write a post
                    </button>
                    <.link navigate={~p"/explore"} class="red-btn-secondary px-4 py-2 text-sm">
                      Explore community
                    </.link>
                  </:action>
                </DesignSystem.empty_state>
              <% end %>

              <%= if @next_cursor do %>
                <div class="pt-2 text-center">
                  <button
                    type="button"
                    phx-click="load_more"
                    class="red-btn-secondary px-5 py-2 text-sm cursor-pointer"
                  >
                    Load more posts
                  </button>
                </div>
              <% end %>
            </section>

            <%!-- Right Discovery Rail --%>
            <aside class="lg:col-span-4 space-y-5">
              <div class="red-surface rounded-xl p-5 space-y-3">
                <h2 class="text-sm font-semibold">Trending Hashtags</h2>
                <%= if @trending_hashtags == [] do %>
                  <p class="text-xs text-[var(--color-text-subtle)]">
                    Hashtags from recent public posts will appear here.
                  </p>
                <% else %>
                  <div class="flex flex-wrap gap-2">
                    <%= for {tag, count} <- @trending_hashtags do %>
                      <.link
                        navigate={~p"/search?q=%23#{tag}"}
                        class="px-2.5 py-1 rounded-full bg-[var(--color-surface-alt)] border border-[var(--color-border)] text-xs font-medium text-[var(--color-text)] hover:border-[var(--color-primary)]"
                      >
                        #{tag} <span class="text-[var(--color-text-subtle)]">{count}</span>
                      </.link>
                    <% end %>
                  </div>
                <% end %>
              </div>

              <div class="red-surface rounded-xl p-5 space-y-3">
                <h2 class="text-sm font-semibold">Suggested People</h2>
                <%= if @suggested_users == [] do %>
                  <p class="text-xs text-[var(--color-text-subtle)]">
                    Invite friends or explore communities to grow your network.
                  </p>
                <% else %>
                  <div class="space-y-3">
                    <%= for person <- @suggested_users do %>
                      <div class="flex items-center justify-between gap-2">
                        <.link
                          navigate={~p"/u/#{person.username}"}
                          class="flex items-center gap-2.5 min-w-0"
                        >
                          <DesignSystem.avatar
                            src={person.avatar_url}
                            name={person.display_name || person.username}
                            size="sm"
                          />
                          <div class="min-w-0">
                            <p class="text-sm font-medium truncate">
                              {person.display_name || person.username}
                            </p>
                            <p class="text-xs text-[var(--color-text-subtle)] truncate">
                              @{person.username}
                            </p>
                          </div>
                        </.link>
                        <button
                          type="button"
                          phx-click="follow_user"
                          phx-value-id={person.id}
                          class="red-btn-secondary px-2.5 py-1 text-xs shrink-0 cursor-pointer"
                        >
                          Follow
                        </button>
                      </div>
                    <% end %>
                  </div>
                <% end %>
              </div>
            </aside>
          </div>
        </div>

        <DesignSystem.mobile_bottom_nav active_tab={:home} />
      </div>
    </Layouts.app>
    """
  end
end
