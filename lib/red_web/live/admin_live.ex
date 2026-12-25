defmodule RedWeb.AdminLive do
  @moduledoc """
  Protected Zade Administration & Engine Control Center.
  Access requires `current_user.role == "admin"` (enforced by `:ensure_admin`).
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Communities
  alias Red.Projects
  alias Red.Social.Timeline
  alias Red.Zade
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    {:ok, load_admin_state(socket) |> assign(:page_title, "Admin · Zade Control Plane")}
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

  def handle_event("resolve_report", %{"id" => id, "status" => status}, socket)
      when status in ["resolved", "dismissed"] do
    _ = Timeline.resolve_report(id, socket.assigns.current_user.id, status)
    {:noreply, socket |> load_admin_state() |> put_flash(:info, "Report marked #{status}.")}
  end

  defp load_admin_state(socket) do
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
            subtitle="Platform stats, engine telemetry, policies, moderation queue, and audit log."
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

          <section class="red-surface rounded-xl p-5 space-y-3">
            <h2 class="text-sm font-semibold">Open Moderation Reports ({length(@reports)})</h2>
            <%= if @reports == [] do %>
              <p class="text-xs text-[var(--color-text-subtle)]">No open reports in queue.</p>
            <% else %>
              <div class="divide-y divide-[var(--color-border)]">
                <%= for report <- @reports do %>
                  <div class="py-3 flex flex-wrap items-center justify-between gap-3 text-sm">
                    <div>
                      <p class="font-medium">{report.target_type}: {report.target_id}</p>
                      <p class="text-xs text-[var(--color-text-muted)]">{report.reason}</p>
                    </div>
                    <div class="flex gap-2">
                      <button
                        type="button"
                        phx-click="resolve_report"
                        phx-value-id={report.id}
                        phx-value-status="resolved"
                        class="red-btn-primary px-3 py-1 text-xs cursor-pointer"
                      >
                        Resolve
                      </button>
                      <button
                        type="button"
                        phx-click="resolve_report"
                        phx-value-id={report.id}
                        phx-value-status="dismissed"
                        class="red-btn-secondary px-3 py-1 text-xs cursor-pointer"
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
