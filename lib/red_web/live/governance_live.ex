defmodule RedWeb.GovernanceLive do
  @moduledoc """
  Transparent Off-Chain Community & Platform Governance LiveView.
  Supports creating proposals, scoping proposals to communities or platform-wide,
  one-vote-per-account PostgreSQL ballots, and live vote tallies.
  """
  use RedWeb, :live_view

  alias Red.Communities
  alias Red.Governance
  alias Red.Governance.Proposal
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    {:ok,
     socket
     |> assign(:page_title, "Community Governance")
     |> assign(:status_filter, "all")
     |> assign(:show_form, false)
     |> assign(:servers, Communities.list_user_servers(user.id))
     |> assign(:proposals, Governance.list_proposals(viewer_id: user.id))
     |> assign(:form, to_form(Proposal.changeset(%Proposal{author_id: user.id}, %{})))}
  end

  @impl true
  def handle_event("toggle_form", _params, socket) do
    {:noreply, assign(socket, :show_form, !socket.assigns.show_form)}
  end

  def handle_event("filter_status", %{"status" => status}, socket) do
    user = socket.assigns.current_user
    proposals = Governance.list_proposals(status: status, viewer_id: user.id)

    {:noreply,
     socket
     |> assign(:status_filter, status)
     |> assign(:proposals, proposals)}
  end

  def handle_event("create_proposal", %{"proposal" => params}, socket) do
    user = socket.assigns.current_user

    case Governance.create_proposal(user, params) do
      {:ok, _proposal} ->
        proposals =
          Governance.list_proposals(status: socket.assigns.status_filter, viewer_id: user.id)

        {:noreply,
         socket
         |> assign(:show_form, false)
         |> assign(:proposals, proposals)
         |> assign(:form, to_form(Proposal.changeset(%Proposal{author_id: user.id}, %{})))
         |> put_flash(:info, "Governance proposal published.")}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, "You must join that community to propose there.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  def handle_event("cast_vote", %{"proposal_id" => pid, "option" => opt_str}, socket) do
    user = socket.assigns.current_user

    with {idx, ""} <- Integer.parse(opt_str),
         {:ok, _vote} <- Governance.cast_vote(pid, user, idx) do
      proposals =
        Governance.list_proposals(status: socket.assigns.status_filter, viewer_id: user.id)

      {:noreply,
       socket
       |> assign(:proposals, proposals)
       |> put_flash(:info, "Vote recorded.")}
    else
      {:error, :proposal_closed} ->
        {:noreply, put_flash(socket, :error, "Voting is closed on this proposal.")}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, "You do not have permission to vote here.")}

      {:error, %Ecto.Changeset{}} ->
        {:noreply, put_flash(socket, :info, "You have already voted on this proposal.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Unable to record vote.")}
    end
  end

  def handle_event("close_proposal", %{"id" => id}, socket) do
    user = socket.assigns.current_user

    case Governance.close_proposal_authorized(id, user) do
      {:ok, _} ->
        proposals =
          Governance.list_proposals(status: socket.assigns.status_filter, viewer_id: user.id)

        {:noreply,
         socket
         |> assign(:proposals, proposals)
         |> put_flash(:info, "Proposal closed.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Unauthorized to close proposal.")}
    end
  end

  defp user_voted?(proposal, user_id) do
    Enum.any?(proposal.votes || [], &(&1.voter_id == user_id))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render current_user={@current_user} active_tab={:governance} />

        <div class="flex-1 min-w-0 max-w-5xl mx-auto px-4 sm:px-6 py-6 space-y-6">
          <DesignSystem.page_header
            title="Community Proposals & Governance"
            subtitle="One-account-one-vote off-chain proposals stored transparently in PostgreSQL (no token custody required)."
          >
            <:actions>
              <button
                type="button"
                phx-click="toggle_form"
                class="red-btn-primary px-4 py-2 text-sm cursor-pointer"
              >
                New Proposal
              </button>
            </:actions>
          </DesignSystem.page_header>

          <div class="flex gap-2">
            <%= for {key, label} <- [{"all", "All"}, {"open", "Open"}, {"closed", "Closed"}] do %>
              <button
                type="button"
                phx-click="filter_status"
                phx-value-status={key}
                class={[
                  "px-3 py-1.5 rounded-lg text-xs font-medium cursor-pointer",
                  if(@status_filter == key,
                    do: "bg-[var(--color-primary)] text-white",
                    else: "red-btn-secondary"
                  )
                ]}
              >
                {label}
              </button>
            <% end %>
          </div>

          <%= if @show_form do %>
            <.form
              for={@form}
              id="proposal-form"
              phx-submit="create_proposal"
              class="red-surface rounded-xl p-5 space-y-3"
            >
              <.input field={@form[:title]} type="text" label="Proposal title" />
              <.input field={@form[:description]} type="textarea" label="Details & rationale" />
              <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <.input
                  field={@form[:server_id]}
                  type="select"
                  label="Scope"
                  options={[{"Platform-wide", ""} | Enum.map(@servers, &{&1.name, &1.id})]}
                />
                <.input
                  field={@form[:category]}
                  type="select"
                  label="Category"
                  options={~w(general policy product moderation feature)}
                />
              </div>
              <.input
                field={@form[:options]}
                type="text"
                label="Ballot options (comma separated)"
                value={Enum.join(@form[:options].value || ["Approve", "Reject", "Abstain"], ", ")}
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
                  Publish Proposal
                </button>
              </div>
            </.form>
          <% end %>

          <%= if @proposals == [] do %>
            <DesignSystem.empty_state
              icon="hero-scale"
              title="No governance proposals yet"
              description="Create a proposal to gather transparent community decisions."
            />
          <% else %>
            <div class="space-y-4">
              <%= for proposal <- @proposals do %>
                <% tally = Governance.tally_votes(proposal) %>
                <% total = length(proposal.votes || []) %>
                <article
                  id={"proposal-#{proposal.id}"}
                  class="red-surface rounded-xl p-5 space-y-4"
                >
                  <div class="flex flex-wrap items-start justify-between gap-2">
                    <div class="space-y-1">
                      <div class="flex flex-wrap gap-1.5">
                        <DesignSystem.pill_badge tone={
                          if(proposal.status == "open", do: "success", else: "neutral")
                        }>
                          {proposal.status}
                        </DesignSystem.pill_badge>
                        <DesignSystem.pill_badge>{proposal.category}</DesignSystem.pill_badge>
                        <%= if proposal.server do %>
                          <DesignSystem.pill_badge tone="accent">
                            {proposal.server.name}
                          </DesignSystem.pill_badge>
                        <% end %>
                      </div>
                      <h2 class="text-base font-semibold">{proposal.title}</h2>
                      <p class="text-xs text-[var(--color-text-subtle)]">
                        Proposed by @{proposal.author.username} · {total} vote(s)
                      </p>
                    </div>

                    <%= if proposal.status == "open" and (proposal.author_id == @current_user.id or @current_user.role in ["admin", "moderator"]) do %>
                      <button
                        type="button"
                        phx-click="close_proposal"
                        phx-value-id={proposal.id}
                        class="red-btn-secondary px-3 py-1 text-xs cursor-pointer"
                      >
                        Close Voting
                      </button>
                    <% end %>
                  </div>

                  <p class="text-sm text-[var(--color-text-muted)] whitespace-pre-wrap">
                    {proposal.description}
                  </p>

                  <div class="space-y-2">
                    <%= for opt <- tally do %>
                      <% opt_pct = if total > 0, do: round(opt.count / total * 100), else: 0 %>
                      <div class="space-y-1">
                        <div class="flex items-center justify-between text-xs">
                          <span class="font-medium">{opt.label}</span>
                          <span class="text-[var(--color-text-subtle)]">
                            {opt.count} ({opt_pct}%)
                          </span>
                        </div>
                        <div class="flex items-center gap-2">
                          <div class="flex-1 h-2 rounded-full bg-[var(--color-surface-alt)] overflow-hidden">
                            <div
                              class="h-full bg-[var(--color-primary)]"
                              style={"width: #{opt_pct}%"}
                            >
                            </div>
                          </div>
                          <%= if proposal.status == "open" and not user_voted?(proposal, @current_user.id) do %>
                            <button
                              type="button"
                              id={"vote-#{proposal.id}-#{opt.index}"}
                              phx-click="cast_vote"
                              phx-value-proposal_id={proposal.id}
                              phx-value-option={opt.index}
                              class="red-btn-secondary px-2.5 py-1 text-[11px] cursor-pointer shrink-0"
                            >
                              Vote
                            </button>
                          <% end %>
                        </div>
                      </div>
                    <% end %>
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
