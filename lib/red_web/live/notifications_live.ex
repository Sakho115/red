defmodule RedWeb.NotificationsLive do
  @moduledoc """
  Real-time notification center for Project Red.
  """
  use RedWeb, :live_view

  alias Red.Notifications
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    if connected?(socket) do
      Notifications.subscribe(user.id)
    end

    notifications = Notifications.list_notifications(user.id)

    {:ok,
     socket
     |> assign(:page_title, "Notifications")
     |> assign(:notifications, notifications)
     |> assign(:unread_count, Notifications.get_unread_count(user.id))}
  end

  @impl true
  def handle_event("mark_read", %{"id" => id}, socket) do
    _ = Notifications.mark_as_read(id)
    user_id = socket.assigns.current_user.id

    {:noreply,
     socket
     |> assign(:notifications, Notifications.list_notifications(user_id))
     |> assign(:unread_count, Notifications.get_unread_count(user_id))}
  end

  def handle_event("mark_all_read", _params, socket) do
    user_id = socket.assigns.current_user.id
    _ = Notifications.mark_all_as_read(user_id)

    {:noreply,
     socket
     |> assign(:notifications, Notifications.list_notifications(user_id))
     |> assign(:unread_count, 0)
     |> put_flash(:info, "All notifications marked as read.")}
  end

  @impl true
  def handle_info(_msg, socket) do
    user_id = socket.assigns.current_user.id

    {:noreply,
     socket
     |> assign(:notifications, Notifications.list_notifications(user_id))
     |> assign(:unread_count, Notifications.get_unread_count(user_id))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render
          current_user={@current_user}
          active_tab={:notifications}
          unread_count={@unread_count}
        />

        <div class="flex-1 min-w-0 max-w-3xl mx-auto px-4 sm:px-6 py-6 space-y-6">
          <DesignSystem.page_header title="Notifications" subtitle={"#{@unread_count} unread"}>
            <:actions>
              <%= if @unread_count > 0 do %>
                <button
                  type="button"
                  phx-click="mark_all_read"
                  class="red-btn-secondary px-3.5 py-2 text-xs cursor-pointer"
                >
                  Mark all read
                </button>
              <% end %>
            </:actions>
          </DesignSystem.page_header>

          <%= if @notifications == [] do %>
            <DesignSystem.empty_state
              icon="hero-bell"
              title="You're all caught up"
              description="Followers, mentions, replies, invitations, and security alerts will appear here."
            />
          <% else %>
            <div class="space-y-2">
              <%= for item <- @notifications do %>
                <div class={[
                  "red-surface rounded-xl p-4 flex items-start justify-between gap-4",
                  is_nil(item.read_at) && "border-l-4 border-l-[var(--color-primary)]"
                ]}>
                  <div class="min-w-0">
                    <p class="text-sm font-semibold text-[var(--color-text)]">{item.title}</p>
                    <p class="text-xs text-[var(--color-text-muted)] mt-0.5">{item.body}</p>
                  </div>
                  <%= if is_nil(item.read_at) do %>
                    <button
                      type="button"
                      phx-click="mark_read"
                      phx-value-id={item.id}
                      class="red-btn-secondary px-2.5 py-1 text-xs shrink-0 cursor-pointer"
                    >
                      Mark read
                    </button>
                  <% end %>
                </div>
              <% end %>
            </div>
          <% end %>
        </div>

        <DesignSystem.mobile_bottom_nav active_tab={:notifications} />
      </div>
    </Layouts.app>
    """
  end
end
