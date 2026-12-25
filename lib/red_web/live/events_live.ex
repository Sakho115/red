defmodule RedWeb.EventsLive do
  @moduledoc """
  Community events, hackathons, workshops, and project launches LiveView.
  """
  use RedWeb, :live_view

  alias Red.Events
  alias Red.Events.Hackathon
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    events = Events.list_hackathons()

    {:ok,
     socket
     |> assign(:page_title, "Events")
     |> assign(:events, events)
     |> assign(:show_form, false)
     |> assign(:form, to_form(Events.change_hackathon(%Hackathon{})))}
  end

  @impl true
  def handle_event("toggle_form", _params, socket) do
    {:noreply, assign(socket, :show_form, !socket.assigns.show_form)}
  end

  def handle_event("create_event", %{"hackathon" => params}, socket) do
    attrs = Map.put(params, "organizer_id", socket.assigns.current_user.id)

    case Events.create_hackathon(attrs) do
      {:ok, _event} ->
        {:noreply,
         socket
         |> assign(:events, Events.list_hackathons())
         |> assign(:show_form, false)
         |> assign(:form, to_form(Events.change_hackathon(%Hackathon{})))
         |> put_flash(:info, "Event created.")}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  def handle_event("register", %{"id" => event_id}, socket) do
    case Events.register_for_event(event_id, socket.assigns.current_user.id) do
      {:ok, _} -> {:noreply, put_flash(socket, :info, "Registered for event.")}
      {:error, _} -> {:noreply, put_flash(socket, :info, "You are already registered.")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render current_user={@current_user} active_tab={:events} />

        <div class="flex-1 min-w-0 max-w-5xl mx-auto px-4 sm:px-6 py-6 space-y-6">
          <DesignSystem.page_header
            title="Events"
            subtitle="Hackathons, workshops, community meetups, and project launches."
          >
            <:actions>
              <button
                type="button"
                phx-click="toggle_form"
                class="red-btn-primary px-4 py-2 text-sm cursor-pointer"
              >
                New event
              </button>
            </:actions>
          </DesignSystem.page_header>

          <%= if @show_form do %>
            <.form
              for={@form}
              id="event-form"
              phx-submit="create_event"
              class="red-surface rounded-xl p-5 space-y-4"
            >
              <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                <.input field={@form[:title]} type="text" label="Event title" required />
                <.input
                  field={@form[:event_type]}
                  type="select"
                  label="Type"
                  options={[
                    {"Hackathon", "hackathon"},
                    {"Workshop", "workshop"},
                    {"Community Event", "community"},
                    {"Project Launch", "launch"}
                  ]}
                />
              </div>
              <.input field={@form[:description]} type="textarea" label="Description" />
              <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                <.input field={@form[:start_date]} type="datetime-local" label="Starts at" required />
                <.input field={@form[:end_date]} type="datetime-local" label="Ends at" required />
              </div>
              <.input field={@form[:location]} type="text" label="Location or meeting link" />
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  phx-click="toggle_form"
                  class="red-btn-secondary px-4 py-2 text-sm cursor-pointer"
                >
                  Cancel
                </button>
                <button type="submit" class="red-btn-primary px-5 py-2 text-sm cursor-pointer">
                  Create
                </button>
              </div>
            </.form>
          <% end %>

          <%= if @events == [] do %>
            <DesignSystem.empty_state
              icon="hero-calendar-days"
              title="No events scheduled"
              description="Host a hackathon, workshop, or launch session for the community."
            />
          <% else %>
            <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
              <%= for event <- @events do %>
                <article class="red-surface rounded-xl p-5 space-y-3">
                  <div class="flex items-start justify-between gap-2">
                    <h2 class="text-base font-semibold">{event.title}</h2>
                    <DesignSystem.pill_badge tone="accent">
                      {event.event_type || "hackathon"}
                    </DesignSystem.pill_badge>
                  </div>
                  <%= if event.description do %>
                    <p class="text-sm text-[var(--color-text-muted)]">{event.description}</p>
                  <% end %>
                  <p class="text-xs text-[var(--color-text-subtle)]">
                    {Calendar.strftime(event.start_date, "%b %d, %Y %H:%M")} UTC
                  </p>
                  <button
                    type="button"
                    phx-click="register"
                    phx-value-id={event.id}
                    class="red-btn-secondary px-3.5 py-1.5 text-xs cursor-pointer"
                  >
                    Register
                  </button>
                </article>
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
