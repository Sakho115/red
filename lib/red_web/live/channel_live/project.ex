defmodule RedWeb.ChannelLive.Project do
  @moduledoc """
  Project-scoped channel workspace showing linked milestones, tasks, and quick actions
  inside the Light/Dark DesignSystem without unauthenticated leaks or dead buttons.
  """
  use RedWeb, :live_view

  alias Red.Communities
  alias Red.Messaging
  alias Red.Projects
  alias Red.Repo

  @impl true
  def mount(_params, %{"channel_id" => channel_id} = session, socket) do
    user_id = Map.get(session, "current_user_id")

    with {:ok, channel} <- Messaging.get_channel(channel_id),
         true <- is_nil(user_id) or Communities.can_access_channel?(channel, user_id),
         project when not is_nil(project) <-
           Repo.preload(channel, :project_resource).project_resource,
         true <- Projects.can_view_project?(project, user_id) do
      {:ok,
       socket
       |> assign(:forbidden?, false)
       |> assign(:active_channel, channel)
       |> assign(:project, project)
       |> assign(:can_edit?, Projects.RBAC.can?(project, user_id, "editor"))
       |> assign(:milestones, Projects.list_milestones(project.id))
       |> assign(:tasks, Projects.list_tasks(project.id))
       |> assign(:activities, Projects.list_project_activities(project.id, 10)), layout: false}
    else
      nil ->
        {:ok,
         socket
         |> assign(:forbidden?, false)
         |> assign(:project, nil), layout: false}

      _ ->
        {:ok,
         socket
         |> assign(:forbidden?, true)
         |> assign(:project, nil), layout: false}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex-1 flex flex-col bg-[var(--color-bg)] text-[var(--color-text)] overflow-y-auto p-6">
      <%= cond do %>
        <% @forbidden? -> %>
          <div class="flex-1 flex flex-col items-center justify-center text-center py-16">
            <.icon name="hero-lock-closed" class="w-10 h-10 text-[var(--color-text-subtle)] mb-3" />
            <h3 class="text-lg font-semibold">Workspace Unavailable</h3>
            <p class="text-xs text-[var(--color-text-muted)] mt-1 max-w-sm">
              You do not have permission to access this project channel.
            </p>
          </div>
        <% @project -> %>
          <div class="max-w-5xl w-full mx-auto space-y-6">
            <div class="red-surface rounded-2xl p-6 flex flex-wrap items-center justify-between gap-4">
              <div>
                <h2 class="text-xl font-bold">{@project.name}</h2>
                <p class="text-sm text-[var(--color-text-muted)] mt-1">{@project.description}</p>
              </div>
              <div class="flex flex-wrap gap-2">
                <.link
                  navigate={~p"/projects/#{@project.id}"}
                  class="red-btn-primary px-4 py-2 text-xs"
                >
                  Open Full Workspace
                </.link>
                <.link navigate={~p"/vault"} class="red-btn-secondary px-4 py-2 text-xs">
                  Open Vault
                </.link>
              </div>
            </div>

            <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
              <div class="red-surface rounded-xl p-5 space-y-3">
                <h3 class="text-sm font-semibold">Milestones ({length(@milestones)})</h3>
                <%= if @milestones == [] do %>
                  <p class="text-xs text-[var(--color-text-subtle)]">No milestones scheduled.</p>
                <% else %>
                  <ul class="space-y-2 text-xs">
                    <%= for m <- @milestones do %>
                      <li class="flex items-center justify-between border border-[var(--color-border)] rounded-lg px-3 py-2">
                        <span class="font-medium">{m.title}</span>
                        <span class="text-[var(--color-text-subtle)]">{m.status}</span>
                      </li>
                    <% end %>
                  </ul>
                <% end %>
              </div>

              <div class="red-surface rounded-xl p-5 space-y-3">
                <h3 class="text-sm font-semibold">Tasks ({length(@tasks)})</h3>
                <%= if @tasks == [] do %>
                  <p class="text-xs text-[var(--color-text-subtle)]">No active tasks.</p>
                <% else %>
                  <ul class="space-y-2 text-xs">
                    <%= for t <- Enum.take(@tasks, 6) do %>
                      <li class="flex items-center justify-between border border-[var(--color-border)] rounded-lg px-3 py-2">
                        <span class="font-medium">{t.title}</span>
                        <span class="text-[var(--color-primary)]">{t.status}</span>
                      </li>
                    <% end %>
                  </ul>
                <% end %>
              </div>
            </div>

            <div class="red-surface rounded-xl p-5 space-y-3">
              <h3 class="text-sm font-semibold">Recent Project Activity</h3>
              <%= if @activities == [] do %>
                <p class="text-xs text-[var(--color-text-subtle)]">No recent updates yet.</p>
              <% else %>
                <ul class="space-y-2 text-xs text-[var(--color-text-muted)]">
                  <%= for act <- @activities do %>
                    <li>
                      <strong class="text-[var(--color-text)]">@{act.user.username}</strong>
                      {String.replace(act.action_type, "_", " ")}
                    </li>
                  <% end %>
                </ul>
              <% end %>
            </div>
          </div>
        <% true -> %>
          <div class="flex-1 flex flex-col items-center justify-center text-center py-20">
            <div class="w-16 h-16 rounded-2xl bg-[var(--color-surface-alt)] flex items-center justify-center mb-4 border border-[var(--color-border)]">
              <.icon name="hero-briefcase" class="h-8 w-8 text-[var(--color-text-subtle)]" />
            </div>
            <h3 class="text-lg font-bold mb-1">No Project Linked</h3>
            <p class="text-xs text-[var(--color-text-muted)] max-w-xs mb-5">
              This project channel has no linked workspace yet. Browse or create a project below.
            </p>
            <.link navigate={~p"/projects"} class="red-btn-primary px-5 py-2 text-xs">
              Browse Projects
            </.link>
          </div>
      <% end %>
    </div>
    """
  end
end
