defmodule RedWeb.FeedLive do
  @moduledoc """
  Main Project Red social feed LiveView.
  Supports `For You`, `Following`, `Latest`, `Trending`, `Build Logs`, `Interests`,
  `Communities`, `Projects`, and `Drafts` tabs, rich post publishing (text, build logs,
  polls, code snippets, image uploads, drafts, scheduled posts), cursor pagination,
  real-time updates, reactions, reposts, bookmarks, pinning, hiding, and reporting.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Notifications
  alias Red.Repo
  alias Red.Social.Post
  alias Red.Social.Timeline
  alias RedWeb.DesignSystem

  @tabs [
    {:for_you, "For You"},
    {:following, "Following"},
    {:latest, "Latest"},
    {:trending, "Trending"},
    {:build_logs, "Build Logs"},
    {:interests, "Interests"},
    {:communities, "Communities"},
    {:projects, "Projects"},
    {:drafts, "Drafts"}
  ]

  @code_languages [
    {"Plain / Text", "text"},
    {"Elixir", "elixir"},
    {"TypeScript / JS", "typescript"},
    {"Rust", "rust"},
    {"Python", "python"},
    {"Go", "go"},
    {"SQL", "sql"},
    {"Solidity", "solidity"},
    {"Bash", "bash"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    if connected?(socket) do
      Timeline.subscribe()
      Notifications.subscribe(user.id)
    end

    posts = Timeline.list_tab_feed(user.id, :for_you, limit: 20)

    {:ok,
     socket
     |> assign(:page_title, "Home Feed")
     |> assign(:tabs, @tabs)
     |> assign(:code_languages, @code_languages)
     |> assign(:active_tab, :for_you)
     |> assign(:composer_open, false)
     |> assign(:composer_post_type, "text")
     |> assign(:post_form, to_form(Timeline.change_post(%Post{})))
     |> assign(:drafts, [])
     |> assign(:next_cursor, cursor_for(posts))
     |> assign(:posts_empty?, posts == [])
     |> assign(:trending_hashtags, Timeline.trending_hashtags(8))
     |> assign(:suggested_users, Accounts.list_suggested_users(user.id, 5))
     |> assign(:unread_count, Notifications.get_unread_count(user.id))
     |> allow_upload(:post_images,
       accept: ~w(.jpg .jpeg .png .webp .gif),
       max_entries: 4,
       max_file_size: 5_000_000
     )
     |> stream(:posts, posts, reset: true)}
  end

  @impl true
  def handle_event("switch_tab", %{"tab" => "drafts"}, socket) do
    drafts = Timeline.list_user_drafts(socket.assigns.current_user.id)

    {:noreply,
     socket
     |> assign(:active_tab, :drafts)
     |> assign(:drafts, drafts)
     |> assign(:next_cursor, nil)
     |> assign(:posts_empty?, false)
     |> stream(:posts, [], reset: true)}
  end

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

  def handle_event("cancel_upload", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :post_images, ref)}
  end

  def handle_event("validate_post", %{"post" => params}, socket) do
    merged = enrich_post_params(params, socket.assigns.current_user.id, [])

    changeset =
      %Post{}
      |> Timeline.change_post(merged)
      |> Map.put(:action, :validate)

    {:noreply,
     socket
     |> assign(:composer_post_type, Map.get(params, "post_type", "text"))
     |> assign(:post_form, to_form(changeset))}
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
        uploaded_urls = consume_post_images(socket)
        attrs = enrich_post_params(params, user.id, uploaded_urls)

        case Timeline.create_post(attrs) do
          {:ok, %Post{status: "published"} = post} ->
            preloaded = preload_card(post)

            {:noreply,
             socket
             |> assign(:composer_open, false)
             |> assign(:composer_post_type, "text")
             |> assign(:posts_empty?, false)
             |> assign(:post_form, to_form(Timeline.change_post(%Post{})))
             |> assign(:trending_hashtags, Timeline.trending_hashtags(8))
             |> stream_insert(:posts, preloaded, at: 0)
             |> put_flash(:info, "Post published.")}

          {:ok, %Post{status: "draft"}} ->
            drafts = Timeline.list_user_drafts(user.id)

            {:noreply,
             socket
             |> assign(:composer_open, false)
             |> assign(:drafts, drafts)
             |> assign(:post_form, to_form(Timeline.change_post(%Post{})))
             |> put_flash(:info, "Draft saved.")}

          {:ok, %Post{status: "scheduled"}} ->
            drafts = Timeline.list_user_drafts(user.id)

            {:noreply,
             socket
             |> assign(:composer_open, false)
             |> assign(:drafts, drafts)
             |> assign(:post_form, to_form(Timeline.change_post(%Post{})))
             |> put_flash(:info, "Post scheduled.")}

          {:error, changeset} ->
            {:noreply, assign(socket, :post_form, to_form(changeset))}
        end
    end
  end

  def handle_event("publish_draft", %{"id" => post_id}, socket) do
    user = socket.assigns.current_user
    post = Timeline.get_post!(post_id)

    case Timeline.publish_draft_post(post, user.id) do
      :ok ->
        drafts = Timeline.list_user_drafts(user.id)

        {:noreply,
         socket
         |> assign(:drafts, drafts)
         |> put_flash(:info, "Draft published.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not publish draft.")}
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
        updated = Timeline.get_post!(post_id) |> preload_card()
        {:noreply, stream_insert(socket, :posts, updated)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("vote_poll", %{"id" => post_id, "option" => opt_str}, socket) do
    with {idx, ""} <- Integer.parse(opt_str),
         {:ok, _vote} <- Timeline.vote_poll(post_id, socket.assigns.current_user.id, idx) do
      updated = Timeline.get_post!(post_id) |> preload_card()

      {:noreply,
       socket
       |> stream_insert(:posts, updated)
       |> put_flash(:info, "Vote recorded.")}
    else
      {:error, :poll_expired} ->
        {:noreply, put_flash(socket, :error, "This poll has closed.")}

      _ ->
        {:noreply, put_flash(socket, :error, "You have already voted on this poll.")}
    end
  end

  def handle_event("repost", %{"id" => post_id}, socket) do
    case Timeline.repost_post(socket.assigns.current_user.id, post_id) do
      {:ok, repost} ->
        {:noreply,
         socket
         |> stream_insert(:posts, preload_card(repost), at: 0)
         |> put_flash(:info, "Reposted to your timeline.")}

      {:error, :already_reposted} ->
        {:noreply, put_flash(socket, :info, "You already reposted this post.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Unable to repost this post.")}
    end
  end

  def handle_event("pin_post", %{"id" => post_id}, socket) do
    user = socket.assigns.current_user

    case Accounts.pin_post_for_user(user, post_id) do
      {:ok, updated_user} ->
        {:noreply,
         socket
         |> assign(:current_user, updated_user)
         |> put_flash(:info, "Pinned post to your profile.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not pin post.")}
    end
  end

  def handle_event("delete_post", %{"id" => post_id}, socket) do
    user = socket.assigns.current_user
    post = Timeline.get_post!(post_id)

    case Timeline.delete_post_authorized(post, user) do
      {:ok, deleted} ->
        drafts =
          if socket.assigns.active_tab == :drafts do
            Timeline.list_user_drafts(user.id)
          else
            socket.assigns.drafts
          end

        {:noreply,
         socket
         |> assign(:drafts, drafts)
         |> stream_delete(:posts, deleted)
         |> put_flash(:info, "Post deleted.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "You are not authorized to delete this post.")}
    end
  end

  def handle_event("hide_post", %{"id" => post_id}, socket) do
    user = socket.assigns.current_user
    _ = Timeline.hide_post(post_id, user.id)
    post = Timeline.get_post!(post_id)

    {:noreply,
     socket
     |> stream_delete(:posts, post)
     |> put_flash(:info, "Post hidden from your feed.")}
  end

  def handle_event("toggle_bookmark", %{"id" => post_id}, socket) do
    case Timeline.toggle_bookmark(post_id, socket.assigns.current_user.id) do
      {:ok, :bookmarked, _} -> {:noreply, put_flash(socket, :info, "Saved to bookmarks.")}
      {:ok, :removed, _} -> {:noreply, put_flash(socket, :info, "Removed from bookmarks.")}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("request_ipfs_pin", %{"id" => post_id}, socket) do
    user = socket.assigns.current_user

    case Repo.get(Red.Social.Post, post_id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Post not found.")}

      %Red.Social.Post{user_id: owner_id} when owner_id != user.id ->
        {:noreply, put_flash(socket, :error, "You can only pin your own posts.")}

      post ->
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
       |> stream_insert(:posts, preload_card(post), at: 0)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:post_deleted, post}, socket) do
    {:noreply, stream_delete(socket, :posts, post)}
  end

  def handle_info({Red.Notifications, _, _}, socket) do
    {:noreply,
     assign(socket, :unread_count, Notifications.get_unread_count(socket.assigns.current_user.id))}
  end

  def handle_info(:notifications_cleared, socket) do
    {:noreply, assign(socket, :unread_count, 0)}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  defp preload_card(post) do
    Repo.preload(post, [:user, :project, [repost_of: :user], [quote_of: :user], :poll_votes])
  end

  defp consume_post_images(socket) do
    upload_dir = Path.join(:code.priv_dir(:red), "static/uploads")
    File.mkdir_p!(upload_dir)

    consume_uploaded_entries(socket, :post_images, fn %{path: tmp_path}, entry ->
      ext = Path.extname(entry.client_name) |> String.downcase()
      ext = if ext in ~w(.jpg .jpeg .png .webp .gif), do: ext, else: ".png"
      filename = "post_#{Ecto.ULID.generate()}#{ext}"
      dest = Path.join(upload_dir, filename)
      File.cp!(tmp_path, dest)
      {:ok, "/uploads/#{filename}"}
    end)
  end

  defp enrich_post_params(params, user_id, uploaded_urls) do
    poll_opts =
      case Map.get(params, "poll_options") do
        list when is_list(list) ->
          list

        _ ->
          1..4
          |> Enum.map(&Map.get(params, "poll_option_#{&1}", ""))
          |> Enum.reject(&(String.trim(&1) == ""))
      end

    alt_text = Map.get(params, "alt_text", "") |> String.trim()
    alt_texts = if alt_text != "" and uploaded_urls != [], do: [alt_text], else: []

    scheduled_for = parse_scheduled_at(Map.get(params, "scheduled_for"))
    status = Map.get(params, "status", "published")

    status =
      if status in ~w(published draft scheduled), do: status, else: "published"

    params
    |> Map.put("user_id", user_id)
    |> Map.put("status", status)
    |> Map.put("poll_options", poll_opts)
    |> Map.put("scheduled_for", scheduled_for)
    |> maybe_merge_uploads(uploaded_urls, alt_texts)
  end

  defp maybe_merge_uploads(params, [], _alt), do: params

  defp maybe_merge_uploads(params, urls, alt_texts) do
    existing = Map.get(params, "media_urls", [])

    params
    |> Map.put("media_urls", existing ++ urls)
    |> Map.put("alt_texts", alt_texts)
    |> Map.update("post_type", "image", fn pt -> if pt == "text", do: "image", else: pt end)
  end

  defp parse_scheduled_at(val) when val in [nil, ""], do: nil

  defp parse_scheduled_at(val) when is_binary(val) do
    iso = if String.length(val) == 16, do: "#{val}:00Z", else: "#{val}Z"

    case DateTime.from_iso8601(iso) do
      {:ok, dt, _} -> dt
      _ -> nil
    end
  end

  defp parse_scheduled_at(_), do: nil

  defp parse_tab("following"), do: :following
  defp parse_tab("latest"), do: :latest
  defp parse_tab("trending"), do: :trending
  defp parse_tab("build_logs"), do: :build_logs
  defp parse_tab("interests"), do: :interests
  defp parse_tab("communities"), do: :communities
  defp parse_tab("projects"), do: :projects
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
                subtitle="Updates, build logs, polls, and conversations from your network."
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
                    label="Share an update, idea, poll, or build log"
                    placeholder="What are you working on? Mention @developers or #hashtags."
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
                        {"Poll", "poll"},
                        {"Image", "image"},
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
                      field={@post_form[:status]}
                      type="select"
                      label="Publishing mode"
                      options={[
                        {"Publish now", "published"},
                        {"Save as draft", "draft"},
                        {"Schedule", "scheduled"}
                      ]}
                    />
                  </div>

                  <%= if @composer_post_type == "poll" do %>
                    <div class="p-3 rounded-xl bg-[var(--color-surface-alt)] border border-[var(--color-border)] space-y-2">
                      <p class="text-xs font-semibold text-[var(--color-text)]">Poll options (2–4)</p>
                      <div class="grid grid-cols-1 sm:grid-cols-2 gap-2">
                        <input
                          type="text"
                          name="post[poll_option_1]"
                          placeholder="Option 1"
                          class="red-input text-xs py-1.5 px-2.5"
                        />
                        <input
                          type="text"
                          name="post[poll_option_2]"
                          placeholder="Option 2"
                          class="red-input text-xs py-1.5 px-2.5"
                        />
                        <input
                          type="text"
                          name="post[poll_option_3]"
                          placeholder="Option 3 (optional)"
                          class="red-input text-xs py-1.5 px-2.5"
                        />
                        <input
                          type="text"
                          name="post[poll_option_4]"
                          placeholder="Option 4 (optional)"
                          class="red-input text-xs py-1.5 px-2.5"
                        />
                      </div>
                    </div>
                  <% end %>

                  <div class="grid grid-cols-1 sm:grid-cols-3 gap-3">
                    <.input
                      field={@post_form[:code_language]}
                      type="select"
                      label="Code language"
                      options={@code_languages}
                    />
                    <.input
                      field={@post_form[:content_warning]}
                      type="text"
                      label="Content warning (optional)"
                    />
                    <div>
                      <label class="block text-xs font-medium text-[var(--color-text-muted)] mb-1">
                        Schedule date (optional)
                      </label>
                      <input
                        type="datetime-local"
                        name="post[scheduled_for]"
                        class="red-input text-xs py-1.5 px-2.5 w-full"
                      />
                    </div>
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

                  <div class="rounded-xl border border-dashed border-[var(--color-border-strong)] p-3 space-y-2">
                    <div class="flex flex-wrap items-center justify-between gap-2">
                      <span class="text-xs font-medium text-[var(--color-text-muted)]">
                        Attach images (PNG/JPG/WEBP/GIF, up to 4)
                      </span>
                      <.live_file_input
                        upload={@uploads.post_images}
                        class="text-xs text-[var(--color-text-muted)]"
                      />
                    </div>
                    <%= if @uploads.post_images.entries != [] do %>
                      <div class="space-y-2">
                        <%= for entry <- @uploads.post_images.entries do %>
                          <div class="flex items-center justify-between gap-2 text-xs bg-[var(--color-surface-alt)] px-2.5 py-1.5 rounded-lg">
                            <span class="truncate">{entry.client_name}</span>
                            <button
                              type="button"
                              phx-click="cancel_upload"
                              phx-value-ref={entry.ref}
                              class="text-[var(--color-danger)] hover:underline cursor-pointer"
                            >
                              Remove
                            </button>
                          </div>
                        <% end %>
                        <input
                          type="text"
                          name="post[alt_text]"
                          placeholder="Accessible image description (alt text)"
                          class="red-input text-xs py-1.5 px-2.5 w-full"
                        />
                      </div>
                    <% end %>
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

              <%= if @active_tab == :drafts do %>
                <div id="drafts-list" class="space-y-3">
                  <%= if @drafts == [] do %>
                    <DesignSystem.empty_state
                      icon="hero-document-text"
                      title="No drafts or scheduled posts"
                      description="Save a post as a draft or schedule it for later from the composer."
                    />
                  <% else %>
                    <%= for draft <- @drafts do %>
                      <div class="red-surface rounded-xl p-4 space-y-2">
                        <div class="flex items-center justify-between gap-2">
                          <DesignSystem.pill_badge tone="warning">
                            {draft.status}
                          </DesignSystem.pill_badge>
                          <div class="flex items-center gap-2 text-xs">
                            <button
                              type="button"
                              phx-click="publish_draft"
                              phx-value-id={draft.id}
                              class="red-btn-primary px-3 py-1 text-xs cursor-pointer"
                            >
                              Publish now
                            </button>
                            <button
                              type="button"
                              phx-click="delete_post"
                              phx-value-id={draft.id}
                              class="text-[var(--color-danger)] hover:underline cursor-pointer"
                            >
                              Delete
                            </button>
                          </div>
                        </div>
                        <p class="text-sm text-[var(--color-text)] whitespace-pre-wrap">
                          {draft.body}
                        </p>
                      </div>
                    <% end %>
                  <% end %>
                </div>
              <% else %>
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
