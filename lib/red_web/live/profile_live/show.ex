defmodule RedWeb.ProfileLive.Show do
  @moduledoc """
  Public developer profile page with tabs (`Posts`, `Build Logs`, `Projects`,
  `Reputation`), follow/unfollow, block/mute safety controls, and transparent
  contribution-based reputation breakdown.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Projects
  alias Red.Social
  alias Red.Social.Timeline
  alias RedWeb.DesignSystem

  @impl true
  def mount(%{"username" => username}, _session, socket) do
    user = Accounts.get_user_by_username!(username)
    current_user = socket.assigns.current_user
    projects = Projects.list_user_projects(user.id)
    posts = Timeline.list_user_posts(user.id)
    build_logs = Timeline.list_user_posts(user.id, post_type: "build_log")
    following? = if current_user, do: Social.following?(current_user.id, user.id), else: false

    breakdown =
      Red.Oracle.reputation_breakdown(%{
        verified_projects: length(projects),
        verified_passkey: true,
        community_participation: length(posts)
      })

    {:ok,
     socket
     |> assign(:page_title, "#{user.display_name || user.username} (@#{user.username})")
     |> assign(:profile_user, user)
     |> assign(:active_tab, :posts)
     |> assign(:posts, posts)
     |> assign(:build_logs, build_logs)
     |> assign(:projects, projects)
     |> assign(:followers_count, Social.count_followers(user.id))
     |> assign(:following_count, Social.count_following(user.id))
     |> assign(:following?, following?)
     |> assign(:reputation, breakdown)}
  end

  @impl true
  def handle_event("switch_tab", %{"tab" => tab}, socket) do
    active =
      case tab do
        "build_logs" -> :build_logs
        "projects" -> :projects
        "reputation" -> :reputation
        _ -> :posts
      end

    {:noreply, assign(socket, :active_tab, active)}
  end

  def handle_event("toggle_follow", _params, socket) do
    current = socket.assigns.current_user
    target = socket.assigns.profile_user

    if current && current.id != target.id do
      if socket.assigns.following? do
        Social.unfollow_user(current.id, target.id)

        {:noreply,
         assign(socket,
           following?: false,
           followers_count: max(socket.assigns.followers_count - 1, 0)
         )}
      else
        Social.follow_user(current.id, target.id)

        {:noreply,
         assign(socket, following?: true, followers_count: socket.assigns.followers_count + 1)}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("block_user", _params, socket) do
    current = socket.assigns.current_user
    target = socket.assigns.profile_user

    if current && current.id != target.id do
      Social.block_user(current.id, target.id)
      {:noreply, put_flash(socket, :info, "Blocked @#{target.username}.")}
    else
      {:noreply, socket}
    end
  end

  def handle_event("mute_user", _params, socket) do
    current = socket.assigns.current_user
    target = socket.assigns.profile_user

    if current && current.id != target.id do
      Social.mute_user(current.id, target.id)
      {:noreply, put_flash(socket, :info, "Muted @#{target.username}.")}
    else
      {:noreply, socket}
    end
  end

  def handle_event("start_dm", _params, socket) do
    current = socket.assigns.current_user
    target = socket.assigns.profile_user

    case Red.Communities.get_or_create_dm_channel(current.id, target.id) do
      {:ok, channel} -> {:noreply, push_navigate(socket, to: ~p"/dms/#{channel.id}")}
      _ -> {:noreply, put_flash(socket, :error, "Could not start direct message.")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <%= if @current_user do %>
          <RedWeb.Sidebar.render current_user={@current_user} active_tab={:home} />
        <% end %>

        <div class="flex-1 min-w-0 max-w-4xl mx-auto px-4 sm:px-6 py-6 space-y-6">
          <div class="red-surface rounded-2xl overflow-hidden">
            <div class="h-32 sm:h-40 bg-[var(--color-surface-alt)] border-b border-[var(--color-border)] overflow-hidden">
              <%= if @profile_user.banner_url && @profile_user.banner_url != "" do %>
                <img src={@profile_user.banner_url} alt="" class="w-full h-full object-cover" />
              <% end %>
            </div>

            <div class="px-6 pb-6">
              <div class="flex flex-wrap items-end justify-between gap-4 -mt-12">
                <DesignSystem.avatar
                  src={@profile_user.avatar_url}
                  name={@profile_user.display_name || @profile_user.username}
                  size="xl"
                />

                <div class="flex flex-wrap items-center gap-2 pt-4">
                  <%= if @current_user && @current_user.id == @profile_user.id do %>
                    <.link navigate={~p"/settings"} class="red-btn-secondary px-4 py-2 text-sm">
                      Edit profile
                    </.link>
                  <% end %>

                  <%= if @current_user && @current_user.id != @profile_user.id do %>
                    <button
                      type="button"
                      phx-click="toggle_follow"
                      class={
                        if(@following?,
                          do: "red-btn-secondary px-4 py-2 text-sm cursor-pointer",
                          else: "red-btn-primary px-4 py-2 text-sm cursor-pointer"
                        )
                      }
                    >
                      {if(@following?, do: "Following", else: "Follow")}
                    </button>
                    <button
                      type="button"
                      phx-click="start_dm"
                      class="red-btn-secondary px-3.5 py-2 text-sm cursor-pointer"
                    >
                      Message
                    </button>
                    <button
                      type="button"
                      phx-click="mute_user"
                      class="red-btn-secondary px-3 py-2 text-xs cursor-pointer"
                    >
                      Mute
                    </button>
                    <button
                      type="button"
                      phx-click="block_user"
                      class="text-xs font-medium text-[var(--color-danger)] hover:underline px-2 py-2 cursor-pointer"
                    >
                      Block
                    </button>
                  <% end %>
                </div>
              </div>

              <div class="mt-4 space-y-2">
                <div class="flex flex-wrap items-center gap-2">
                  <h1 class="text-2xl font-bold tracking-tight">
                    {@profile_user.display_name || @profile_user.username}
                  </h1>
                  <DesignSystem.pill_badge tone="accent">{@reputation.level}</DesignSystem.pill_badge>
                  <DesignSystem.pill_badge>Rep {@reputation.total}</DesignSystem.pill_badge>
                </div>
                <p class="text-sm text-[var(--color-text-subtle)]">@{@profile_user.username}</p>

                <%= if @profile_user.bio && @profile_user.bio != "" do %>
                  <p class="text-sm text-[var(--color-text-muted)] max-w-2xl leading-relaxed pt-1">
                    {@profile_user.bio}
                  </p>
                <% end %>

                <div class="flex flex-wrap items-center gap-4 pt-2 text-xs text-[var(--color-text-subtle)]">
                  <%= if @profile_user.location && @profile_user.location != "" do %>
                    <span class="inline-flex items-center gap-1">
                      <.icon name="hero-map-pin" class="w-3.5 h-3.5" />
                      {@profile_user.location}
                    </span>
                  <% end %>
                  <%= if @profile_user.website && @profile_user.website != "" do %>
                    <a
                      href={@profile_user.website}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="inline-flex items-center gap-1 text-[var(--color-accent)] hover:underline"
                    >
                      <.icon name="hero-link" class="w-3.5 h-3.5" />
                      {@profile_user.website}
                    </a>
                  <% end %>
                  <span>
                    <strong class="text-[var(--color-text)]">{@followers_count}</strong> followers
                  </span>
                  <span>
                    <strong class="text-[var(--color-text)]">{@following_count}</strong> following
                  </span>
                </div>

                <%= if (@profile_user.skills || []) != [] do %>
                  <div class="flex flex-wrap gap-1.5 pt-2">
                    <%= for skill <- @profile_user.skills do %>
                      <DesignSystem.pill_badge>{skill}</DesignSystem.pill_badge>
                    <% end %>
                  </div>
                <% end %>
              </div>
            </div>
          </div>

          <div
            role="tablist"
            class="flex items-center gap-1 border-b border-[var(--color-border)] overflow-x-auto"
          >
            <%= for {key, label} <- [{:posts, "Posts"}, {:build_logs, "Build Logs"}, {:projects, "Projects"}, {:reputation, "Reputation"}] do %>
              <button
                type="button"
                role="tab"
                aria-selected={to_string(@active_tab == key)}
                phx-click="switch_tab"
                phx-value-tab={key}
                class={[
                  "px-4 py-2.5 text-sm font-medium border-b-2 transition-colors cursor-pointer whitespace-nowrap",
                  if(@active_tab == key,
                    do: "border-[var(--color-primary)] text-[var(--color-primary)]",
                    else: "border-transparent text-[var(--color-text-muted)]"
                  )
                ]}
              >
                {label}
              </button>
            <% end %>
          </div>

          <%= case @active_tab do %>
            <% :posts -> %>
              <%= if @posts == [] do %>
                <DesignSystem.empty_state
                  icon="hero-newspaper"
                  title="No posts yet"
                  description="Published posts will appear here."
                />
              <% else %>
                <div class="space-y-4">
                  <%= for post <- @posts do %>
                    <DesignSystem.social_post_card
                      post={post}
                      current_user={@current_user}
                      show_actions={false}
                    />
                  <% end %>
                </div>
              <% end %>
            <% :build_logs -> %>
              <%= if @build_logs == [] do %>
                <DesignSystem.empty_state
                  icon="hero-wrench-screwdriver"
                  title="No build logs yet"
                  description="Progress updates tagged as Build Logs appear here."
                />
              <% else %>
                <div class="space-y-4">
                  <%= for post <- @build_logs do %>
                    <DesignSystem.social_post_card
                      post={post}
                      current_user={@current_user}
                      show_actions={false}
                    />
                  <% end %>
                </div>
              <% end %>
            <% :projects -> %>
              <%= if @projects == [] do %>
                <DesignSystem.empty_state
                  icon="hero-folder"
                  title="No projects yet"
                  description="Projects owned or joined appear here."
                />
              <% else %>
                <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                  <%= for project <- @projects do %>
                    <DesignSystem.project_card project={project} />
                  <% end %>
                </div>
              <% end %>
            <% :reputation -> %>
              <section class="red-surface rounded-xl p-6 space-y-4">
                <div>
                  <h2 class="text-base font-semibold">Transparent Reputation Breakdown</h2>
                  <p class="text-xs text-[var(--color-text-muted)] mt-1">
                    Project Red calculates reputation from real collaboration signals — never from token balances or likes alone.
                  </p>
                </div>
                <dl class="divide-y divide-[var(--color-border)] text-sm">
                  <%= for {factor, points} <- @reputation.factors do %>
                    <div class="py-2.5 flex items-center justify-between">
                      <dt class="text-[var(--color-text-muted)] capitalize">
                        {factor |> Atom.to_string() |> String.replace("_", " ")}
                      </dt>
                      <dd class="font-semibold text-[var(--color-text)]">+{points} pts</dd>
                    </div>
                  <% end %>
                  <div class="pt-3 flex items-center justify-between font-bold">
                    <dt>Total ({@reputation.level})</dt>
                    <dd>{@reputation.total} pts</dd>
                  </div>
                </dl>
              </section>
          <% end %>
        </div>
      </div>
    </Layouts.app>
    """
  end
end
