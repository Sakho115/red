defmodule RedWeb.MarketplaceLive do
  @moduledoc """
  Developer resources & collaboration listings (open-source tools, templates,
  components, services). Financial checkout, escrow, and token transfers remain
  disabled until provider, legal, and security reviews are complete.
  """
  use RedWeb, :live_view

  alias Red.Marketplace
  alias Red.Marketplace.Listing
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Developer Resources")
     |> assign(:listings, Marketplace.list_listings())
     |> assign(:show_form, false)
     |> assign(:form, to_form(Marketplace.change_listing(%Listing{})))}
  end

  @impl true
  def handle_event("toggle_form", _params, socket) do
    {:noreply, assign(socket, :show_form, !socket.assigns.show_form)}
  end

  def handle_event("create_listing", %{"listing" => params}, socket) do
    attrs =
      params
      |> Map.put("seller_id", socket.assigns.current_user.id)
      |> Map.put_new("status", "active")

    case Marketplace.create_listing(attrs) do
      {:ok, _listing} ->
        {:noreply,
         socket
         |> assign(:listings, Marketplace.list_listings())
         |> assign(:show_form, false)
         |> assign(:form, to_form(Marketplace.change_listing(%Listing{})))
         |> put_flash(:info, "Resource listing published.")}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render current_user={@current_user} active_tab={:marketplace} />

        <div class="flex-1 min-w-0 max-w-5xl mx-auto px-4 sm:px-6 py-6 space-y-6">
          <DesignSystem.page_header
            title="Developer Resources"
            subtitle="Open-source tools, templates, UI components, and collaboration offers."
          >
            <:actions>
              <button
                type="button"
                phx-click="toggle_form"
                class="red-btn-primary px-4 py-2 text-sm cursor-pointer"
              >
                Share resource
              </button>
            </:actions>
          </DesignSystem.page_header>

          <div class="rounded-xl p-4 bg-[var(--color-warning-soft)] border border-[var(--color-warning)]/25 text-xs text-[var(--color-warning)]">
            Payments, escrow, and token transfers are intentionally disabled on Project Red until a licensed provider and security audit are configured.
          </div>

          <%= if @show_form do %>
            <.form
              for={@form}
              id="listing-form"
              phx-submit="create_listing"
              class="red-surface rounded-xl p-5 space-y-4"
            >
              <.input field={@form[:title]} type="text" label="Title" required />
              <.input field={@form[:description]} type="textarea" label="Description" required />
              <.input
                field={@form[:price_or_exchange]}
                type="text"
                label="Terms (e.g. Free / MIT, Collaboration, Exchange)"
                required
              />
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  phx-click="toggle_form"
                  class="red-btn-secondary px-4 py-2 text-sm cursor-pointer"
                >
                  Cancel
                </button>
                <button type="submit" class="red-btn-primary px-5 py-2 text-sm cursor-pointer">
                  Publish
                </button>
              </div>
            </.form>
          <% end %>

          <%= if @listings == [] do %>
            <DesignSystem.empty_state
              icon="hero-squares-2x2"
              title="No resources listed yet"
              description="Share open-source starter kits, templates, or collaboration opportunities."
            />
          <% else %>
            <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
              <%= for listing <- @listings do %>
                <article class="red-surface rounded-xl p-5 space-y-2.5">
                  <div class="flex items-start justify-between gap-2">
                    <h2 class="text-base font-semibold">{listing.title}</h2>
                    <DesignSystem.pill_badge>{listing.status}</DesignSystem.pill_badge>
                  </div>
                  <p class="text-sm text-[var(--color-text-muted)]">{listing.description}</p>
                  <p class="text-xs font-medium text-[var(--color-accent)]">
                    {listing.price_or_exchange}
                  </p>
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
