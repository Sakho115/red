defmodule RedWeb.AdminLive do
  @moduledoc """
  Protected Zade Administration & Engine Control Center.
  Access requires `current_user.role == "admin"` (enforced by `:ensure_admin`).
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Communities
  alias Red.Moderation
  alias Red.Projects
  alias Red.Social.Timeline
  alias Red.Zade
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Admin · Zade Control Plane")
     |> assign(:user_query, "")
     |> assign(
       :announcement_form,
       to_form(%{"title" => "", "body" => "", "severity" => "info"}, as: :announcement)
     )
     |> load_admin_state()}
  end

  @impl true
  def handle_event("set_defcon", %{"level" => level_str}, socket) do
    case Integer.parse(level_str) do
      {level, ""} when level in 1..5 ->
        Zade.trigger_defcon(level)

        {:noreply,
         socket |> load_admin_state() |> put_flash(:info, "DEFCON updated to #{level}.")}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("heal_engines", _params, socket) do
    Zade.heal()
    {:noreply, socket |> load_admin_state() |> put_flash(:info, "Engine health scan triggered.")}
  end

  def handle_event("toggle_policy", %{"key" => "ghost_writes"}, socket) do
    next = if Zade.get_policy(:ghost_writes) == :enabled, do: :disabled, else: :enabled
    Zade.push_policy(:ghost_writes, next, socket.assigns.current_user.username)
    {:noreply, socket |> load_admin_state() |> put_flash(:info, "ghost_writes set to #{next}.")}
  end

  def handle_event("toggle_policy", %{"key" => "registration_open"}, socket) do
    next = !Zade.get_policy(:registration_open)
    Zade.push_policy(:registration_open, next, socket.assigns.current_user.username)

    {:noreply,
     socket |> load_admin_state() |> put_flash(:info, "registration_open set to #{next}.")}
  end

  def handle_event("search_users", %{"q" => q}, socket) do
    {:noreply,
     socket
     |> assign(:user_query, q)
     |> assign(:managed_users, Accounts.search_users_for_admin(q, 25))}
  end

  def handle_event("set_user_role", %{"id" => id, "role" => role}, socket) do
    if id == socket.assigns.current_user.id and role != "admin" do
      {:noreply, put_flash(socket, :error, "You cannot remove your own administrator role.")}
    else
      case Moderation.update_user_role_authorized(socket.assigns.current_user, id, role) do
        {:ok, _} ->
          {:noreply, socket |> load_admin_state() |> put_flash(:info, "User role updated.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Could not update user role.")}
      end
    end
  end

  def handle_event("toggle_suspend", %{"id" => id, "suspend" => suspend_str}, socket) do
    suspend? = suspend_str == "true"

    with {:ok, target} <- Accounts.get(id),
         true <- target.id != socket.assigns.current_user.id,
         {:ok, _} <-
           Accounts.set_user_suspension(
             target,
             suspend?,
             if(suspend?, do: "Suspended by administrator", else: nil)
           ) do
      notice = if suspend?, do: "Account suspended.", else: "Account reinstated."
      {:noreply, socket |> load_admin_state() |> put_flash(:info, notice)}
    else
      _ ->
        {:noreply, put_flash(socket, :error, "Unable to change suspension status.")}
    end
  end

  def handle_event("resolve_report", %{"id" => id, "status" => "remove_content"}, socket) do
    case Moderation.remove_reported_content_authorized(socket.assigns.current_user, id) do
      {:ok, _} ->
        {:noreply,
         socket |> load_admin_state() |> put_flash(:info, "Content removed and report resolved.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Failed to remove content.")}
    end
  end

  def handle_event("resolve_report", %{"id" => id, "status" => status}, socket)
      when status in ["resolved", "dismissed"] do
    case Timeline.resolve_report(id, socket.assigns.current_user.id, status) do
      {:ok, _} ->
        {:noreply, socket |> load_admin_state() |> put_flash(:info, "Report marked #{status}.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not update report status.")}
    end
  end

  def handle_event("review_appeal", %{"id" => id, "status" => status}, socket)
      when status in ["approved", "declined"] do
    case Moderation.review_appeal_authorized(socket.assigns.current_user, id, status) do
      {:ok, _} ->
        {:noreply, socket |> load_admin_state() |> put_flash(:info, "Appeal #{status}.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not review appeal.")}
    end
  end

  def handle_event("publish_announcement", %{"announcement" => attrs}, socket) do
    case Moderation.create_announcement_authorized(socket.assigns.current_user, attrs) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(
           :announcement_form,
           to_form(%{"title" => "", "body" => "", "severity" => "info"}, as: :announcement)
         )
         |> load_admin_state()
         |> put_flash(:info, "System announcement published.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Title and body are required.")}
    end
  end

  def handle_event("deactivate_announcement", %{"id" => id}, socket) do
    _ = Moderation.deactivate_announcement_authorized(socket.assigns.current_user, id)
    {:noreply, socket |> load_admin_state() |> put_flash(:info, "Announcement deactivated.")}
  end

  defp load_admin_state(socket) do
    q = Map.get(socket.assigns, :user_query, "")

    socket
    |> assign(:stats, %{
      users: Accounts.count_users(),
      posts: Timeline.count_posts(),
      projects: Projects.count_projects(),
      communities: Communities.count_servers()
    })
    |> assign(:system_status, Zade.system_status())
    |> assign(:policies, Zade.policies())
    |> assign(:audit_entries, Zade.recent_audit(15))
    |> assign(:reports, Timeline.list_reports("open"))
    |> assign(:appeals, Moderation.list_appeals("open"))
    |> assign(:announcements, Moderation.list_all_announcements(10))
    |> assign(:managed_users, Accounts.search_users_for_admin(q, 25))
    |> assign(:oban, Moderation.oban_status())
    |> assign(:ipfs_status, Red.Ghost.ipfs_status())
    |> assign(:ai_status, Red.Oracle.ai_provider_status())
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render current_user={@current_user} active_tab={:admin} />

        <div class="flex-1 min-w-0 max-w-6xl mx-auto px-4 sm:px-6 py-6 space-y-6">
          <DesignSystem.page_header
            title="Zade Control Plane"
            subtitle="Platform stats, user moderation, engine telemetry, system announcements, Oban queues, and audit log."
          >
            <:actions>
              <button
                type="button"
                phx-click="heal_engines"
                class="red-btn-secondary px-3.5 py-2 text-xs cursor-pointer"
              >
                Run health scan
              </button>
            </:actions>
          </DesignSystem.page_header>

          <div class="grid grid-cols-2 lg:grid-cols-4 gap-4">
            <DesignSystem.stat_card label="Users" value={@stats.users} icon="hero-users" />
            <DesignSystem.stat_card
              label="Published Posts"
              value={@stats.posts}
              icon="hero-newspaper"
            />
            <DesignSystem.stat_card label="Projects" value={@stats.projects} icon="hero-folder" />
            <DesignSystem.stat_card
              label="Communities"
              value={@stats.communities}
              icon="hero-user-group"
            />
          </div>

          <div class="grid grid-cols-1 lg:grid-cols-2 gap-6">
            <section class="red-surface rounded-xl p-5 space-y-4">
              <div class="flex items-center justify-between">
                <h2 class="text-sm font-semibold">DEFCON Status</h2>
                <DesignSystem.pill_badge tone={
                  if(@system_status.defcon_level <= 2, do: "danger", else: "success")
                }>
                  Level {@system_status.defcon_level} · {@system_status.defcon_status}
                </DesignSystem.pill_badge>
              </div>
              <div class="flex flex-wrap gap-2">
                <%= for level <- [5, 4, 3, 2, 1] do %>
                  <button
                    type="button"
                    phx-click="set_defcon"
                    phx-value-level={level}
                    class={[
                      "px-3 py-1.5 rounded-lg text-xs font-medium border cursor-pointer",
                      if(@system_status.defcon_level == level,
                        do: "bg-[var(--color-primary)] text-white border-[var(--color-primary)]",
                        else: "red-btn-secondary"
                      )
                    ]}
                  >
                    DEFCON {level}
                  </button>
                <% end %>
              </div>
              <div class="pt-3 border-t border-[var(--color-border)] space-y-2 text-xs">
                <div class="flex items-center justify-between">
                  <span>Ghost writes</span>
                  <button
                    type="button"
                    phx-click="toggle_policy"
                    phx-value-key="ghost_writes"
                    class="red-btn-secondary px-2.5 py-1 cursor-pointer"
                  >
                    {@policies.ghost_writes}
                  </button>
                </div>
                <div class="flex items-center justify-between">
                  <span>Open registrations</span>
                  <button
                    type="button"
                    phx-click="toggle_policy"
                    phx-value-key="registration_open"
                    class="red-btn-secondary px-2.5 py-1 cursor-pointer"
                  >
                    {to_string(@policies.registration_open)}
                  </button>
                </div>
                <div class="flex items-center justify-between">
                  <span>IPFS provider</span>
                  <span>
                    {if(@ipfs_status.configured?,
                      do: Atom.to_string(@ipfs_status.provider),
                      else: "unconfigured"
                    )}
                  </span>
                </div>
                <div class="flex items-center justify-between">
                  <span>Oracle AI moderation</span>
                  <span>
                    {if(@ai_status.configured?, do: @ai_status.provider, else: "rule-based only")}
                  </span>
                </div>
              </div>
            </section>

            <section class="red-surface rounded-xl p-5 space-y-3">
              <h2 class="text-sm font-semibold">Engine Fleet Telemetry</h2>
              <ul class="divide-y divide-[var(--color-border)] text-sm">
                <%= for {engine, metrics} <- @system_status.engines do %>
                  <li class="py-2 flex items-center justify-between">
                    <span class="capitalize font-medium">{engine}</span>
                    <DesignSystem.pill_badge tone={
                      if(metrics.status == :online, do: "success", else: "neutral")
                    }>
                      {metrics.status}
                    </DesignSystem.pill_badge>
                  </li>
                <% end %>
              </ul>
            </section>
          </div>

          <section class="red-surface rounded-xl p-5 space-y-4">
            <h2 class="text-sm font-semibold">System Announcements</h2>
            <.form
              for={@announcement_form}
              id="admin-announcement-form"
              phx-submit="publish_announcement"
              class="grid grid-cols-1 sm:grid-cols-4 gap-2.5"
            >
              <input
                type="text"
                name="announcement[title]"
                placeholder="Announcement title"
                class="red-input text-xs py-1.5 px-2.5"
              />
              <input
                type="text"
                name="announcement[body]"
                placeholder="Message shown to signed-in users"
                class="red-input text-xs py-1.5 px-2.5 sm:col-span-2"
              />
              <div class="flex gap-2">
                <select name="announcement[severity]" class="red-input text-xs py-1.5 px-2">
                  <option value="info">info</option>
                  <option value="warning">warning</option>
                  <option value="critical">critical</option>
                </select>
                <button
                  type="submit"
                  class="red-btn-primary px-3 py-1.5 text-xs cursor-pointer shrink-0"
                >
                  Publish
                </button>
              </div>
            </.form>

            <%= if @announcements != [] do %>
              <div class="divide-y divide-[var(--color-border)] text-xs">
                <%= for ann <- @announcements do %>
                  <div class="py-2 flex items-center justify-between gap-2">
                    <div>
                      <strong>{ann.title}</strong>
                      ({ann.severity}) —
                      <span class="text-[var(--color-text-muted)]">{ann.body}</span>
                    </div>
                    <%= if ann.is_active do %>
                      <button
                        type="button"
                        phx-click="deactivate_announcement"
                        phx-value-id={ann.id}
                        class="red-btn-secondary px-2 py-0.5 cursor-pointer"
                      >
                        Deactivate
                      </button>
                    <% else %>
                      <span class="text-[var(--color-text-subtle)]">Inactive</span>
                    <% end %>
                  </div>
                <% end %>
              </div>
            <% end %>
          </section>

          <section class="red-surface rounded-xl p-5 space-y-4">
            <div class="flex flex-wrap items-center justify-between gap-3">
              <h2 class="text-sm font-semibold">User Management</h2>
              <form id="admin-user-search-form" phx-change="search_users" phx-submit="search_users">
                <input
                  type="search"
                  name="q"
                  value={@user_query}
                  placeholder="Search username or email..."
                  class="red-input text-xs py-1.5 px-3 w-56"
                />
              </form>
            </div>
            <div class="divide-y divide-[var(--color-border)] text-xs">
              <%= for u <- @managed_users do %>
                <div
                  id={"admin-user-#{u.id}"}
                  class="py-2.5 flex flex-wrap items-center justify-between gap-2"
                >
                  <div>
                    <span class="font-semibold">@{u.username}</span>
                    <span class="text-[var(--color-text-subtle)] ml-1">({u.email})</span>
                    <%= if u.suspended_at do %>
                      <DesignSystem.pill_badge tone="danger">Suspended</DesignSystem.pill_badge>
                    <% end %>
                  </div>
                  <div class="flex items-center gap-2">
                    <DesignSystem.pill_badge>{u.role}</DesignSystem.pill_badge>
                    <%= if u.id != @current_user.id do %>
                      <button
                        type="button"
                        phx-click="set_user_role"
                        phx-value-id={u.id}
                        phx-value-role={if(u.role == "moderator", do: "member", else: "moderator")}
                        class="red-btn-secondary px-2 py-1 text-[11px] cursor-pointer"
                      >
                        {if u.role == "moderator", do: "Demote", else: "Make Mod"}
                      </button>
                      <button
                        type="button"
                        phx-click="toggle_suspend"
                        phx-value-id={u.id}
                        phx-value-suspend={to_string(is_nil(u.suspended_at))}
                        class="red-btn-secondary px-2 py-1 text-[11px] text-[var(--color-danger)] cursor-pointer"
                      >
                        {if u.suspended_at, do: "Reinstate", else: "Suspend"}
                      </button>
                    <% end %>
                  </div>
                </div>
              <% end %>
            </div>
          </section>

          <div class="grid grid-cols-1 lg:grid-cols-2 gap-6">
            <section class="red-surface rounded-xl p-5 space-y-3">
              <h2 class="text-sm font-semibold">Open Moderation Reports ({length(@reports)})</h2>
              <%= if @reports == [] do %>
                <p class="text-xs text-[var(--color-text-subtle)]">No open reports in queue.</p>
              <% else %>
                <div class="divide-y divide-[var(--color-border)]">
                  <%= for report <- @reports do %>
                    <div class="py-3 flex flex-wrap items-center justify-between gap-2 text-xs">
                      <div>
                        <p class="font-medium">{report.target_type}: {report.target_id}</p>
                        <p class="text-[var(--color-text-muted)]">{report.reason}</p>
                      </div>
                      <div class="flex flex-wrap gap-1.5">
                        <button
                          type="button"
                          id={"remove-report-content-#{report.id}"}
                          phx-click="resolve_report"
                          phx-value-id={report.id}
                          phx-value-status="remove_content"
                          class="red-btn-primary px-2.5 py-1 text-xs cursor-pointer"
                        >
                          Remove Content
                        </button>
                        <button
                          type="button"
                          phx-click="resolve_report"
                          phx-value-id={report.id}
                          phx-value-status="resolved"
                          class="red-btn-secondary px-2.5 py-1 text-xs cursor-pointer"
                        >
                          Resolve
                        </button>
                        <button
                          type="button"
                          phx-click="resolve_report"
                          phx-value-id={report.id}
                          phx-value-status="dismissed"
                          class="red-btn-secondary px-2.5 py-1 text-xs cursor-pointer"
                        >
                          Dismiss
                        </button>
                      </div>
                    </div>
                  <% end %>
                </div>
              <% end %>
            </section>

            <section class="red-surface rounded-xl p-5 space-y-3">
              <h2 class="text-sm font-semibold">Moderation Appeals ({length(@appeals)})</h2>
              <%= if @appeals == [] do %>
                <p class="text-xs text-[var(--color-text-subtle)]">No open appeals.</p>
              <% else %>
                <div class="divide-y divide-[var(--color-border)] text-xs">
                  <%= for appeal <- @appeals do %>
                    <div class="py-3 flex flex-wrap items-center justify-between gap-2">
                      <div>
                        <p class="font-semibold">@{appeal.user.username}: {appeal.subject}</p>
                        <p class="text-[var(--color-text-muted)]">{appeal.message}</p>
                      </div>
                      <div class="flex gap-1.5">
                        <button
                          type="button"
                          phx-click="review_appeal"
                          phx-value-id={appeal.id}
                          phx-value-status="approved"
                          class="red-btn-primary px-2.5 py-1 cursor-pointer"
                        >
                          Approve
                        </button>
                        <button
                          type="button"
                          phx-click="review_appeal"
                          phx-value-id={appeal.id}
                          phx-value-status="declined"
                          class="red-btn-secondary px-2.5 py-1 cursor-pointer"
                        >
                          Decline
                        </button>
                      </div>
                    </div>
                  <% end %>
                </div>
              <% end %>
            </section>
          </div>

          <section class="red-surface rounded-xl p-5 space-y-3">
            <h2 class="text-sm font-semibold">Oban Background Jobs Monitor</h2>
            <div class="flex flex-wrap gap-2 text-xs">
              <%= for state <- ~w(available executing scheduled retryable completed discarded) do %>
                <DesignSystem.pill_badge>
                  {state}: {Map.get(@oban.counts, state, 0)}
                </DesignSystem.pill_badge>
              <% end %>
            </div>
            <%= if @oban.recent != [] do %>
              <ul class="divide-y divide-[var(--color-border)] text-xs font-mono pt-1">
                <%= for job <- @oban.recent do %>
                  <li class="py-1.5 flex justify-between gap-2">
                    <span>{job.worker} ({job.queue})</span>
                    <span>{job.state}</span>
                  </li>
                <% end %>
              </ul>
            <% end %>
          </section>

          <section class="red-surface rounded-xl p-5 space-y-3">
            <h2 class="text-sm font-semibold">Recent Zade Audit Log</h2>
            <%= if @audit_entries == [] do %>
              <p class="text-xs text-[var(--color-text-subtle)]">No audit events recorded yet.</p>
            <% else %>
              <ul class="divide-y divide-[var(--color-border)] text-xs font-mono">
                <%= for entry <- @audit_entries do %>
                  <li class="py-2 flex flex-wrap items-center justify-between gap-2">
                    <span>{entry.action} · {entry.target} · {entry.actor}</span>
                    <span class="text-[var(--color-text-subtle)]">{entry.outcome}</span>
                  </li>
                <% end %>
              </ul>
            <% end %>
          </section>
        </div>
      </div>
    </Layouts.app>
    """
  end
end
