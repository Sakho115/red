defmodule RedWeb.InviteLive do
  @moduledoc """
  Community invite preview and acceptance page (`/invite/:code`).
  """
  use RedWeb, :live_view

  alias Red.Communities
  alias Red.Notifications
  alias RedWeb.DesignSystem

  @impl true
  def mount(%{"code" => code}, _session, socket) do
    user = socket.assigns.current_user
    invite = Communities.get_invite_by_code(code)

    already_member? =
      not is_nil(invite) and
        not is_nil(Communities.get_server_member(invite.server_id, user.id))

    {:ok,
     socket
     |> assign(:page_title, "Community Invite")
     |> assign(:code, code)
     |> assign(:invite, invite)
     |> assign(:already_member?, already_member?)
     |> assign(:unread_count, Notifications.get_unread_count(user.id))}
  end

  @impl true
  def handle_event("accept_invite", _params, socket) do
    user = socket.assigns.current_user

    case Communities.use_invite(socket.assigns.code, user.id) do
      {:ok, {:ok, server}} ->
        {:noreply,
         socket
         |> put_flash(:info, "Joined #{server.name}.")
         |> push_navigate(to: ~p"/s/#{server.id}")}

      {:error, :expired} ->
        {:noreply, put_flash(socket, :error, "This invite link has expired.")}

      {:error, :full} ->
        {:noreply, put_flash(socket, :error, "This invite link has reached its maximum uses.")}

      _ ->
        {:noreply, put_flash(socket, :error, "This invite link is invalid or expired.")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render
          current_user={@current_user}
          active_tab={:explore}
          unread_count={@unread_count}
        />

        <div class="flex-1 min-w-0 max-w-xl mx-auto px-4 py-16">
          <%= if is_nil(@invite) or is_nil(@invite.server) or @invite.server.deleted_at do %>
            <DesignSystem.empty_state
              icon="hero-link-slash"
              title="Invalid invite"
              description="This community invite link does not exist or has expired."
            >
              <:action>
                <.link navigate={~p"/explore"} class="red-btn-primary px-4 py-2 text-sm">
                  Browse communities
                </.link>
              </:action>
            </DesignSystem.empty_state>
          <% else %>
            <div class="red-surface rounded-2xl p-6 space-y-5 text-center">
              <div class="mx-auto flex justify-center">
                <DesignSystem.avatar name={@invite.server.name} size="lg" />
              </div>
              <div class="space-y-1">
                <p class="text-xs font-medium text-[var(--color-text-subtle)] uppercase tracking-wide">
                  You were invited to join
                </p>
                <h1 class="text-2xl font-bold text-[var(--color-text)]">{@invite.server.name}</h1>
                <p class="text-sm text-[var(--color-text-muted)]">
                  {@invite.server.description || "A developer community on Project Red."}
                </p>
              </div>

              <%= if @invite.server.rules && @invite.server.rules != "" do %>
                <div class="text-left p-3 rounded-xl bg-[var(--color-surface-alt)] border border-[var(--color-border)] text-xs text-[var(--color-text-muted)]">
                  <p class="font-semibold text-[var(--color-text)] mb-1">Community rules</p>
                  <p class="whitespace-pre-wrap">{@invite.server.rules}</p>
                </div>
              <% end %>

              <div class="flex justify-center gap-3 pt-2">
                <%= if @already_member? do %>
                  <.link
                    navigate={~p"/s/#{@invite.server.id}"}
                    class="red-btn-primary px-5 py-2.5 text-sm"
                  >
                    Open community
                  </.link>
                <% else %>
                  <button
                    type="button"
                    id="accept-invite-btn"
                    phx-click="accept_invite"
                    class="red-btn-primary px-5 py-2.5 text-sm cursor-pointer"
                  >
                    Accept invite & join
                  </button>
                <% end %>
                <.link navigate={~p"/explore"} class="red-btn-secondary px-4 py-2.5 text-sm">
                  Cancel
                </.link>
              </div>
            </div>
          <% end %>
        </div>

        <DesignSystem.mobile_bottom_nav active_tab={:explore} />
      </div>
    </Layouts.app>
    """
  end
end
