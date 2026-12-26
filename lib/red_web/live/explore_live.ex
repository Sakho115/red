defmodule RedWeb.ExploreLive do
  @moduledoc """
  Unified discovery view for communities, public projects, and developers.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Communities
  alias Red.Projects
  alias Red.Social
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user
    joined_ids = Communities.list_user_servers(user.id) |> MapSet.new(& &1.id)

    {:ok,
     socket
     |> assign(:page_title, "Explore")
     |> assign(:joined_ids, joined_ids)
     |> assign(:status_filter, "")
     |> assign(:open_only, false)
     |> assign(:communities, Communities.list_public_servers(12))
     |> assign(:projects, Projects.list_public_projects())
     |> assign(:developers, Accounts.list_suggested_users(user.id, 8))}
  end

  @impl true
  def handle_event("filter_projects", params, socket) do
    status = Map.get(params, "status", "")
    open_only = Map.get(params, "open_only") == "true"

    {:noreply,
     socket
     |> assign(:status_filter, status)
     |> assign(:open_only, open_only)
     |> assign(:projects, Projects.list_public_projects(status: status, open_only: open_only))}
  end

  def handle_event("join_server", %{"id" => server_id}, socket) do
    case Communities.join_server(server_id, socket.assigns.current_user.id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:joined_ids, MapSet.put(socket.assigns.joined_ids, server_id))
         |> put_flash(:info, "Joined community.")}

      {:error, :approval_required} ->
        {:noreply, put_flash(socket, :info, "This community requires moderator approval.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not join community.")}
    end
  end

  def handle_event("request_membership", %{"id" => server_id}, socket) do
    case Communities.request_membership(server_id, socket.assigns.current_user.id) do
      {:ok, _} ->
        {:noreply, put_flash(socket, :info, "Membership request sent to community moderators.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not submit membership request.")}
    end
  end

  def handle_event("follow_user", %{"id" => target_id}, socket) do
    _ = Social.follow_user(socket.assigns.current_user.id, target_id)
    {:noreply, put_flash(socket, :info, "Following user.")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render current_user={@current_user} active_tab={:explore} />

        <div class="flex-1 min-w-0 max-w-6xl mx-auto px-4 sm:px-6 py-6 space-y-10">
          <DesignSystem.page_header
            title="Explore Project Red"
            subtitle="Discover public communities, open developer projects, and builders to follow."
          >
            <:actions>
              <.link
                navigate={~p"/dms?new=community"}
                class="red-btn-primary px-3.5 py-2 text-sm inline-flex items-center gap-1.5"
              >
                <.icon name="hero-plus" class="w-4 h-4" />
                <span>Create community</span>
              </.link>
              <.link
                navigate={~p"/search"}
                class="red-btn-secondary px-3.5 py-2 text-sm inline-flex items-center gap-1.5"
              >
                <.icon name="hero-magnifying-glass" class="w-4 h-4" />
                <span>Global search</span>
              </.link>
            </:actions>
          </DesignSystem.page_header>

          <section class="space-y-4">
            <h2 class="text-lg font-semibold">Communities</h2>
            <%= if @communities == [] do %>
              <DesignSystem.empty_state
                icon="hero-user-group"
                title="No public communities yet"
                description="Public communities created on Project Red will appear here for anyone to join."
              />
            <% else %>
              <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
                <%= for server <- @communities do %>
                  <DesignSystem.community_card
                    server={server}
                    joined={MapSet.member?(@joined_ids, server.id)}
                  />
                <% end %>
              </div>
            <% end %>
          </section>

          <section class="space-y-4">
            <div class="flex flex-wrap items-center justify-between gap-3">
              <h2 class="text-lg font-semibold">Projects</h2>
              <form
                id="explore-project-filter"
                phx-change="filter_projects"
                class="flex flex-wrap items-center gap-2 text-xs"
              >
                <select name="status" class="red-input !w-auto !py-1.5 !text-xs">
                  <option value="" selected={@status_filter == ""}>All statuses</option>
                  <option value="idea" selected={@status_filter == "idea"}>Idea</option>
                  <option value="planning" selected={@status_filter == "planning"}>Planning</option>
                  <option value="building" selected={@status_filter == "building"}>Building</option>
                  <option value="testing" selected={@status_filter == "testing"}>Testing</option>
                  <option value="released" selected={@status_filter == "released"}>Released</option>
                </select>
                <label class="inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg red-surface cursor-pointer">
                  <input type="checkbox" name="open_only" value="true" checked={@open_only} />
                  <span>Open collaboration</span>
                </label>
              </form>
            </div>

            <%= if @projects == [] do %>
              <DesignSystem.empty_state
                icon="hero-folder"
                title="No matching projects"
                description="Create a new project or adjust your filters to see more results."
              >
                <:action>
                  <.link navigate={~p"/projects/new"} class="red-btn-primary px-4 py-2 text-sm">
                    Create project
                  </.link>
                </:action>
              </DesignSystem.empty_state>
            <% else %>
              <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
                <%= for project <- @projects do %>
                  <DesignSystem.project_card project={project} />
                <% end %>
              </div>
            <% end %>
          </section>

          <section class="space-y-4">
            <h2 class="text-lg font-semibold">People to Follow</h2>
            <%= if @developers == [] do %>
              <DesignSystem.empty_state
                icon="hero-users"
                title="No discoverable profiles yet"
                description="Public profiles appear here once members complete onboarding."
              />
            <% else %>
              <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
                <%= for dev <- @developers do %>
                  <div class="red-surface rounded-xl p-4 space-y-3">
                    <div class="flex items-center gap-3">
                      <DesignSystem.avatar
                        src={dev.avatar_url}
                        name={dev.display_name || dev.username}
                        size="md"
                      />
                      <div class="min-w-0">
                        <.link
                          navigate={~p"/u/#{dev.username}"}
                          class="text-sm font-semibold hover:underline truncate block"
                        >
                          {dev.display_name || dev.username}
                        </.link>
                        <p class="text-xs text-[var(--color-text-subtle)] truncate">
                          @{dev.username}
                        </p>
                      </div>
                    </div>
                    <p class="text-xs text-[var(--color-text-muted)] line-clamp-2">
                      {dev.bio || "Builder on Project Red."}
                    </p>
                    <button
                      type="button"
                      phx-click="follow_user"
                      phx-value-id={dev.id}
                      class="w-full red-btn-secondary py-1.5 text-xs cursor-pointer"
                    >
                      Follow
                    </button>
                  </div>
                <% end %>
              </div>
            <% end %>
          </section>
        </div>

        <DesignSystem.mobile_bottom_nav active_tab={:explore} />
      </div>
    </Layouts.app>
    """
  end
end
