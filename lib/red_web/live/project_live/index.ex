defmodule RedWeb.ProjectLive.Index do
  @moduledoc """
  Project Discovery & Collaborative Engineering Workspace LiveView.

  Mounted cleanly inside `AppLive.Index` as `"projects-app"`, enforcing
  project visibility and RBAC permissions (`viewer`, `editor`, `admin`, `owner`),
  milestones/tasks, contributor invitations, collaboration requests, follow/bookmark,
  announcements, activity timeline, and live GitHub commit inspection.
  """
  use RedWeb, :live_view

  alias Red.Integrations.Git
  alias Red.Projects
  alias Red.Projects.{CollaborationRequest, Milestone, Project, RBAC, Task}
  alias Red.Social.Discussions
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, session, socket) do
    action = Map.get(session, "nested_action", :projects)
    params = Map.get(session, "nested_params", %{})
    {:ok, user} = Red.Accounts.get(session["current_user_id"])

    socket =
      socket
      |> assign(:current_user, user)
      |> assign(:live_action, action)
      |> assign(:show_modal, false)
      |> assign(:show_project, false)
      |> assign(:forbidden?, false)
      |> assign(:active_tab, "overview")
      |> assign(:filters, %{
        "search" => "",
        "status" => "all",
        "category" => "all",
        "primary_language" => "all",
        "tech" => "",
        "skill" => "",
        "open_only" => "false",
        "open_source" => "false"
      })
      |> assign(:projects, [])
      |> assign(:project, nil)
      |> assign(:user_role, nil)
      |> assign(:members, [])
      |> assign(:milestones, [])
      |> assign(:tasks, [])
      |> assign(:announcements, [])
      |> assign(:activities, [])
      |> assign(:project_threads, [])
      |> assign(:collaboration_requests, [])
      |> assign(:invitations, [])
      |> assign(:pending_invitation, nil)
      |> assign(:following?, false)
      |> assign(:bookmarked?, false)
      |> assign(:follower_count, 0)
      |> assign(:commits_state, :idle)
      |> assign(:commits, [])
      |> assign(:milestone_form, to_form(Milestone.changeset(%Milestone{}, %{})))
      |> assign(:task_form, to_form(Task.changeset(%Task{}, %{})))
      |> assign(
        :collab_form,
        to_form(CollaborationRequest.changeset(%CollaborationRequest{}, %{}))
      )
      |> assign(:invite_form, to_form(%{"username" => "", "role" => "editor"}, as: :invite))
      |> assign(:announcement_form, to_form(%{"title" => "", "body" => ""}, as: :announcement))
      |> apply_action(action, params)

    {:ok, socket, layout: false}
  end

  defp apply_action(socket, :projects, _params) do
    projects = load_filtered_projects(socket.assigns.current_user.id, socket.assigns.filters)

    socket
    |> assign(:page_title, "Project Workspaces")
    |> assign(:show_modal, false)
    |> assign(:show_project, false)
    |> assign(:projects, projects)
  end

  defp apply_action(socket, :projects_new, _params) do
    user_id = socket.assigns.current_user.id

    socket
    |> assign(:page_title, "New Project")
    |> assign(:show_modal, true)
    |> assign(:show_project, false)
    |> assign(:project, %Project{owner_id: user_id})
    |> assign(:form, to_form(Projects.change_project(%Project{owner_id: user_id})))
  end

  defp apply_action(socket, :projects_edit, %{"id" => id}) do
    user = socket.assigns.current_user
    project = Projects.get_project!(id)

    if RBAC.can?(project, user.id, "admin") do
      socket
      |> assign(:page_title, "Edit Project")
      |> assign(:show_modal, true)
      |> assign(:show_project, false)
      |> assign(:project, project)
      |> assign(:form, to_form(Projects.change_project(project)))
    else
      socket
      |> put_flash(:error, "You need admin or owner permission to edit this project.")
      |> push_navigate(to: ~p"/projects")
    end
  end

  defp apply_action(socket, :projects_show, %{"id" => id}) do
    user = socket.assigns.current_user

    case Projects.get_project_for_viewer(id, user.id) do
      {:ok, project} ->
        socket
        |> assign(:page_title, "Show Project")
        |> assign(:show_modal, false)
        |> assign(:show_project, true)
        |> assign(:forbidden?, false)
        |> assign(:project, project)
        |> refresh_project_workspace(project, user)

      {:error, _reason} ->
        socket
        |> assign(:page_title, "Project Unavailable")
        |> assign(:show_modal, false)
        |> assign(:show_project, true)
        |> assign(:forbidden?, true)
        |> assign(:project, nil)
    end
  end

  defp refresh_project_workspace(socket, project, user) do
    members = RBAC.list_members(project.id)
    invitations = Projects.list_project_invitations(project.id)

    pending_invitation =
      Enum.find(invitations, &(&1.invitee_id == user.id and &1.status == "pending"))

    collab_requests =
      if RBAC.can?(project, user.id, "admin") do
        Projects.list_collaboration_requests(project.id)
      else
        []
      end

    socket
    |> assign(:user_role, RBAC.get_role(project, user.id))
    |> assign(:members, members)
    |> assign(:milestones, Projects.list_milestones(project.id))
    |> assign(:tasks, Projects.list_tasks(project.id))
    |> assign(:announcements, Projects.list_project_announcements(project.id))
    |> assign(:activities, Projects.list_project_activities(project.id))
    |> assign(:project_threads, Discussions.list_threads_filtered(project_id: project.id))
    |> assign(:collaboration_requests, collab_requests)
    |> assign(:invitations, invitations)
    |> assign(:pending_invitation, pending_invitation)
    |> assign(:following?, Projects.following_project?(project.id, user.id))
    |> assign(:bookmarked?, Projects.bookmarked_project?(project.id, user.id))
    |> assign(:follower_count, Projects.count_project_followers(project.id))
  end

  defp load_filtered_projects(user_id, filters) do
    Projects.list_visible_projects(user_id,
      search: filters["search"],
      status: filters["status"],
      category: filters["category"],
      primary_language: filters["primary_language"],
      tech: filters["tech"],
      skill: filters["skill"],
      open_only: filters["open_only"] == "true",
      open_source: filters["open_source"] == "true"
    )
  end

  @impl true
  def handle_event("filter_projects", %{"filters" => filter_params}, socket) do
    merged = Map.merge(socket.assigns.filters, filter_params)
    projects = load_filtered_projects(socket.assigns.current_user.id, merged)
    {:noreply, socket |> assign(:filters, merged) |> assign(:projects, projects)}
  end

  def handle_event("clear_filters", _params, socket) do
    defaults = %{
      "search" => "",
      "status" => "all",
      "category" => "all",
      "primary_language" => "all",
      "tech" => "",
      "skill" => "",
      "open_only" => "false",
      "open_source" => "false"
    }

    projects = load_filtered_projects(socket.assigns.current_user.id, defaults)
    {:noreply, socket |> assign(:filters, defaults) |> assign(:projects, projects)}
  end

  def handle_event("switch_tab", %{"tab" => tab}, socket)
      when tab in ~w(overview tasks team activity) do
    {:noreply, assign(socket, :active_tab, tab)}
  end

  def handle_event("validate", %{"project" => project_params}, socket) do
    changeset =
      (socket.assigns.project || %Project{})
      |> Projects.change_project(project_params)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, form: to_form(changeset))}
  end

  def handle_event("save", %{"project" => project_params}, socket) do
    save_project(socket, socket.assigns.live_action, project_params)
  end

  def handle_event("delete", %{"id" => id}, socket) do
    project = Projects.get_project!(id)

    case Projects.delete_project_authorized(project, socket.assigns.current_user.id) do
      {:ok, _} ->
        projects = load_filtered_projects(socket.assigns.current_user.id, socket.assigns.filters)
        {:noreply, socket |> assign(:projects, projects) |> put_flash(:info, "Project deleted.")}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, "Only the project owner can delete a project.")}
    end
  end

  def handle_event("toggle_follow", _params, socket) do
    project = socket.assigns.project
    user = socket.assigns.current_user

    case Projects.toggle_follow_project(project.id, user.id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:following?, Projects.following_project?(project.id, user.id))
         |> assign(:follower_count, Projects.count_project_followers(project.id))}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("toggle_bookmark", _params, socket) do
    project = socket.assigns.project
    user = socket.assigns.current_user

    case Projects.toggle_bookmark_project(project.id, user.id) do
      {:ok, _} ->
        {:noreply,
         assign(socket, :bookmarked?, Projects.bookmarked_project?(project.id, user.id))}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("load_commits", _params, socket) do
    project = socket.assigns.project

    case Git.fetch_recent_commits(project.repo_url) do
      {:ok, commits} ->
        {:noreply, socket |> assign(:commits_state, :loaded) |> assign(:commits, commits)}

      {:error, reason} ->
        {:noreply, socket |> assign(:commits_state, {:error, reason}) |> assign(:commits, [])}
    end
  end

  def handle_event("create_announcement", %{"announcement" => attrs}, socket) do
    project = socket.assigns.project
    user = socket.assigns.current_user

    case Projects.create_announcement_authorized(project.id, user.id, attrs) do
      {:ok, _} ->
        {:noreply,
         socket
         |> refresh_project_workspace(project, user)
         |> assign(:announcement_form, to_form(%{"title" => "", "body" => ""}, as: :announcement))
         |> put_flash(:info, "Project announcement published.")}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, "Editor access required to post announcements.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Title and message are required.")}
    end
  end

  def handle_event("create_milestone", %{"milestone" => attrs}, socket) do
    project = socket.assigns.project
    user = socket.assigns.current_user

    case Projects.create_milestone_authorized(project.id, user.id, attrs) do
      {:ok, _} ->
        {:noreply,
         socket
         |> refresh_project_workspace(project, user)
         |> assign(:milestone_form, to_form(Milestone.changeset(%Milestone{}, %{})))
         |> put_flash(:info, "Milestone created.")}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, "Editor permission required.")}

      {:error, changeset} ->
        {:noreply, assign(socket, :milestone_form, to_form(changeset))}
    end
  end

  def handle_event("update_milestone_status", %{"id" => id, "status" => status}, socket) do
    project = socket.assigns.project
    user = socket.assigns.current_user

    case Projects.update_milestone_status_authorized(id, user.id, status) do
      {:ok, _} ->
        {:noreply, refresh_project_workspace(socket, project, user)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not update milestone.")}
    end
  end

  def handle_event("create_task", %{"task" => attrs}, socket) do
    project = socket.assigns.project
    user = socket.assigns.current_user

    case Projects.create_task_authorized(project.id, user.id, attrs) do
      {:ok, _} ->
        {:noreply,
         socket
         |> refresh_project_workspace(project, user)
         |> assign(:task_form, to_form(Task.changeset(%Task{}, %{})))
         |> put_flash(:info, "Task added.")}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, "Editor permission required.")}

      {:error, changeset} ->
        {:noreply, assign(socket, :task_form, to_form(changeset))}
    end
  end

  def handle_event("update_task_status", %{"id" => id, "status" => status}, socket) do
    project = socket.assigns.project
    user = socket.assigns.current_user

    case Projects.update_task_status_authorized(id, user.id, status) do
      {:ok, _} ->
        {:noreply, refresh_project_workspace(socket, project, user)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not update task status.")}
    end
  end

  def handle_event(
        "invite_contributor",
        %{"invite" => %{"username" => uname, "role" => role}},
        socket
      ) do
    project = socket.assigns.project
    user = socket.assigns.current_user

    case Projects.invite_contributor(project.id, user.id, uname, role) do
      {:ok, _} ->
        {:noreply,
         socket
         |> refresh_project_workspace(project, user)
         |> assign(:invite_form, to_form(%{"username" => "", "role" => "editor"}, as: :invite))
         |> put_flash(:info, "Contributor invited.")}

      {:error, :user_not_found} ->
        {:noreply, put_flash(socket, :error, "Developer @#{uname} not found.")}

      {:error, :already_member} ->
        {:noreply, put_flash(socket, :error, "Developer is already on this project.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not send invitation.")}
    end
  end

  def handle_event("respond_invitation", %{"id" => inv_id, "decision" => decision}, socket) do
    project = socket.assigns.project
    user = socket.assigns.current_user

    case Projects.respond_to_invitation(inv_id, user.id, decision) do
      {:ok, _} ->
        {:noreply,
         socket
         |> refresh_project_workspace(project, user)
         |> put_flash(:info, "Invitation #{decision}.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Unable to respond to invitation.")}
    end
  end

  def handle_event("request_collaboration", %{"collaboration_request" => attrs}, socket) do
    project = socket.assigns.project
    user = socket.assigns.current_user

    case Projects.request_collaboration(project.id, user.id, attrs) do
      {:ok, _} ->
        {:noreply,
         socket
         |> refresh_project_workspace(project, user)
         |> put_flash(:info, "Collaboration request sent.")}

      {:error, changeset} ->
        {:noreply,
         socket
         |> assign(:collab_form, to_form(changeset))
         |> put_flash(:error, "Could not submit request (already submitted or invalid).")}
    end
  end

  def handle_event("review_request", %{"id" => req_id, "decision" => decision}, socket) do
    project = socket.assigns.project
    user = socket.assigns.current_user

    case Projects.review_collaboration_request(req_id, user.id, decision) do
      {:ok, _} ->
        {:noreply,
         socket
         |> refresh_project_workspace(project, user)
         |> put_flash(:info, "Request #{decision}.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Admin access required to review requests.")}
    end
  end

  defp save_project(socket, :projects_edit, project_params) do
    user_id = socket.assigns.current_user.id

    case Projects.update_project_authorized(socket.assigns.project, user_id, project_params) do
      {:ok, _project} ->
        {:noreply,
         socket
         |> put_flash(:info, "Project updated successfully")
         |> push_navigate(to: ~p"/projects")}

      {:error, :unauthorized} ->
        {:noreply,
         socket
         |> put_flash(:error, "You are not authorized to update this project.")
         |> push_navigate(to: ~p"/projects")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save_project(socket, :projects_new, project_params) do
    user_id = socket.assigns.current_user.id

    case Projects.create_project_for_user(project_params, user_id) do
      {:ok, _project} ->
        {:noreply,
         socket
         |> put_flash(:info, "Project created successfully")
         |> push_navigate(to: ~p"/projects")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp can_edit_project?(project, user_id) do
    RBAC.can?(project, user_id, "admin")
  end

  defp can_edit_content?(project, user_id) do
    RBAC.can?(project, user_id, "editor")
  end

  defp commit_short_sha(sha) when is_binary(sha), do: String.slice(sha, 0, 7)
  defp commit_short_sha(_), do: "-------"

  defp csv_value(list) when is_list(list), do: Enum.join(list, ", ")
  defp csv_value(str) when is_binary(str), do: str
  defp csv_value(_), do: ""

  @impl true
  def render(assigns) do
    ~H"""
    <div class="h-full flex flex-col bg-[var(--color-bg)] text-[var(--color-text)] relative overflow-hidden">
      <%= if @show_project do %>
        <%= if @forbidden? or is_nil(@project) do %>
          <div class="flex-1 flex flex-col items-center justify-center p-10 text-center">
            <.icon name="hero-lock-closed" class="w-10 h-10 text-[var(--color-text-subtle)] mb-3" />
            <h1 class="text-xl font-semibold">Project unavailable</h1>
            <p class="mt-1 text-sm text-[var(--color-text-muted)] max-w-md">
              This project either does not exist or is restricted to collaborators.
            </p>
            <.link navigate={~p"/projects"} class="red-btn-secondary px-4 py-2 text-sm mt-4">
              &larr; Back to projects
            </.link>
          </div>
        <% else %>
          <div class="flex-1 overflow-y-auto p-6 space-y-6">
            <div class="max-w-5xl mx-auto space-y-6">
              <div>
                <.link
                  navigate={~p"/projects"}
                  class="text-xs font-medium text-[var(--color-text-muted)] hover:text-[var(--color-primary)]"
                >
                  &larr; Back to projects
                </.link>
              </div>

              <%= if @pending_invitation do %>
                <div
                  id="project-invitation-banner"
                  class="red-surface rounded-xl p-4 border-[var(--color-primary)] bg-[var(--color-primary-soft)] flex flex-wrap items-center justify-between gap-3"
                >
                  <p class="text-sm font-medium">
                    You have a pending invitation to join this project as <strong>{@pending_invitation.role}</strong>.
                  </p>
                  <div class="flex gap-2">
                    <button
                      type="button"
                      phx-click="respond_invitation"
                      phx-value-id={@pending_invitation.id}
                      phx-value-decision="accepted"
                      class="red-btn-primary px-3 py-1.5 text-xs cursor-pointer"
                    >
                      Accept Invitation
                    </button>
                    <button
                      type="button"
                      phx-click="respond_invitation"
                      phx-value-id={@pending_invitation.id}
                      phx-value-decision="declined"
                      class="red-btn-secondary px-3 py-1.5 text-xs cursor-pointer"
                    >
                      Decline
                    </button>
                  </div>
                </div>
              <% end %>

              <section class="red-surface rounded-2xl p-6 space-y-4">
                <div class="flex flex-wrap items-start justify-between gap-4">
                  <div class="space-y-1.5">
                    <div class="flex flex-wrap items-center gap-2">
                      <DesignSystem.pill_badge tone="primary">
                        {@project.status}
                      </DesignSystem.pill_badge>
                      <DesignSystem.pill_badge>{@project.visibility}</DesignSystem.pill_badge>
                      <%= if @project.primary_language do %>
                        <DesignSystem.pill_badge tone="accent">
                          {@project.primary_language}
                        </DesignSystem.pill_badge>
                      <% end %>
                      <%= if @project.looking_for_developers do %>
                        <DesignSystem.pill_badge tone="success">
                          Open to collaborators
                        </DesignSystem.pill_badge>
                      <% end %>
                    </div>
                    <h1 class="text-2xl font-bold tracking-tight">
                      Show Project: {@project.name}
                    </h1>
                    <p class="text-sm text-[var(--color-text-muted)] max-w-3xl">
                      {@project.description}
                    </p>
                  </div>

                  <div class="flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      id="follow-project-btn"
                      phx-click="toggle_follow"
                      class={[
                        "px-3 py-1.5 text-xs font-medium rounded-lg border cursor-pointer",
                        if(@following?,
                          do: "red-btn-primary",
                          else: "red-btn-secondary"
                        )
                      ]}
                    >
                      {if @following?, do: "Following", else: "Follow"} ({@follower_count})
                    </button>

                    <button
                      type="button"
                      id="bookmark-project-btn"
                      phx-click="toggle_bookmark"
                      class="red-btn-secondary px-3 py-1.5 text-xs font-medium cursor-pointer"
                    >
                      {if @bookmarked?, do: "Bookmarked", else: "Bookmark"}
                    </button>

                    <%= if can_edit_project?(@project, @current_user.id) do %>
                      <.link
                        navigate={~p"/projects/#{@project.id}/edit"}
                        class="red-btn-secondary px-3 py-1.5 text-xs font-medium"
                      >
                        Edit
                      </.link>
                    <% end %>
                  </div>
                </div>

                <div class="flex flex-wrap gap-3 text-xs text-[var(--color-text-muted)] pt-2 border-t border-[var(--color-border)]">
                  <span>
                    Category: <strong class="text-[var(--color-text)]">{@project.category}</strong>
                  </span>
                  <span>
                    License: <strong class="text-[var(--color-text)]">{@project.license}</strong>
                  </span>
                  <%= if @project.repo_url do %>
                    <a
                      href={@project.repo_url}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="text-[var(--color-primary)] hover:underline"
                    >
                      Repository
                    </a>
                  <% end %>
                  <%= if @project.demo_url do %>
                    <a
                      href={@project.demo_url}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="text-[var(--color-primary)] hover:underline"
                    >
                      Live Demo
                    </a>
                  <% end %>
                  <%= if @project.docs_url do %>
                    <a
                      href={@project.docs_url}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="text-[var(--color-primary)] hover:underline"
                    >
                      Docs
                    </a>
                  <% end %>
                </div>
              </section>

              <nav class="flex flex-wrap gap-2 border-b border-[var(--color-border)] pb-3">
                <%= for {key, label} <- [
                      {"overview", "Overview & Commits"},
                      {"tasks", "Milestones & Tasks (#{length(@tasks)})"},
                      {"team", "Contributors (#{max(length(@members), 1)})"},
                      {"activity", "Activity & Threads"}
                    ] do %>
                  <button
                    type="button"
                    id={"project-tab-#{key}"}
                    phx-click="switch_tab"
                    phx-value-tab={key}
                    class={[
                      "px-3.5 py-1.5 rounded-lg text-xs font-semibold cursor-pointer transition-colors",
                      if(@active_tab == key,
                        do: "bg-[var(--color-primary)] text-white",
                        else:
                          "bg-[var(--color-surface)] border border-[var(--color-border)] text-[var(--color-text-muted)]"
                      )
                    ]}
                  >
                    {label}
                  </button>
                <% end %>
              </nav>

              <%= cond do %>
                <% @active_tab == "overview" -> %>
                  <div class="grid grid-cols-1 lg:grid-cols-3 gap-6">
                    <div class="lg:col-span-2 space-y-5">
                      <section class="red-surface rounded-xl p-5 space-y-4">
                        <h2 class="text-sm font-semibold">Project Announcements</h2>
                        <%= if can_edit_content?(@project, @current_user.id) do %>
                          <.form
                            for={@announcement_form}
                            id="project-announcement-form"
                            phx-submit="create_announcement"
                            class="space-y-3 bg-[var(--color-surface-alt)] p-3 rounded-lg border border-[var(--color-border)]"
                          >
                            <.input
                              field={@announcement_form[:title]}
                              type="text"
                              placeholder="Release note or milestone update..."
                            />
                            <.input
                              field={@announcement_form[:body]}
                              type="textarea"
                              placeholder="Share details with contributors and followers..."
                            />
                            <div class="flex justify-end">
                              <button
                                type="submit"
                                class="red-btn-primary px-3.5 py-1.5 text-xs cursor-pointer"
                              >
                                Publish Announcement
                              </button>
                            </div>
                          </.form>
                        <% end %>

                        <%= if @announcements == [] do %>
                          <p class="text-xs text-[var(--color-text-subtle)]">
                            No announcements posted yet.
                          </p>
                        <% else %>
                          <div class="space-y-3">
                            <%= for ann <- @announcements do %>
                              <article class="border border-[var(--color-border)] rounded-lg p-3.5 space-y-1">
                                <div class="flex items-center justify-between gap-2">
                                  <h3 class="text-sm font-semibold">{ann.title}</h3>
                                  <span class="text-[11px] text-[var(--color-text-subtle)]">
                                    @{ann.author.username} · {Calendar.strftime(
                                      ann.inserted_at,
                                      "%b %d, %Y"
                                    )}
                                  </span>
                                </div>
                                <p class="text-xs text-[var(--color-text-muted)] whitespace-pre-wrap">
                                  {ann.body}
                                </p>
                              </article>
                            <% end %>
                          </div>
                        <% end %>
                      </section>

                      <section class="red-surface rounded-xl p-5 space-y-3">
                        <div class="flex items-center justify-between gap-2">
                          <h2 class="text-sm font-semibold">Repository Activity (GitHub)</h2>
                          <%= if @project.repo_url do %>
                            <button
                              type="button"
                              id="load-commits-btn"
                              phx-click="load_commits"
                              class="red-btn-secondary px-3 py-1 text-xs cursor-pointer"
                            >
                              Fetch Recent Commits
                            </button>
                          <% end %>
                        </div>

                        <%= cond do %>
                          <% is_nil(@project.repo_url) or @project.repo_url == "" -> %>
                            <p class="text-xs text-[var(--color-text-subtle)]">
                              No GitHub repository URL linked yet.
                            </p>
                          <% @commits_state == :idle -> %>
                            <p class="text-xs text-[var(--color-text-muted)]">
                              Repository: <span class="font-mono">{@project.repo_url}</span>. Click
                              "Fetch Recent Commits" to query GitHub live.
                            </p>
                          <% match?({:error, _}, @commits_state) -> %>
                            <p class="text-xs text-[var(--color-warning)]">
                              Could not load live commits from GitHub right now (rate limit, private repo, or offline).
                            </p>
                          <% @commits == [] -> %>
                            <p class="text-xs text-[var(--color-text-subtle)]">
                              No public commits returned.
                            </p>
                          <% true -> %>
                            <ul class="space-y-2">
                              <%= for c <- @commits do %>
                                <li class="border border-[var(--color-border)] rounded-lg p-2.5 flex items-start justify-between gap-3 text-xs">
                                  <div class="min-w-0">
                                    <p class="font-medium truncate">{c.message}</p>
                                    <p class="text-[var(--color-text-subtle)]">{c.author}</p>
                                  </div>
                                  <a
                                    href={c.url}
                                    target="_blank"
                                    rel="noopener noreferrer"
                                    class="font-mono text-[var(--color-primary)] shrink-0"
                                  >
                                    {commit_short_sha(c.sha)}
                                  </a>
                                </li>
                              <% end %>
                            </ul>
                        <% end %>
                      </section>
                    </div>

                    <aside class="space-y-4">
                      <section class="red-surface rounded-xl p-5 space-y-3">
                        <h3 class="text-sm font-semibold">Stack & Open Roles</h3>
                        <div>
                          <span class="text-xs font-medium text-[var(--color-text-subtle)] block mb-1.5">
                            Technologies
                          </span>
                          <div class="flex flex-wrap gap-1.5">
                            <%= if (@project.tech_stack || []) == [] do %>
                              <span class="text-xs text-[var(--color-text-subtle)]">
                                None specified
                              </span>
                            <% else %>
                              <%= for tech <- @project.tech_stack do %>
                                <DesignSystem.pill_badge>{tech}</DesignSystem.pill_badge>
                              <% end %>
                            <% end %>
                          </div>
                        </div>

                        <div>
                          <span class="text-xs font-medium text-[var(--color-text-subtle)] block mb-1.5">
                            Skills Needed
                          </span>
                          <div class="flex flex-wrap gap-1.5">
                            <%= if (@project.required_skills || []) == [] do %>
                              <span class="text-xs text-[var(--color-text-subtle)]">
                                General contributors
                              </span>
                            <% else %>
                              <%= for skill <- @project.required_skills do %>
                                <DesignSystem.pill_badge tone="primary">
                                  {skill}
                                </DesignSystem.pill_badge>
                              <% end %>
                            <% end %>
                          </div>
                        </div>
                      </section>
                    </aside>
                  </div>
                <% @active_tab == "tasks" -> %>
                  <div class="grid grid-cols-1 lg:grid-cols-2 gap-6">
                    <section class="red-surface rounded-xl p-5 space-y-4">
                      <h2 class="text-sm font-semibold">Milestones</h2>
                      <%= if can_edit_content?(@project, @current_user.id) do %>
                        <.form
                          for={@milestone_form}
                          id="project-milestone-form"
                          phx-submit="create_milestone"
                          class="space-y-2.5 bg-[var(--color-surface-alt)] p-3 rounded-lg border border-[var(--color-border)]"
                        >
                          <.input
                            field={@milestone_form[:title]}
                            type="text"
                            placeholder="v0.2 Beta Release"
                          />
                          <.input
                            field={@milestone_form[:description]}
                            type="text"
                            placeholder="Goal & scope"
                          />
                          <.input field={@milestone_form[:due_date]} type="date" label="Due date" />
                          <button
                            type="submit"
                            class="red-btn-primary px-3 py-1.5 text-xs cursor-pointer"
                          >
                            Add Milestone
                          </button>
                        </.form>
                      <% end %>

                      <%= if @milestones == [] do %>
                        <p class="text-xs text-[var(--color-text-subtle)]">
                          No milestones defined yet.
                        </p>
                      <% else %>
                        <div class="space-y-2.5">
                          <%= for m <- @milestones do %>
                            <div class="border border-[var(--color-border)] rounded-lg p-3 space-y-2">
                              <div class="flex items-center justify-between gap-2">
                                <span class="text-sm font-semibold">{m.title}</span>
                                <DesignSystem.pill_badge>{m.status}</DesignSystem.pill_badge>
                              </div>
                              <%= if m.description do %>
                                <p class="text-xs text-[var(--color-text-muted)]">{m.description}</p>
                              <% end %>
                              <%= if can_edit_content?(@project, @current_user.id) do %>
                                <div class="flex gap-1.5">
                                  <%= for st <- ~w(open in_progress completed) do %>
                                    <button
                                      type="button"
                                      phx-click="update_milestone_status"
                                      phx-value-id={m.id}
                                      phx-value-status={st}
                                      class="text-[11px] px-2 py-0.5 rounded border border-[var(--color-border)] hover:bg-[var(--color-surface-alt)] cursor-pointer"
                                    >
                                      {st}
                                    </button>
                                  <% end %>
                                </div>
                              <% end %>
                            </div>
                          <% end %>
                        </div>
                      <% end %>
                    </section>

                    <section class="red-surface rounded-xl p-5 space-y-4">
                      <h2 class="text-sm font-semibold">Tasks</h2>
                      <%= if can_edit_content?(@project, @current_user.id) do %>
                        <.form
                          for={@task_form}
                          id="project-task-form"
                          phx-submit="create_task"
                          class="space-y-2.5 bg-[var(--color-surface-alt)] p-3 rounded-lg border border-[var(--color-border)]"
                        >
                          <.input field={@task_form[:title]} type="text" placeholder="Task title..." />
                          <.input
                            field={@task_form[:priority]}
                            type="select"
                            label="Priority"
                            options={~w(low normal high urgent)}
                          />
                          <%= if @milestones != [] do %>
                            <.input
                              field={@task_form[:milestone_id]}
                              type="select"
                              label="Milestone"
                              options={[
                                {"No milestone", ""} | Enum.map(@milestones, &{&1.title, &1.id})
                              ]}
                            />
                          <% end %>
                          <button
                            type="submit"
                            class="red-btn-primary px-3 py-1.5 text-xs cursor-pointer"
                          >
                            Add Task
                          </button>
                        </.form>
                      <% end %>

                      <%= if @tasks == [] do %>
                        <p class="text-xs text-[var(--color-text-subtle)]">No tasks added yet.</p>
                      <% else %>
                        <div class="space-y-2.5">
                          <%= for t <- @tasks do %>
                            <div class="border border-[var(--color-border)] rounded-lg p-3 space-y-2">
                              <div class="flex items-center justify-between gap-2">
                                <span class="text-sm font-medium">{t.title}</span>
                                <div class="flex gap-1.5">
                                  <DesignSystem.pill_badge tone="accent">
                                    {t.priority}
                                  </DesignSystem.pill_badge>
                                  <DesignSystem.pill_badge tone="primary">
                                    {t.status}
                                  </DesignSystem.pill_badge>
                                </div>
                              </div>
                              <%= if can_edit_content?(@project, @current_user.id) do %>
                                <div class="flex flex-wrap gap-1.5">
                                  <%= for st <- ~w(todo in_progress review done) do %>
                                    <button
                                      type="button"
                                      phx-click="update_task_status"
                                      phx-value-id={t.id}
                                      phx-value-status={st}
                                      class="text-[11px] px-2 py-0.5 rounded border border-[var(--color-border)] hover:bg-[var(--color-surface-alt)] cursor-pointer"
                                    >
                                      {st}
                                    </button>
                                  <% end %>
                                </div>
                              <% end %>
                            </div>
                          <% end %>
                        </div>
                      <% end %>
                    </section>
                  </div>
                <% @active_tab == "team" -> %>
                  <div class="grid grid-cols-1 lg:grid-cols-2 gap-6">
                    <section class="red-surface rounded-xl p-5 space-y-4">
                      <h2 class="text-sm font-semibold">Team & Contributors</h2>
                      <div class="space-y-2">
                        <%= for m <- @members do %>
                          <div class="flex items-center justify-between border border-[var(--color-border)] rounded-lg px-3 py-2 text-xs">
                            <div>
                              <span class="font-semibold">
                                {m.user.display_name || m.user.username}
                              </span>
                              <span class="text-[var(--color-text-subtle)] ml-1">
                                @{m.user.username}
                              </span>
                            </div>
                            <DesignSystem.pill_badge tone="primary">{m.role}</DesignSystem.pill_badge>
                          </div>
                        <% end %>
                      </div>

                      <%= if can_edit_project?(@project, @current_user.id) do %>
                        <.form
                          for={@invite_form}
                          id="project-invite-form"
                          phx-submit="invite_contributor"
                          class="space-y-2.5 bg-[var(--color-surface-alt)] p-3 rounded-lg border border-[var(--color-border)]"
                        >
                          <h3 class="text-xs font-semibold">Invite Contributor</h3>
                          <.input
                            field={@invite_form[:username]}
                            type="text"
                            placeholder="Developer username (e.g. alice_dev)"
                          />
                          <.input
                            field={@invite_form[:role]}
                            type="select"
                            label="Role"
                            options={~w(viewer editor admin)}
                          />
                          <button
                            type="submit"
                            class="red-btn-primary px-3.5 py-1.5 text-xs cursor-pointer"
                          >
                            Send Invitation
                          </button>
                        </.form>
                        <%= if Enum.any?(@invitations, &(&1.status == "pending")) do %>
                          <div
                            id="pending-invitations-list"
                            class="space-y-1.5 pt-2 border-t border-[var(--color-border)]"
                          >
                            <h4 class="text-xs font-semibold text-[var(--color-text-muted)]">
                              Pending invitations
                            </h4>
                            <%= for inv <- Enum.filter(@invitations, &(&1.status == "pending")) do %>
                              <div class="text-xs flex justify-between text-[var(--color-text-muted)]">
                                <span>Contributor invited: @{inv.invitee.username}</span>
                                <span>{inv.role}</span>
                              </div>
                            <% end %>
                          </div>
                        <% end %>
                      <% end %>
                    </section>

                    <section class="red-surface rounded-xl p-5 space-y-4">
                      <h2 class="text-sm font-semibold">Collaboration Applications</h2>

                      <%= if is_nil(@user_role) and @project.looking_for_developers do %>
                        <.form
                          for={@collab_form}
                          id="collaboration-request-form"
                          phx-submit="request_collaboration"
                          class="space-y-2.5 bg-[var(--color-surface-alt)] p-3 rounded-lg border border-[var(--color-border)]"
                        >
                          <h3 class="text-xs font-semibold">Apply to Collaborate</h3>
                          <.input
                            field={@collab_form[:requested_role]}
                            type="select"
                            label="Role"
                            options={~w(contributor maintainer viewer)}
                          />
                          <.input
                            field={@collab_form[:message]}
                            type="textarea"
                            placeholder="Describe your relevant experience and how you can help..."
                          />
                          <button
                            type="submit"
                            class="red-btn-primary px-3.5 py-1.5 text-xs cursor-pointer"
                          >
                            Request to Collaborate
                          </button>
                        </.form>
                      <% end %>

                      <%= if can_edit_project?(@project, @current_user.id) do %>
                        <%= if @collaboration_requests == [] do %>
                          <p class="text-xs text-[var(--color-text-subtle)]">
                            No collaboration requests yet.
                          </p>
                        <% else %>
                          <div class="space-y-2.5">
                            <%= for req <- @collaboration_requests do %>
                              <div class="border border-[var(--color-border)] rounded-lg p-3 space-y-2 text-xs">
                                <div class="flex items-center justify-between gap-2">
                                  <span class="font-semibold">
                                    @{req.applicant.username} ({req.requested_role})
                                  </span>
                                  <DesignSystem.pill_badge>{req.status}</DesignSystem.pill_badge>
                                </div>
                                <%= if req.message do %>
                                  <p class="text-[var(--color-text-muted)]">{req.message}</p>
                                <% end %>
                                <%= if req.status == "pending" do %>
                                  <div class="flex gap-2">
                                    <button
                                      type="button"
                                      phx-click="review_request"
                                      phx-value-id={req.id}
                                      phx-value-decision="approved"
                                      class="red-btn-primary px-2.5 py-1 text-xs cursor-pointer"
                                    >
                                      Approve
                                    </button>
                                    <button
                                      type="button"
                                      phx-click="review_request"
                                      phx-value-id={req.id}
                                      phx-value-decision="rejected"
                                      class="red-btn-secondary px-2.5 py-1 text-xs cursor-pointer"
                                    >
                                      Reject
                                    </button>
                                  </div>
                                <% end %>
                              </div>
                            <% end %>
                          </div>
                        <% end %>
                      <% end %>
                    </section>
                  </div>
                <% @active_tab == "activity" -> %>
                  <div class="grid grid-cols-1 lg:grid-cols-2 gap-6">
                    <section class="red-surface rounded-xl p-5 space-y-3">
                      <h2 class="text-sm font-semibold">Activity Timeline</h2>
                      <%= if @activities == [] do %>
                        <p class="text-xs text-[var(--color-text-subtle)]">
                          No recorded activity yet.
                        </p>
                      <% else %>
                        <ul class="space-y-2.5">
                          <%= for act <- @activities do %>
                            <li class="border-l-2 border-[var(--color-primary)] pl-3 text-xs">
                              <span class="font-semibold">@{act.user.username}</span>
                              <span class="text-[var(--color-text-muted)] ml-1">
                                {String.replace(act.action_type, "_", " ")}
                              </span>
                              <span class="block text-[11px] text-[var(--color-text-subtle)]">
                                {Calendar.strftime(act.inserted_at, "%b %d, %H:%M")} UTC
                              </span>
                            </li>
                          <% end %>
                        </ul>
                      <% end %>
                    </section>

                    <section class="red-surface rounded-xl p-5 space-y-3">
                      <div class="flex items-center justify-between">
                        <h2 class="text-sm font-semibold">Project Discussions</h2>
                        <.link
                          navigate={~p"/threads/new?project_id=#{@project.id}"}
                          class="red-btn-secondary px-3 py-1 text-xs"
                        >
                          New Discussion
                        </.link>
                      </div>
                      <%= if @project_threads == [] do %>
                        <p class="text-xs text-[var(--color-text-subtle)]">
                          No linked discussions yet.
                        </p>
                      <% else %>
                        <div class="space-y-2">
                          <%= for th <- @project_threads do %>
                            <.link
                              navigate={~p"/threads/#{th.id}"}
                              class="block border border-[var(--color-border)] rounded-lg p-3 hover:border-[var(--color-primary)] transition-colors"
                            >
                              <p class="text-sm font-medium">{th.title}</p>
                              <span class="text-[11px] text-[var(--color-text-subtle)]">
                                {th.type} · {th.category}
                              </span>
                            </.link>
                          <% end %>
                        </div>
                      <% end %>
                    </section>
                  </div>
              <% end %>
            </div>
          </div>
        <% end %>
      <% else %>
        <div class="p-6 border-b border-[var(--color-border)] flex flex-wrap items-center justify-between gap-4 shrink-0 bg-[var(--color-surface)]">
          <div>
            <h2 class="text-2xl font-bold tracking-tight flex items-center gap-2.5">
              <.icon name="hero-folder-open" class="w-6 h-6 text-[var(--color-primary)]" />
              Project Workspaces
            </h2>
            <p class="text-[var(--color-text-muted)] text-sm mt-1">
              Discover open-source repositories, manage milestones, and recruit engineering collaborators.
            </p>
          </div>
          <.link
            navigate={~p"/projects/new"}
            class="red-btn-primary px-4 py-2 text-sm inline-flex items-center gap-2"
          >
            <.icon name="hero-plus-circle" class="w-4 h-4" /> Create Project
          </.link>
        </div>

        <form
          id="project-filters-form"
          phx-change="filter_projects"
          phx-submit="filter_projects"
          class="px-6 py-3 bg-[var(--color-surface-alt)] border-b border-[var(--color-border)] flex flex-wrap items-center gap-2.5"
        >
          <input
            type="search"
            name="filters[search]"
            value={@filters["search"]}
            placeholder="Search projects, languages, categories..."
            class="red-input text-xs py-1.5 px-3 w-52 sm:w-64"
          />
          <select name="filters[status]" class="red-input text-xs py-1.5 px-2.5">
            <option value="all" selected={@filters["status"] == "all"}>All statuses</option>
            <%= for st <- Project.statuses() do %>
              <option value={st} selected={@filters["status"] == st}>{st}</option>
            <% end %>
          </select>
          <select name="filters[category]" class="red-input text-xs py-1.5 px-2.5">
            <option value="all" selected={@filters["category"] == "all"}>All categories</option>
            <%= for cat <- ~w(software devtools ai web3 library mobile design) do %>
              <option value={cat} selected={@filters["category"] == cat}>{cat}</option>
            <% end %>
          </select>
          <select name="filters[primary_language]" class="red-input text-xs py-1.5 px-2.5">
            <option value="all" selected={@filters["primary_language"] == "all"}>
              All languages
            </option>
            <%= for lang <- ~w(Elixir TypeScript Rust Python Go Solidity) do %>
              <option value={lang} selected={@filters["primary_language"] == lang}>{lang}</option>
            <% end %>
          </select>
          <input
            type="text"
            name="filters[tech]"
            value={@filters["tech"]}
            placeholder="Tech (e.g. LiveView)"
            class="red-input text-xs py-1.5 px-2.5 w-36"
          />
          <label class="inline-flex items-center gap-1.5 text-xs text-[var(--color-text-muted)] cursor-pointer">
            <input type="hidden" name="filters[open_only]" value="false" />
            <input
              type="checkbox"
              name="filters[open_only]"
              value="true"
              checked={@filters["open_only"] == "true"}
            />
            <span>Open to collaborators</span>
          </label>
          <button
            type="button"
            phx-click="clear_filters"
            class="text-xs text-[var(--color-primary)] hover:underline cursor-pointer ml-auto"
          >
            Reset filters
          </button>
        </form>

        <div class="flex-1 overflow-y-auto p-6">
          <div class="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-5 max-w-7xl mx-auto">
            <%= for project <- @projects do %>
              <div
                id={"projects-#{project.id}"}
                class="red-surface rounded-2xl p-5 flex flex-col justify-between gap-4 hover:border-[var(--color-primary)] transition-colors"
              >
                <div class="space-y-3">
                  <div class="flex items-start justify-between gap-2">
                    <div class="flex items-center gap-2 flex-wrap">
                      <DesignSystem.pill_badge tone="primary">
                        {project.status}
                      </DesignSystem.pill_badge>
                      <%= if project.primary_language do %>
                        <DesignSystem.pill_badge tone="accent">
                          {project.primary_language}
                        </DesignSystem.pill_badge>
                      <% end %>
                    </div>

                    <%= if can_edit_project?(project, @current_user.id) do %>
                      <div class="flex items-center gap-1 text-xs">
                        <.link
                          navigate={~p"/projects/#{project.id}/edit"}
                          class="px-2 py-1 rounded hover:bg-[var(--color-surface-alt)] text-[var(--color-text-muted)] hover:text-[var(--color-primary)]"
                          title="Edit"
                        >
                          Edit
                        </.link>
                        <%= if project.owner_id == @current_user.id do %>
                          <button
                            phx-click="delete"
                            phx-value-id={project.id}
                            data-confirm="Are you sure you want to delete this project?"
                            class="px-2 py-1 rounded hover:bg-[var(--color-surface-alt)] text-[var(--color-text-muted)] hover:text-[var(--color-danger)] cursor-pointer"
                            title="Delete"
                          >
                            Delete
                          </button>
                        <% end %>
                      </div>
                    <% end %>
                  </div>

                  <.link
                    navigate={~p"/projects/#{project.id}"}
                    class="text-lg font-bold hover:text-[var(--color-primary)] transition-colors block"
                  >
                    {project.name}
                  </.link>

                  <p class="text-sm text-[var(--color-text-muted)] line-clamp-3 leading-relaxed">
                    {project.description}
                  </p>

                  <div class="flex flex-wrap gap-1.5">
                    <%= if project.looking_for_developers do %>
                      <DesignSystem.pill_badge tone="success">Recruiting</DesignSystem.pill_badge>
                    <% end %>
                    <%= for tech <- Enum.take(project.tech_stack || [], 3) do %>
                      <DesignSystem.pill_badge>{tech}</DesignSystem.pill_badge>
                    <% end %>
                  </div>
                </div>

                <div class="flex items-center justify-between pt-3 border-t border-[var(--color-border)] text-xs">
                  <span class="text-[var(--color-text-subtle)]">
                    {max(length(project.members || []), 1)} contributors
                  </span>
                  <.link
                    navigate={~p"/projects/#{project.id}"}
                    class="font-semibold text-[var(--color-primary)] inline-flex items-center gap-1 hover:underline"
                  >
                    View Project <.icon name="hero-arrow-right" class="w-3.5 h-3.5" />
                  </.link>
                </div>
              </div>
            <% end %>
          </div>

          <%= if Enum.empty?(@projects) do %>
            <div class="max-w-lg mx-auto py-16">
              <DesignSystem.empty_state
                icon="hero-folder-open"
                title="No Projects Match"
                description="Create a project to organize repositories, milestones, tasks, and collaborators."
              />
            </div>
          <% end %>
        </div>
      <% end %>

      <%= if @show_modal do %>
        <div class="fixed inset-0 bg-black/60 z-50 flex items-center justify-center p-4 overflow-y-auto">
          <div class="red-surface rounded-2xl max-w-2xl w-full p-6 shadow-2xl relative my-8">
            <.link
              navigate={~p"/projects"}
              class="absolute top-4 right-4 text-[var(--color-text-subtle)] hover:text-[var(--color-text)]"
            >
              <.icon name="hero-x-mark" class="w-5 h-5" />
            </.link>

            <h3 class="text-xl font-bold mb-4">{@page_title}</h3>

            <.form for={@form} id="project-form" phx-change="validate" phx-submit="save">
              <div class="flex flex-col gap-3">
                <.input field={@form[:name]} type="text" label="Name" />
                <.input field={@form[:description]} type="textarea" label="Description" />

                <div class="grid grid-cols-1 sm:grid-cols-3 gap-3">
                  <.input
                    field={@form[:status]}
                    type="select"
                    label="Status"
                    options={Project.statuses()}
                  />
                  <.input
                    field={@form[:visibility]}
                    type="select"
                    label="Visibility"
                    options={Project.visibilities()}
                  />
                  <.input field={@form[:category]} type="text" label="Category" />
                </div>

                <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  <.input field={@form[:primary_language]} type="text" label="Primary Language" />
                  <.input field={@form[:license]} type="text" label="License" />
                </div>

                <.input
                  field={@form[:tech_stack]}
                  type="text"
                  label="Tech Stack (comma separated)"
                  value={csv_value(@form[:tech_stack].value)}
                />

                <div class="grid grid-cols-1 sm:grid-cols-3 gap-3">
                  <.input field={@form[:repo_url]} type="text" label="Repository URL" />
                  <.input field={@form[:demo_url]} type="text" label="Demo URL" />
                  <.input field={@form[:docs_url]} type="text" label="Docs URL" />
                </div>

                <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  <.input
                    field={@form[:required_skills]}
                    type="text"
                    label="Skills Needed (comma separated)"
                    value={csv_value(@form[:required_skills].value)}
                  />
                  <.input
                    field={@form[:open_roles]}
                    type="text"
                    label="Open Roles (comma separated)"
                    value={csv_value(@form[:open_roles].value)}
                  />
                </div>

                <div class="flex flex-wrap gap-6 pt-1">
                  <.input
                    field={@form[:looking_for_developers]}
                    type="checkbox"
                    label="Looking for collaborators"
                  />
                  <.input field={@form[:is_open_source]} type="checkbox" label="Open source" />
                </div>

                <div class="flex justify-end gap-2 mt-4">
                  <.link navigate={~p"/projects"} class="red-btn-secondary px-4 py-2 text-sm">
                    Cancel
                  </.link>
                  <button
                    type="submit"
                    class="red-btn-primary px-5 py-2 text-sm cursor-pointer"
                    phx-disable-with="Saving..."
                  >
                    Save
                  </button>
                </div>
              </div>
            </.form>
          </div>
        </div>
      <% end %>
    </div>
    """
  end
end
