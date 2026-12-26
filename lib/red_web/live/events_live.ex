defmodule RedWeb.EventsLive do
  @moduledoc """
  Community Events, Hackathons, Workshops, Project Launches, and Calendar Exports.
  """
  use RedWeb, :live_view

  alias Red.Events
  alias Red.Events.Hackathon
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user
    filters = %{"event_type" => "all", "search" => "", "upcoming_only" => "false"}
    events = load_events(filters)

    {:ok,
     socket
     |> assign(:page_title, "Events")
     |> assign(:filters, filters)
     |> assign(:events, events)
     |> assign(:registered_ids, registered_ids(events, user.id))
     |> assign(:show_form, false)
     |> assign(:form, to_form(Events.change_hackathon(%Hackathon{})))}
  end

  defp load_events(filters) do
    Events.list_events_filtered(
      event_type: filters["event_type"],
      search: filters["search"],
      upcoming_only: filters["upcoming_only"] == "true"
    )
  end

  defp registered_ids(events, user_id) do
    events
    |> Enum.filter(&Events.registered?(&1.id, user_id))
    |> MapSet.new(& &1.id)
  end

  @impl true
  def handle_event("toggle_form", _params, socket) do
    {:noreply, assign(socket, :show_form, !socket.assigns.show_form)}
  end

  def handle_event("filter_events", %{"filters" => filter_params}, socket) do
    merged = Map.merge(socket.assigns.filters, filter_params)
    events = load_events(merged)

    {:noreply,
     socket
     |> assign(:filters, merged)
     |> assign(:events, events)
     |> assign(:registered_ids, registered_ids(events, socket.assigns.current_user.id))}
  end

  def handle_event("select_event_type", %{"type" => t}, socket) do
    merged = Map.put(socket.assigns.filters, "event_type", t)
    events = load_events(merged)

    {:noreply,
     socket
     |> assign(:filters, merged)
     |> assign(:events, events)
     |> assign(:registered_ids, registered_ids(events, socket.assigns.current_user.id))}
  end

  def handle_event("create_event", %{"hackathon" => params}, socket) do
    user = socket.assigns.current_user
    params = Map.put(params, "organizer_id", user.id)

    case Events.create_hackathon(params) do
      {:ok, _event} ->
        events = load_events(socket.assigns.filters)

        {:noreply,
         socket
         |> assign(:events, events)
         |> assign(:registered_ids, registered_ids(events, user.id))
         |> assign(:show_form, false)
         |> assign(:form, to_form(Events.change_hackathon(%Hackathon{})))
         |> put_flash(:info, "Event created.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  def handle_event("register", %{"id" => event_id}, socket) do
    user = socket.assigns.current_user

    case Events.register_for_event(event_id, user.id) do
      {:ok, _reg} ->
        {:noreply,
         socket
         |> assign(:registered_ids, MapSet.put(socket.assigns.registered_ids, event_id))
         |> put_flash(:info, "Registered for event.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :info, "You are already registered.")}
    end
  end

  def handle_event("unregister", %{"id" => event_id}, socket) do
    user = socket.assigns.current_user

    case Events.unregister_from_event(event_id, user.id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:registered_ids, MapSet.delete(socket.assigns.registered_ids, event_id))
         |> put_flash(:info, "Registration cancelled.")}

      {:error, _} ->
        {:noreply, socket}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="flex min-h-screen bg-[var(--color-bg)]">
        <RedWeb.Sidebar.render current_user={@current_user} active_tab={:events} />

        <div class="flex-1 max-w-5xl mx-auto px-4 sm:px-6 py-6 pb-24 lg:pb-10 space-y-6">
          <header class="flex flex-wrap items-center justify-between gap-3">
            <div>
              <h1 class="text-2xl font-bold tracking-tight">Events</h1>
              <p class="text-sm text-[var(--color-text-muted)]">
                Hackathons, engineering workshops, community meetups, and project launches.
              </p>
            </div>
            <button
              type="button"
              phx-click="toggle_form"
              class="red-btn-primary px-4 py-2 text-sm cursor-pointer"
            >
              New event
            </button>
          </header>

          <div class="flex flex-wrap items-center gap-2">
            <%= for {key, label} <- [
                  {"all", "All"},
                  {"hackathon", "Hackathons"},
                  {"workshop", "Workshops"},
                  {"community", "Community"},
                  {"launch", "Launches"}
                ] do %>
              <button
                type="button"
                phx-click="select_event_type"
                phx-value-type={key}
                class={[
                  "px-3 py-1.5 rounded-lg text-xs font-medium cursor-pointer transition-colors",
                  if(@filters["event_type"] == key,
                    do: "bg-[var(--color-primary)] text-white",
                    else:
                      "bg-[var(--color-surface)] border border-[var(--color-border)] text-[var(--color-text-muted)]"
                  )
                ]}
              >
                {label}
              </button>
            <% end %>
          </div>

          <form
            id="event-filters-form"
            phx-change="filter_events"
            phx-submit="filter_events"
            class="flex flex-wrap items-center gap-3"
          >
            <input
              type="search"
              name="filters[search]"
              value={@filters["search"]}
              placeholder="Search events or locations..."
              class="red-input text-xs py-1.5 px-3 w-56 sm:w-64"
            />
            <label class="inline-flex items-center gap-1.5 text-xs text-[var(--color-text-muted)] cursor-pointer">
              <input type="hidden" name="filters[upcoming_only]" value="false" />
              <input
                type="checkbox"
                name="filters[upcoming_only]"
                value="true"
                checked={@filters["upcoming_only"] == "true"}
              />
              <span>Upcoming only</span>
            </label>
          </form>

          <%= if @show_form do %>
            <.form
              for={@form}
              id="event-form"
              phx-submit="create_event"
              class="red-surface rounded-xl p-5 space-y-3"
            >
              <.input field={@form[:title]} type="text" label="Event title" />
              <.input
                field={@form[:event_type]}
                type="select"
                label="Type"
                options={["hackathon", "workshop", "community", "launch"]}
              />
              <.input field={@form[:description]} type="textarea" label="Description" />
              <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <.input field={@form[:start_date]} type="datetime-local" label="Starts" />
                <.input field={@form[:end_date]} type="datetime-local" label="Ends" />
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
                <article id={"event-#{event.id}"} class="red-surface rounded-xl p-5 space-y-3">
                  <div class="flex items-start justify-between gap-2">
                    <h2 class="text-base font-semibold">{event.title}</h2>
                    <div class="flex items-center gap-1.5">
                      <%= if MapSet.member?(@registered_ids, event.id) do %>
                        <DesignSystem.pill_badge tone="success">Registered</DesignSystem.pill_badge>
                      <% end %>
                      <DesignSystem.pill_badge tone="accent">
                        {event.event_type || "hackathon"}
                      </DesignSystem.pill_badge>
                    </div>
                  </div>
                  <%= if event.description do %>
                    <p class="text-sm text-[var(--color-text-muted)]">{event.description}</p>
                  <% end %>
                  <div class="text-xs text-[var(--color-text-subtle)] space-y-0.5">
                    <p>{Calendar.strftime(event.start_date, "%b %d, %Y %H:%M")} UTC</p>
                    <%= if event.location do %>
                      <p>Location: {event.location}</p>
                    <% end %>
                  </div>
                  <div class="flex flex-wrap items-center gap-2 pt-1">
                    <button
                      type="button"
                      phx-click="register"
                      phx-value-id={event.id}
                      class="red-btn-secondary px-3.5 py-1.5 text-xs cursor-pointer"
                    >
                      Register
                    </button>
                    <%= if MapSet.member?(@registered_ids, event.id) do %>
                      <button
                        type="button"
                        phx-click="unregister"
                        phx-value-id={event.id}
                        class="text-xs text-[var(--color-text-subtle)] hover:text-[var(--color-danger)] cursor-pointer px-2"
                      >
                        Cancel RSVP
                      </button>
                    <% end %>
                    <a
                      href={"data:text/calendar;charset=utf-8," <> URI.encode(Events.to_ics(event))}
                      download={"red-event-#{event.id}.ics"}
                      class="text-xs font-medium text-[var(--color-primary)] hover:underline ml-auto"
                    >
                      Download .ics
                    </a>
                  </div>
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
