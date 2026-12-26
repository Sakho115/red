defmodule RedWeb.ProfileLive.Show do
  @moduledoc """
  Public developer profile page supporting privacy & block enforcement,
  developer metadata (languages, timezone, skills, experience, education, links),
  pinned posts, featured projects, skill endorsements, achievements, reputation
  breakdown, and contribution activity.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Communities
  alias Red.Oracle
  alias Red.Projects
  alias Red.Social
  alias Red.Social.{Discussions, Timeline}
  alias RedWeb.DesignSystem

  @tabs [
    {:posts, "Posts"},
    {:build_logs, "Build Logs"},
    {:projects, "Projects"},
    {:achievements, "Achievements & Skills"},
    {:activity, "Activity"}
  ]

  @impl true
  def mount(%{"username" => username}, _session, socket) do
    case Accounts.get_user_by_username(username, [:keys, :pinned_post]) do
      nil ->
        {:ok,
         socket
         |> assign(:page_title, "Profile not found")
         |> assign(:profile_user, nil)
         |> assign(:restricted?, false)}

      user ->
        {:ok, load_profile(socket, user)}
    end
  end

  defp load_profile(socket, user) do
    current_user = socket.assigns.current_user
    viewer_id = current_user && current_user.id
    is_owner? = not is_nil(viewer_id) and viewer_id == user.id

    blocked? =
      not is_nil(viewer_id) and not is_owner? and Social.blocked_between?(viewer_id, user.id)

    restricted? = blocked? or (user.is_private and not is_owner?)

    if restricted? do
      socket
      |> assign(:page_title, "@#{user.username}")
      |> assign(:profile_user, user)
      |> assign(:restricted?, true)
      |> assign(:blocked?, blocked?)
      |> assign(:is_owner?, is_owner?)
    else
      all_projects = Projects.list_user_projects(user.id)

      projects =
        if is_owner?,
          do: all_projects,
          else: Enum.filter(all_projects, &(&1.visibility == "public"))

      all_posts = Timeline.list_user_posts(user.id)

      posts =
        if is_owner?, do: all_posts, else: Enum.filter(all_posts, &(&1.visibility == "public"))

      build_logs = Enum.filter(posts, &(&1.post_type == "build_log"))

      endorsements = Accounts.list_skill_endorsements(user.id, viewer_id)
      achievements = Oracle.list_user_achievements(user.id)
      solutions_count = Discussions.count_user_solutions(user.id)
      published_count = Timeline.count_user_published_posts(user.id)

      show_activity? =
        is_owner? or get_in(user.settings || %{}, ["privacy", "show_activity"]) != false

      activities = if show_activity?, do: Timeline.list_user_activities(user.id, 20), else: []

      communities =
        Communities.list_user_servers(user.id)
        |> then(fn list ->
          if is_owner?, do: list, else: Enum.filter(list, &(&1.visibility == "public"))
        end)

      following? =
        if viewer_id && not is_owner?, do: Social.following?(viewer_id, user.id), else: false

      breakdown =
        Oracle.reputation_breakdown(%{
          verified_projects: length(projects),
          accepted_contributions: solutions_count,
          helpful_answers: solutions_count,
          peer_endorsements: Enum.sum(Enum.map(endorsements, & &1.count)),
          community_participation: published_count,
          verified_achievements: length(achievements),
          verified_passkey: (user.keys || []) != []
        })

      pinned_post =
        case user.pinned_post do
          %{deleted_at: nil, visibility: vis} = p when vis == "public" or is_owner? -> p
          _ -> nil
        end

      socket
      |> assign(:page_title, "#{user.display_name || user.username} (@#{user.username})")
      |> assign(:profile_user, user)
      |> assign(:restricted?, false)
      |> assign(:blocked?, false)
      |> assign(:is_owner?, is_owner?)
      |> assign(:tabs, @tabs)
      |> assign(:active_tab, :posts)
      |> assign(:posts, posts)
      |> assign(:build_logs, build_logs)
      |> assign(:projects, projects)
      |> assign(:pinned_post, pinned_post)
      |> assign(:endorsements, endorsements)
      |> assign(:achievements, achievements)
      |> assign(:activities, activities)
      |> assign(:show_activity?, show_activity?)
      |> assign(:joined_communities, communities)
      |> assign(:followers_count, Social.count_followers(user.id))
      |> assign(:following_count, Social.count_following(user.id))
      |> assign(:following?, following?)
      |> assign(:reputation, breakdown)
      |> assign(:published_count, published_count)
      |> assign(:solutions_count, solutions_count)
    end
  end

  @impl true
  def handle_event("switch_tab", %{"tab" => tab}, socket) do
    active =
      case tab do
        "build_logs" -> :build_logs
        "projects" -> :projects
        "achievements" -> :achievements
        "activity" -> :activity
        _ -> :posts
      end

    {:noreply, assign(socket, :active_tab, active)}
  end

  def handle_event("toggle_follow", _params, socket) do
    current = socket.assigns.current_user
    target = socket.assigns.profile_user

    if current && target && current.id != target.id && not socket.assigns.restricted? do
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

  def handle_event("endorse_skill", %{"skill" => skill}, socket) do
    current = socket.assigns.current_user
    target = socket.assigns.profile_user

    cond do
      is_nil(current) ->
        {:noreply, put_flash(socket, :error, "Sign in to endorse skills.")}

      socket.assigns.restricted? or current.id == target.id ->
        {:noreply, put_flash(socket, :error, "You cannot endorse your own skills.")}

      true ->
        case Accounts.endorse_skill(current.id, target.id, skill) do
          {:ok, _} ->
            {:noreply,
             socket
             |> load_profile(target)
             |> put_flash(:info, "Endorsed #{skill}.")}

          {:error, _} ->
            _ = Accounts.remove_endorsement(current.id, target.id, skill)
            {:noreply, socket |> load_profile(target) |> put_flash(:info, "Removed endorsement.")}
        end
    end
  end

  def handle_event("block_user", _params, socket) do
    current = socket.assigns.current_user
    target = socket.assigns.profile_user

    if current && target && current.id != target.id do
      Social.block_user(current.id, target.id)

      {:noreply,
       socket
       |> load_profile(target)
       |> put_flash(:info, "Blocked @#{target.username}.")}
    else
      {:noreply, socket}
    end
  end

  def handle_event("mute_user", _params, socket) do
    current = socket.assigns.current_user
    target = socket.assigns.profile_user

    if current && target && current.id != target.id do
      Social.mute_user(current.id, target.id)
      {:noreply, put_flash(socket, :info, "Muted @#{target.username}.")}
    else
      {:noreply, socket}
    end
  end

  def handle_event("report_user", _params, socket) do
    current = socket.assigns.current_user
    target = socket.assigns.profile_user

    if current && target && current.id != target.id do
      _ =
        Timeline.create_report(%{
          reporter_id: current.id,
          target_type: "user",
          target_id: target.id,
          reason: "Profile reported by member"
        })

      {:noreply, put_flash(socket, :info, "Profile report submitted for moderator review.")}
    else
      {:noreply, socket}
    end
  end

  def handle_event("start_dm", _params, socket) do
    current = socket.assigns.current_user
    target = socket.assigns.profile_user

    cond do
      is_nil(current) ->
        {:noreply, redirect(socket, to: ~p"/sign-in")}

      socket.assigns.restricted? ->
        {:noreply, put_flash(socket, :error, "Cannot message this user.")}

      true ->
        case Communities.get_or_create_dm_channel(current.id, target.id) do
          {:ok, channel} -> {:noreply, push_navigate(socket, to: ~p"/dms/#{channel.id}")}
          _ -> {:noreply, put_flash(socket, :error, "Could not start direct message.")}
        end
    end
  end

  defp endorsement_for(endorsements, skill) do
    Enum.find(endorsements, %{count: 0, endorsed_by_viewer: false}, &(&1.skill == skill))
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
          <%= cond do %>
            <% is_nil(@profile_user) -> %>
              <DesignSystem.empty_state
                icon="hero-user-circle"
                title="Developer profile not found"
                description="This account may have been removed or changed its username."
              >
                <:action>
                  <.link navigate={~p"/explore"} class="red-btn-primary px-4 py-2 text-sm">
                    Explore community
                  </.link>
                </:action>
              </DesignSystem.empty_state>
            <% @restricted? -> %>
              <section
                id="private-profile-gate"
                class="red-surface rounded-2xl p-10 text-center space-y-3"
              >
                <div class="mx-auto w-12 h-12 rounded-full bg-[var(--color-surface-alt)] flex items-center justify-center text-[var(--color-text-subtle)]">
                  <.icon name="hero-lock-closed" class="w-6 h-6" />
                </div>
                <h1 class="text-xl font-bold">@{@profile_user.username}</h1>
                <p class="text-sm text-[var(--color-text-muted)] max-w-md mx-auto">
                  <%= if @blocked? do %>
                    You cannot view this profile due to block settings.
                  <% else %>
                    This profile is private. Its posts, projects, and details are hidden from other members.
                  <% end %>
                </p>
              </section>
            <% true -> %>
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
                      <button
                        type="button"
                        id="copy-profile-url-btn"
                        phx-hook="CopyText"
                        data-copy={url(~p"/u/#{@profile_user.username}")}
                        class="red-btn-secondary px-3 py-2 text-xs cursor-pointer"
                      >
                        Share profile
                      </button>

                      <%= if @is_owner? do %>
                        <.link navigate={~p"/settings"} class="red-btn-secondary px-4 py-2 text-sm">
                          Edit profile
                        </.link>
                      <% end %>

                      <%= if @current_user && not @is_owner? do %>
                        <button
                          type="button"
                          id="profile-follow-btn"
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
                        <button
                          type="button"
                          phx-click="report_user"
                          class="text-xs text-[var(--color-text-subtle)] hover:text-[var(--color-danger)] px-2 py-2 cursor-pointer"
                        >
                          Report
                        </button>
                      <% end %>
                    </div>
                  </div>

                  <div class="mt-4 space-y-2.5">
                    <div class="flex flex-wrap items-center gap-2">
                      <h1 class="text-2xl font-bold tracking-tight">
                        {@profile_user.display_name || @profile_user.username}
                      </h1>
                      <DesignSystem.pill_badge tone="accent">
                        {@reputation.level}
                      </DesignSystem.pill_badge>
                      <DesignSystem.pill_badge>Rep {@reputation.total}</DesignSystem.pill_badge>
                      <%= if @profile_user.is_private do %>
                        <DesignSystem.pill_badge tone="warning">Private</DesignSystem.pill_badge>
                      <% end %>
                    </div>
                    <p class="text-sm text-[var(--color-text-subtle)]">@{@profile_user.username}</p>

                    <%= if @profile_user.bio && @profile_user.bio != "" do %>
                      <p class="text-sm text-[var(--color-text-muted)] max-w-2xl leading-relaxed pt-1">
                        {@profile_user.bio}
                      </p>
                    <% end %>

                    <div class="flex flex-wrap items-center gap-x-4 gap-y-2 pt-2 text-xs text-[var(--color-text-subtle)]">
                      <%= if @profile_user.location && @profile_user.location != "" do %>
                        <span class="inline-flex items-center gap-1">
                          <.icon name="hero-map-pin" class="w-3.5 h-3.5" />
                          {@profile_user.location}
                        </span>
                      <% end %>
                      <%= if @profile_user.show_timezone && @profile_user.timezone && @profile_user.timezone != "" do %>
                        <span class="inline-flex items-center gap-1">
                          <.icon name="hero-clock" class="w-3.5 h-3.5" />
                          {@profile_user.timezone}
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
                      <%= if @profile_user.github_url && @profile_user.github_url != "" do %>
                        <a
                          href={@profile_user.github_url}
                          target="_blank"
                          rel="noopener noreferrer"
                          class="inline-flex items-center gap-1 text-[var(--color-accent)] hover:underline"
                        >
                          <.icon name="hero-code-bracket" class="w-3.5 h-3.5" />
                          GitHub{if(@profile_user.github_username,
                            do: " (@#{@profile_user.github_username})",
                            else: ""
                          )}
                        </a>
                      <% end %>
                      <span>
                        <strong class="text-[var(--color-text)]">{@followers_count}</strong> followers
                      </span>
                      <span>
                        <strong class="text-[var(--color-text)]">{@following_count}</strong> following
                      </span>
                      <span>
                        <strong class="text-[var(--color-text)]">
                          {length(@joined_communities)}
                        </strong>
                        communities
                      </span>
                    </div>

                    <%= if (@profile_user.portfolio_links || []) != [] do %>
                      <div class="flex flex-wrap gap-2 pt-1">
                        <%= for link <- @profile_user.portfolio_links do %>
                          <a
                            href={link["url"] || "#"}
                            target="_blank"
                            rel="noopener noreferrer"
                            class="px-2.5 py-1 rounded-lg bg-[var(--color-surface-alt)] border border-[var(--color-border)] text-xs font-medium text-[var(--color-accent)] hover:underline"
                          >
                            {link["title"] || link["url"]}
                          </a>
                        <% end %>
                      </div>
                    <% end %>

                    <%= if (@profile_user.programming_languages || []) != [] do %>
                      <div class="flex flex-wrap items-center gap-1.5 pt-2">
                        <span class="text-xs font-medium text-[var(--color-text-subtle)] mr-1">
                          Languages:
                        </span>
                        <%= for lang <- @profile_user.programming_languages do %>
                          <DesignSystem.pill_badge tone="accent">{lang}</DesignSystem.pill_badge>
                        <% end %>
                      </div>
                    <% end %>

                    <%= if (@profile_user.skills || []) != [] do %>
                      <div class="flex flex-wrap items-center gap-1.5 pt-1">
                        <span class="text-xs font-medium text-[var(--color-text-subtle)] mr-1">
                          Skills:
                        </span>
                        <%= for skill <- @profile_user.skills do %>
                          <% info = endorsement_for(@endorsements, skill) %>
                          <div class="inline-flex items-center gap-1 px-2.5 py-1 rounded-full bg-[var(--color-surface-alt)] border border-[var(--color-border)] text-xs">
                            <span>{skill}</span>
                            <%= if info.count > 0 do %>
                              <span class="text-[11px] font-semibold text-[var(--color-primary)]">
                                +{info.count}
                              </span>
                            <% end %>
                            <%= if @current_user && not @is_owner? do %>
                              <button
                                type="button"
                                phx-click="endorse_skill"
                                phx-value-skill={skill}
                                class="ml-1 text-[11px] font-medium text-[var(--color-accent)] hover:underline cursor-pointer"
                              >
                                {if(info.endorsed_by_viewer, do: "Endorsed", else: "Endorse")}
                              </button>
                            <% end %>
                          </div>
                        <% end %>
                      </div>
                    <% end %>

                    <%= if (@profile_user.interests || []) != [] do %>
                      <div class="flex flex-wrap items-center gap-1.5 pt-1">
                        <span class="text-xs font-medium text-[var(--color-text-subtle)] mr-1">
                          Interests:
                        </span>
                        <%= for interest <- @profile_user.interests do %>
                          <DesignSystem.pill_badge>{interest}</DesignSystem.pill_badge>
                        <% end %>
                      </div>
                    <% end %>
                  </div>
                </div>
              </div>

              <%= if @pinned_post do %>
                <section class="space-y-2">
                  <div class="flex items-center gap-1.5 text-xs font-semibold text-[var(--color-text-subtle)]">
                    <.icon name="hero-bookmark" class="w-3.5 h-3.5 text-[var(--color-primary)]" />
                    <span>Pinned Post</span>
                  </div>
                  <DesignSystem.social_post_card
                    id={"pinned-post-#{@pinned_post.id}"}
                    post={Map.put(@pinned_post, :user, @profile_user)}
                    current_user={@current_user}
                    show_actions={false}
                  />
                </section>
              <% end %>

              <%= if (@profile_user.experience || []) != [] or (@profile_user.education || []) != [] do %>
                <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
                  <%= if (@profile_user.experience || []) != [] do %>
                    <section class="red-surface rounded-xl p-5 space-y-3">
                      <h2 class="text-sm font-semibold">Experience</h2>
                      <ul class="space-y-2.5 text-sm">
                        <%= for exp <- @profile_user.experience do %>
                          <li>
                            <p class="font-medium">{exp["role"]}</p>
                            <p class="text-xs text-[var(--color-text-muted)]">
                              {exp["company"]}
                              <%= if exp["period"] && exp["period"] != "" do %>
                                · {exp["period"]}
                              <% end %>
                            </p>
                          </li>
                        <% end %>
                      </ul>
                    </section>
                  <% end %>
                  <%= if (@profile_user.education || []) != [] do %>
                    <section class="red-surface rounded-xl p-5 space-y-3">
                      <h2 class="text-sm font-semibold">Education</h2>
                      <ul class="space-y-2.5 text-sm">
                        <%= for edu <- @profile_user.education do %>
                          <li>
                            <p class="font-medium">{edu["degree"]}</p>
                            <p class="text-xs text-[var(--color-text-muted)]">
                              {edu["school"]}
                              <%= if edu["period"] && edu["period"] != "" do %>
                                · {edu["period"]}
                              <% end %>
                            </p>
                          </li>
                        <% end %>
                      </ul>
                    </section>
                  <% end %>
                </div>
              <% end %>

              <div
                role="tablist"
                aria-label="Profile sections"
                class="flex items-center gap-1 border-b border-[var(--color-border)] overflow-x-auto"
              >
                <%= for {key, label} <- @tabs do %>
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
                      description="Public projects owned or joined appear here."
                    />
                  <% else %>
                    <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                      <%= for project <- @projects do %>
                        <DesignSystem.project_card project={project} />
                      <% end %>
                    </div>
                  <% end %>
                <% :achievements -> %>
                  <div class="space-y-4">
                    <section class="red-surface rounded-xl p-6 space-y-4">
                      <div>
                        <h2 class="text-base font-semibold">Transparent Reputation Breakdown</h2>
                        <p class="text-xs text-[var(--color-text-muted)] mt-1">
                          Project Red calculates reputation from verified contributions — never from token balances or likes alone.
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

                    <section class="red-surface rounded-xl p-6 space-y-3">
                      <h2 class="text-base font-semibold">Achievements</h2>
                      <%= if @achievements == [] do %>
                        <p class="text-xs text-[var(--color-text-muted)]">
                          No achievement badges awarded yet. Contributing to projects and answering discussions unlocks badges.
                        </p>
                      <% else %>
                        <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                          <%= for badge <- @achievements do %>
                            <div class="p-3 rounded-lg bg-[var(--color-surface-alt)] border border-[var(--color-border)] flex items-start gap-2.5">
                              <.icon
                                name={badge.icon}
                                class="w-5 h-5 text-[var(--color-primary)] shrink-0 mt-0.5"
                              />
                              <div>
                                <p class="text-sm font-semibold">{badge.title}</p>
                                <p class="text-xs text-[var(--color-text-muted)]">
                                  {badge.description}
                                </p>
                              </div>
                            </div>
                          <% end %>
                        </div>
                      <% end %>
                    </section>
                  </div>
                <% :activity -> %>
                  <%= if not @show_activity? do %>
                    <DesignSystem.empty_state
                      icon="hero-eye-slash"
                      title="Activity is hidden"
                      description="This member keeps their contribution activity private."
                    />
                  <% else %>
                    <div class="grid grid-cols-3 gap-3">
                      <DesignSystem.stat_card label="Published Posts" value={@published_count} />
                      <DesignSystem.stat_card label="Projects" value={length(@projects)} />
                      <DesignSystem.stat_card label="Solutions" value={@solutions_count} />
                    </div>
                    <%= if @activities == [] do %>
                      <DesignSystem.empty_state
                        icon="hero-bolt"
                        title="No recent recorded activity"
                        description="Project milestones, commits, and community actions appear here."
                      />
                    <% else %>
                      <ul class="red-surface rounded-xl divide-y divide-[var(--color-border)]">
                        <%= for act <- @activities do %>
                          <li class="p-4 text-sm flex items-center justify-between gap-3">
                            <span>{act.action}</span>
                            <span class="text-xs text-[var(--color-text-subtle)]">
                              {Calendar.strftime(act.inserted_at, "%b %d, %Y")}
                            </span>
                          </li>
                        <% end %>
                      </ul>
                    <% end %>
                  <% end %>
              <% end %>
          <% end %>
        </div>
      </div>
    </Layouts.app>
    """
  end
end
