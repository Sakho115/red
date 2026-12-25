defmodule RedWeb.SearchLive do
  @moduledoc """
  Global permission-aware PostgreSQL search across public users, posts,
  projects, communities, discussions, events, and public files.
  """
  use RedWeb, :live_view

  alias Red.Search
  alias RedWeb.DesignSystem

  @empty_results %{
    users: [],
    posts: [],
    projects: [],
    communities: [],
    threads: [],
    events: [],
    files: []
  }

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Search")
     |> assign(:query, "")
     |> assign(:results, @empty_results)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    q = Map.get(params, "q", "") |> String.trim()
    results = if q == "", do: @empty_results, else: Search.global_search(q)

    {:noreply,
     socket
     |> assign(:query, q)
     |> assign(:results, results)}
  end

  @impl true
  def handle_event("search", %{"q" => q}, socket) do
    {:noreply, push_patch(socket, to: ~p"/search?q=#{String.trim(q)}")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render current_user={@current_user} active_tab={:search} />

        <div class="flex-1 min-w-0 max-w-4xl mx-auto px-4 sm:px-6 py-6 space-y-6">
          <DesignSystem.page_header
            title="Search"
            subtitle="Find people, posts, projects, communities, discussions, and events."
          />

          <form id="global-search-form" phx-submit="search" class="flex gap-2">
            <input
              type="search"
              name="q"
              value={@query}
              placeholder="Search Project Red..."
              aria-label="Global search"
              class="red-input"
            />
            <button type="submit" class="red-btn-primary px-5 py-2 text-sm shrink-0 cursor-pointer">
              Search
            </button>
          </form>

          <%= if @query == "" do %>
            <DesignSystem.empty_state
              icon="hero-magnifying-glass"
              title="Search across Project Red"
              description="Try searching a username, topic, hashtag, technology, project name, or community."
            />
          <% else %>
            <div class="space-y-6">
              <%= if @results.users != [] do %>
                <section class="space-y-2.5">
                  <h2 class="text-sm font-semibold">People ({length(@results.users)})</h2>
                  <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                    <%= for user <- @results.users do %>
                      <.link
                        navigate={~p"/u/#{user.username}"}
                        class="red-surface rounded-xl p-3.5 flex items-center gap-3 hover:border-[var(--color-border-strong)]"
                      >
                        <DesignSystem.avatar
                          src={user.avatar_url}
                          name={user.display_name || user.username}
                          size="sm"
                        />
                        <div class="min-w-0">
                          <p class="text-sm font-medium truncate">
                            {user.display_name || user.username}
                          </p>
                          <p class="text-xs text-[var(--color-text-subtle)] truncate">
                            @{user.username}
                          </p>
                        </div>
                      </.link>
                    <% end %>
                  </div>
                </section>
              <% end %>

              <%= if @results.projects != [] do %>
                <section class="space-y-2.5">
                  <h2 class="text-sm font-semibold">Projects ({length(@results.projects)})</h2>
                  <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                    <%= for project <- @results.projects do %>
                      <DesignSystem.project_card project={project} />
                    <% end %>
                  </div>
                </section>
              <% end %>

              <%= if @results.communities != [] do %>
                <section class="space-y-2.5">
                  <h2 class="text-sm font-semibold">Communities ({length(@results.communities)})</h2>
                  <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                    <%= for server <- @results.communities do %>
                      <DesignSystem.community_card server={server} />
                    <% end %>
                  </div>
                </section>
              <% end %>

              <%= if @results.posts != [] do %>
                <section class="space-y-2.5">
                  <h2 class="text-sm font-semibold">Posts ({length(@results.posts)})</h2>
                  <div class="space-y-3">
                    <%= for post <- @results.posts do %>
                      <DesignSystem.social_post_card
                        post={post}
                        current_user={@current_user}
                        show_actions={false}
                      />
                    <% end %>
                  </div>
                </section>
              <% end %>

              <%= if @results.threads != [] do %>
                <section class="space-y-2.5">
                  <h2 class="text-sm font-semibold">Discussions ({length(@results.threads)})</h2>
                  <div class="space-y-2">
                    <%= for thread <- @results.threads do %>
                      <.link
                        navigate={~p"/threads/#{thread.id}"}
                        class="block red-surface rounded-xl p-4 hover:border-[var(--color-border-strong)]"
                      >
                        <p class="text-sm font-semibold">{thread.title}</p>
                        <p class="text-xs text-[var(--color-text-muted)] line-clamp-2 mt-1">
                          {thread.content}
                        </p>
                      </.link>
                    <% end %>
                  </div>
                </section>
              <% end %>

              <%= if @results.events != [] do %>
                <section class="space-y-2.5">
                  <h2 class="text-sm font-semibold">Events ({length(@results.events)})</h2>
                  <div class="space-y-2">
                    <%= for event <- @results.events do %>
                      <div class="red-surface rounded-xl p-4">
                        <p class="text-sm font-semibold">{event.title}</p>
                        <p class="text-xs text-[var(--color-text-muted)] mt-1">{event.description}</p>
                      </div>
                    <% end %>
                  </div>
                </section>
              <% end %>

              <%= if @results.users == [] and @results.posts == [] and @results.projects == [] and @results.communities == [] and @results.threads == [] and @results.events == [] and @results.files == [] do %>
                <DesignSystem.empty_state
                  icon="hero-magnifying-glass"
                  title="No results found"
                  description={"We couldn't find anything matching \"#{@query}\"."}
                />
              <% end %>
            </div>
          <% end %>
        </div>

        <DesignSystem.mobile_bottom_nav active_tab={:explore} />
      </div>
    </Layouts.app>
    """
  end
end
