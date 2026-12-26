defmodule RedWeb.Sidebar do
  @moduledoc """
  Global desktop navigation sidebar for Project Red.
  """
  use RedWeb, :html

  alias RedWeb.DesignSystem

  attr :current_user, :map, required: true
  attr :active_tab, :atom, default: :home
  attr :unread_count, :integer, default: 0

  def render(assigns) do
    ~H"""
    <aside
      aria-label="Primary navigation"
      class="hidden md:flex w-60 shrink-0 bg-[var(--color-surface)] border-r border-[var(--color-border)] flex-col h-full overflow-y-auto"
    >
      <div class="px-4 h-14 flex items-center justify-between border-b border-[var(--color-border)]">
        <.link navigate={~p"/"} class="flex items-center gap-2.5">
          <img src={~p"/images/logo.svg"} alt="Project Red" class="w-7 h-7 rounded-lg" />
          <span class="font-bold text-base tracking-tight text-[var(--color-text)]">Project Red</span>
        </.link>
      </div>

      <nav class="flex-1 py-3 flex flex-col gap-0.5 px-2.5">
        <.nav_link href={~p"/"} icon="hero-home" active={@active_tab == :home}>Home Feed</.nav_link>
        <.nav_link href={~p"/explore"} icon="hero-compass" active={@active_tab == :explore}>
          Explore
        </.nav_link>
        <.nav_link href={~p"/search"} icon="hero-magnifying-glass" active={@active_tab == :search}>
          Search
        </.nav_link>
        <.nav_link href={~p"/projects"} icon="hero-folder" active={@active_tab == :projects}>
          Projects
        </.nav_link>
        <.nav_link
          href={~p"/threads"}
          icon="hero-chat-bubble-bottom-center-text"
          active={@active_tab == :threads}
        >
          Discussions
        </.nav_link>
        <.nav_link
          href={~p"/dms"}
          icon="hero-chat-bubble-left-right"
          active={@active_tab == :messages}
        >
          Messages
        </.nav_link>
        <.nav_link href={~p"/events"} icon="hero-calendar-days" active={@active_tab == :events}>
          Events
        </.nav_link>
        <.nav_link
          href={~p"/marketplace"}
          icon="hero-squares-2x2"
          active={@active_tab == :marketplace}
        >
          Resources
        </.nav_link>
        <.nav_link href={~p"/vault"} icon="hero-archive-box" active={@active_tab == :vault}>
          Vault
        </.nav_link>
        <.nav_link href={~p"/governance"} icon="hero-scale" active={@active_tab == :governance}>
          Governance
        </.nav_link>
        <.nav_link href={~p"/notifications"} icon="hero-bell" active={@active_tab == :notifications}>
          <span>Notifications</span>
          <%= if @unread_count > 0 do %>
            <span class="ml-auto px-1.5 py-0.5 text-[10px] font-semibold rounded-full bg-[var(--color-primary)] text-white">
              {@unread_count}
            </span>
          <% end %>
        </.nav_link>

        <div class="my-2 border-t border-[var(--color-border)]"></div>

        <.nav_link href={~p"/settings"} icon="hero-cog-6-tooth" active={@active_tab == :settings}>
          Settings
        </.nav_link>
        <.nav_link href={~p"/wallet"} icon="hero-key" active={@active_tab == :wallet}>
          Identity & Web3
        </.nav_link>

        <%= if Map.get(@current_user, :role) == "admin" do %>
          <.nav_link href={~p"/admin"} icon="hero-shield-check" active={@active_tab == :admin}>
            Admin (Zade)
          </.nav_link>
        <% end %>
      </nav>

      <div class="p-3 border-t border-[var(--color-border)] space-y-3">
        <div class="flex items-center justify-between px-1">
          <span class="text-xs text-[var(--color-text-subtle)]">Theme</span>
          <Layouts.theme_toggle />
        </div>

        <.link
          navigate={~p"/u/#{@current_user.username}"}
          class="flex items-center gap-2.5 p-2 rounded-lg hover:bg-[var(--color-surface-alt)] transition-colors"
        >
          <DesignSystem.avatar
            src={@current_user.avatar_url}
            name={@current_user.display_name || @current_user.username}
            size="sm"
            online={true}
          />
          <div class="flex flex-col min-w-0">
            <span class="text-sm font-medium text-[var(--color-text)] truncate">
              {@current_user.display_name || @current_user.username}
            </span>
            <span class="text-xs text-[var(--color-text-subtle)] truncate">
              @{@current_user.username}
            </span>
          </div>
        </.link>
      </div>
    </aside>
    """
  end

  attr :href, :string, required: true
  attr :icon, :string, required: true
  attr :active, :boolean, default: false
  slot :inner_block, required: true

  defp nav_link(assigns) do
    ~H"""
    <.link
      navigate={@href}
      class={[
        "flex items-center gap-2.5 px-3 py-2 rounded-lg text-sm font-medium transition-colors",
        if(@active,
          do: "bg-[var(--color-primary-soft)] text-[var(--color-primary)]",
          else:
            "text-[var(--color-text-muted)] hover:bg-[var(--color-surface-alt)] hover:text-[var(--color-text)]"
        )
      ]}
    >
      <.icon name={@icon} class="w-4 h-4 shrink-0" />
      {render_slot(@inner_block)}
    </.link>
    """
  end
end
