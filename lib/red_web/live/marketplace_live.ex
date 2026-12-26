defmodule RedWeb.MarketplaceLive do
  @moduledoc """
  Developer Resources, Collaboration Opportunities, Hackathons, Internships & Templates.
  Payments, escrow, and token transfers remain intentionally disabled unless
  legal/provider controls are configured, and community-submitted opportunities carry an
  explicit non-verification notice.
  """
  use RedWeb, :live_view

  alias Red.Marketplace
  alias Red.Marketplace.Listing
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    filters = %{
      "category" => "all",
      "search" => "",
      "tag" => "",
      "saved_only" => "false"
    }

    {:ok,
     socket
     |> assign(:page_title, "Developer Resources & Opportunities")
     |> assign(:show_form, false)
     |> assign(:filters, filters)
     |> assign(:form, to_form(Marketplace.change_listing(%Listing{})))
     |> assign(:active_apply_id, nil)
     |> assign(:apply_form, to_form(%{"message" => "", "portfolio_url" => ""}, as: :application))
     |> assign(:active_report_id, nil)
     |> assign(:report_form, to_form(%{"reason" => ""}, as: :report))
     |> reload_listings(user.id, filters)}
  end

  defp reload_listings(socket, user_id, filters) do
    saved_only? = filters["saved_only"] == "true"

    listings =
      Marketplace.list_listings_filtered(
        category: filters["category"],
        search: filters["search"],
        tag: filters["tag"],
        saved_by: if(saved_only?, do: user_id, else: nil)
      )

    socket
    |> assign(:listings, listings)
    |> assign(:saved_ids, Marketplace.saved_opportunity_ids(user_id))
    |> assign(:applied_ids, Marketplace.applied_listing_ids(user_id))
    |> assign(:incoming_applications, Marketplace.list_applications_for_seller(user_id))
  end

  @impl true
  def handle_event("toggle_form", _params, socket) do
    {:noreply, assign(socket, :show_form, !socket.assigns.show_form)}
  end

  def handle_event("filter_listings", %{"filters" => filter_params}, socket) do
    merged = Map.merge(socket.assigns.filters, filter_params)

    {:noreply,
     socket |> assign(:filters, merged) |> reload_listings(socket.assigns.current_user.id, merged)}
  end

  def handle_event("select_category", %{"category" => cat}, socket) do
    merged = Map.put(socket.assigns.filters, "category", cat)

    {:noreply,
     socket |> assign(:filters, merged) |> reload_listings(socket.assigns.current_user.id, merged)}
  end

  def handle_event("create_listing", %{"listing" => params}, socket) do
    user = socket.assigns.current_user

    attrs =
      params
      |> Map.put("seller_id", user.id)
      |> Map.put_new("status", "open")
      |> maybe_parse_expires_at()

    case Marketplace.create_listing(attrs) do
      {:ok, _listing} ->
        {:noreply,
         socket
         |> assign(:show_form, false)
         |> assign(:form, to_form(Marketplace.change_listing(%Listing{})))
         |> reload_listings(user.id, socket.assigns.filters)
         |> put_flash(:info, "Resource listing published.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  def handle_event("delete_listing", %{"id" => id}, socket) do
    user = socket.assigns.current_user
    listing = Marketplace.get_listing!(id)

    case Marketplace.delete_listing_authorized(listing, user.id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> reload_listings(user.id, socket.assigns.filters)
         |> put_flash(:info, "Listing deleted.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Only the listing owner can delete this.")}
    end
  end

  def handle_event("toggle_save", %{"id" => id}, socket) do
    user = socket.assigns.current_user
    {:ok, _} = Marketplace.toggle_save_opportunity(id, user.id)
    {:noreply, reload_listings(socket, user.id, socket.assigns.filters)}
  end

  def handle_event("open_apply", %{"id" => id}, socket) do
    new_id = if socket.assigns.active_apply_id == id, do: nil, else: id
    {:noreply, assign(socket, :active_apply_id, new_id)}
  end

  def handle_event("submit_application", %{"_id" => id, "application" => attrs}, socket) do
    user = socket.assigns.current_user

    case Marketplace.apply_to_opportunity(id, user.id, attrs) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:active_apply_id, nil)
         |> assign(
           :apply_form,
           to_form(%{"message" => "", "portfolio_url" => ""}, as: :application)
         )
         |> reload_listings(user.id, socket.assigns.filters)
         |> put_flash(:info, "Application / interest submitted.")}

      {:error, :cannot_apply_own_listing} ->
        {:noreply, put_flash(socket, :error, "You cannot apply to your own listing.")}

      {:error, :expired} ->
        {:noreply, put_flash(socket, :error, "This opportunity has expired.")}

      {:error, _} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "Please write an introduction message (already applied or invalid)."
         )}
    end
  end

  def handle_event("review_application", %{"id" => app_id, "status" => status}, socket) do
    user = socket.assigns.current_user

    case Marketplace.review_application(app_id, user.id, status) do
      {:ok, _} ->
        {:noreply,
         socket
         |> reload_listings(user.id, socket.assigns.filters)
         |> put_flash(:info, "Application marked #{status}.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Unable to update application.")}
    end
  end

  def handle_event("open_report", %{"id" => id}, socket) do
    new_id = if socket.assigns.active_report_id == id, do: nil, else: id
    {:noreply, assign(socket, :active_report_id, new_id)}
  end

  def handle_event("report_listing", %{"_id" => id, "report" => %{"reason" => reason}}, socket) do
    user = socket.assigns.current_user

    case Marketplace.report_listing(id, user.id, reason) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:active_report_id, nil)
         |> assign(:report_form, to_form(%{"reason" => ""}, as: :report))
         |> put_flash(:info, "Listing reported for moderator review.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Please enter a clear reason.")}
    end
  end

  defp maybe_parse_expires_at(%{"expires_at" => val} = params)
       when is_binary(val) and val != "" do
    case Date.from_iso8601(val) do
      {:ok, d} ->
        Map.put(params, "expires_at", DateTime.new!(d, ~T[23:59:59], "Etc/UTC"))

      _ ->
        params
    end
  end

  defp maybe_parse_expires_at(params), do: Map.delete(params, "expires_at")

  defp csv_value(list) when is_list(list), do: Enum.join(list, ", ")
  defp csv_value(str) when is_binary(str), do: str
  defp csv_value(_), do: ""

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="flex min-h-screen bg-[var(--color-bg)]">
        <RedWeb.Sidebar.render current_user={@current_user} active_tab={:marketplace} />

        <div class="flex-1 max-w-5xl mx-auto px-4 sm:px-6 py-6 pb-24 lg:pb-10 space-y-6">
          <header class="flex flex-wrap items-center justify-between gap-3">
            <div>
              <h1 class="text-2xl font-bold tracking-tight">Developer Resources</h1>
              <p class="text-sm text-[var(--color-text-muted)]">
                Open-source tools, templates, internships, hackathons, and engineering collaborations.
              </p>
            </div>
            <button
              type="button"
              phx-click="toggle_form"
              class="red-btn-primary px-4 py-2 text-sm cursor-pointer"
            >
              Share resource
            </button>
          </header>

          <div class="red-surface rounded-xl p-4 border-[var(--color-border-strong)] text-xs text-[var(--color-text-muted)] space-y-1">
            <p>
              <strong>Payments, escrow, and token transfers are intentionally disabled</strong> in
              Project Red until verified custody and compliance integrations are explicitly
              configured.
            </p>
            <p>
              Listings are community-submitted. Project Red does not independently verify employers,
              compensation, or placements.
            </p>
          </div>

          <div class="flex flex-wrap gap-1.5">
            <%= for {key, label} <- [
                  {"all", "All"},
                  {"open_source", "Open Source"},
                  {"collaboration", "Collaborations"},
                  {"hackathon", "Hackathons"},
                  {"internship", "Internships"},
                  {"recruitment", "Recruitment"},
                  {"tool", "Tools"},
                  {"template", "Templates"}
                ] do %>
              <button
                type="button"
                phx-click="select_category"
                phx-value-category={key}
                class={[
                  "px-3 py-1.5 rounded-lg text-xs font-medium cursor-pointer transition-colors",
                  if(@filters["category"] == key,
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
            id="listing-search-form"
            phx-change="filter_listings"
            phx-submit="filter_listings"
            class="flex flex-wrap items-center gap-2.5"
          >
            <input
              type="search"
              name="filters[search]"
              value={@filters["search"]}
              placeholder="Search opportunities or tools..."
              class="red-input text-xs py-1.5 px-3 w-56 sm:w-72"
            />
            <input
              type="text"
              name="filters[tag]"
              value={@filters["tag"]}
              placeholder="Tag"
              class="red-input text-xs py-1.5 px-2.5 w-32"
            />
            <label class="inline-flex items-center gap-1.5 text-xs text-[var(--color-text-muted)] cursor-pointer">
              <input type="hidden" name="filters[saved_only]" value="false" />
              <input
                type="checkbox"
                name="filters[saved_only]"
                value="true"
                checked={@filters["saved_only"] == "true"}
              />
              <span>Saved only</span>
            </label>
          </form>

          <%= if @show_form do %>
            <.form
              for={@form}
              id="listing-form"
              phx-submit="create_listing"
              class="red-surface rounded-xl p-5 space-y-3"
            >
              <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <.input field={@form[:title]} type="text" label="Title" />
                <.input
                  field={@form[:category]}
                  type="select"
                  label="Category"
                  options={Listing.categories()}
                />
              </div>
              <.input field={@form[:description]} type="textarea" label="Description" />
              <div class="grid grid-cols-1 sm:grid-cols-3 gap-3">
                <.input
                  field={@form[:price_or_exchange]}
                  type="text"
                  label="Terms / Exchange / Compensation"
                />
                <.input field={@form[:location]} type="text" label="Location / Remote" />
                <.input field={@form[:expires_at]} type="date" label="Deadline / Expires" />
              </div>
              <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <.input field={@form[:external_url]} type="text" label="External URL (optional)" />
                <.input
                  field={@form[:tags]}
                  type="text"
                  label="Tags (comma separated)"
                  value={csv_value(@form[:tags].value)}
                />
              </div>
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
                <article
                  id={"listing-#{listing.id}"}
                  class="red-surface rounded-xl p-5 space-y-3 flex flex-col justify-between"
                >
                  <div class="space-y-2.5">
                    <div class="flex items-start justify-between gap-2">
                      <div>
                        <div class="flex flex-wrap gap-1.5 mb-1">
                          <DesignSystem.pill_badge tone="primary">
                            {listing.category}
                          </DesignSystem.pill_badge>
                          <DesignSystem.pill_badge>{listing.status}</DesignSystem.pill_badge>
                        </div>
                        <h2 class="text-base font-semibold">{listing.title}</h2>
                      </div>

                      <button
                        type="button"
                        id={"save-listing-#{listing.id}"}
                        phx-click="toggle_save"
                        phx-value-id={listing.id}
                        class="text-xs text-[var(--color-primary)] hover:underline cursor-pointer shrink-0"
                      >
                        {if MapSet.member?(@saved_ids, listing.id), do: "Saved", else: "Save"}
                      </button>
                    </div>

                    <p class="text-sm text-[var(--color-text-muted)]">{listing.description}</p>

                    <div class="flex flex-wrap items-center gap-2 text-xs">
                      <span class="font-medium text-[var(--color-accent)]">
                        {listing.price_or_exchange}
                      </span>
                      <%= if listing.location do %>
                        <span class="text-[var(--color-text-subtle)]">· {listing.location}</span>
                      <% end %>
                      <%= if listing.expires_at do %>
                        <span class="text-[var(--color-text-subtle)]">
                          · Ends {Calendar.strftime(listing.expires_at, "%b %d, %Y")}
                        </span>
                      <% end %>
                    </div>

                    <%= if (listing.tags || []) != [] do %>
                      <div class="flex flex-wrap gap-1">
                        <%= for tag <- listing.tags do %>
                          <DesignSystem.pill_badge>#{tag}</DesignSystem.pill_badge>
                        <% end %>
                      </div>
                    <% end %>
                  </div>

                  <div class="pt-3 border-t border-[var(--color-border)] space-y-2">
                    <div class="flex flex-wrap items-center justify-between gap-2 text-xs">
                      <div class="flex flex-wrap items-center gap-2">
                        <%= if listing.seller_id != @current_user.id do %>
                          <button
                            type="button"
                            id={"apply-listing-#{listing.id}"}
                            phx-click="open_apply"
                            phx-value-id={listing.id}
                            class="red-btn-primary px-3 py-1 text-xs cursor-pointer"
                          >
                            {if MapSet.member?(@applied_ids, listing.id),
                              do: "Applied",
                              else: "Express Interest"}
                          </button>
                        <% end %>
                        <%= if listing.external_url do %>
                          <a
                            href={listing.external_url}
                            target="_blank"
                            rel="noopener noreferrer"
                            class="text-[var(--color-primary)] hover:underline"
                          >
                            Details
                          </a>
                        <% end %>
                      </div>

                      <div class="flex items-center gap-2">
                        <%= if listing.seller_id == @current_user.id do %>
                          <button
                            type="button"
                            phx-click="delete_listing"
                            phx-value-id={listing.id}
                            class="text-[var(--color-danger)] hover:underline cursor-pointer"
                          >
                            Delete
                          </button>
                        <% end %>
                        <button
                          type="button"
                          phx-click="open_report"
                          phx-value-id={listing.id}
                          class="text-[var(--color-text-subtle)] hover:text-[var(--color-danger)] cursor-pointer"
                        >
                          Report
                        </button>
                      </div>
                    </div>

                    <%= if @active_apply_id == listing.id do %>
                      <.form
                        for={@apply_form}
                        id={"apply-form-#{listing.id}"}
                        phx-submit="submit_application"
                        class="space-y-2 bg-[var(--color-surface-alt)] p-3 rounded-lg border border-[var(--color-border)]"
                      >
                        <input type="hidden" name="_id" value={listing.id} />
                        <textarea
                          name="application[message]"
                          placeholder="Why are you interested / relevant links..."
                          class="red-input text-xs py-1.5 px-2.5 w-full"
                        ></textarea>
                        <input
                          type="text"
                          name="application[portfolio_url]"
                          placeholder="Portfolio or GitHub URL (optional)"
                          class="red-input text-xs py-1.5 px-2.5 w-full"
                        />
                        <button type="submit" class="red-btn-primary px-3 py-1 text-xs cursor-pointer">
                          Submit Interest
                        </button>
                      </.form>
                    <% end %>

                    <%= if @active_report_id == listing.id do %>
                      <.form
                        for={@report_form}
                        id={"report-listing-form-#{listing.id}"}
                        phx-submit="report_listing"
                        class="flex gap-2 bg-[var(--color-surface-alt)] p-2.5 rounded-lg border border-[var(--color-border)]"
                      >
                        <input type="hidden" name="_id" value={listing.id} />
                        <input
                          type="text"
                          name="report[reason]"
                          placeholder="Describe scam/spam concern..."
                          class="red-input text-xs py-1 px-2.5 flex-1"
                        />
                        <button
                          type="submit"
                          class="red-btn-primary px-2.5 py-1 text-xs cursor-pointer"
                        >
                          Send
                        </button>
                      </.form>
                    <% end %>
                  </div>
                </article>
              <% end %>
            </div>
          <% end %>

          <%= if @incoming_applications != [] do %>
            <section class="red-surface rounded-xl p-5 space-y-3">
              <h2 class="text-sm font-semibold">Incoming Interest & Applications</h2>
              <div class="space-y-2.5">
                <%= for app <- @incoming_applications do %>
                  <div class="border border-[var(--color-border)] rounded-lg p-3 flex flex-wrap items-center justify-between gap-3 text-xs">
                    <div>
                      <p class="font-semibold">
                        @{app.applicant.username} applied to {app.listing.title}
                      </p>
                      <p class="text-[var(--color-text-muted)] mt-0.5">{app.message}</p>
                    </div>
                    <div class="flex items-center gap-2">
                      <DesignSystem.pill_badge>{app.status}</DesignSystem.pill_badge>
                      <%= if app.status == "pending" do %>
                        <button
                          type="button"
                          phx-click="review_application"
                          phx-value-id={app.id}
                          phx-value-status="accepted"
                          class="red-btn-primary px-2.5 py-1 text-xs cursor-pointer"
                        >
                          Accept
                        </button>
                        <button
                          type="button"
                          phx-click="review_application"
                          phx-value-id={app.id}
                          phx-value-status="declined"
                          class="red-btn-secondary px-2.5 py-1 text-xs cursor-pointer"
                        >
                          Decline
                        </button>
                      <% end %>
                    </div>
                  </div>
                <% end %>
              </div>
            </section>
          <% end %>
        </div>

        <DesignSystem.mobile_bottom_nav active_tab={:explore} />
      </div>
    </Layouts.app>
    """
  end
end
