defmodule RedWeb.WalletLive do
  @moduledoc """
  Optional Web3 identity, wallet management, and verifiable contribution credentials.
  Non-custodial only: never requests or stores seed phrases or private keys.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Oracle
  alias Red.Social.Discussions
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    verifier_configured =
      not is_nil(Keyword.get(Application.get_env(:red, :web3, []), :signature_verifier))

    achievements = Oracle.list_user_achievements(user.id)
    endorsements = Accounts.list_skill_endorsements(user.id)
    peer_endorsements = Enum.reduce(endorsements, 0, fn entry, acc -> acc + entry.count end)

    reputation =
      Oracle.reputation_breakdown(%{
        verified_projects: length(Red.Projects.list_user_projects(user.id)),
        helpful_answers: Discussions.count_user_solutions(user.id),
        peer_endorsements: peer_endorsements,
        verified_achievements: length(achievements),
        verified_passkey: length(Accounts.list_user_keys(user.id)) > 0
      })

    {:ok,
     socket
     |> assign(:page_title, "Identity & Web3")
     |> assign(:wallets, Accounts.list_wallets(user.id))
     |> assign(:verifier_configured, verifier_configured)
     |> assign(:challenge, nil)
     |> assign(:challenge_form, to_form(%{"address" => ""}, as: :challenge))
     |> assign(:verify_form, to_form(%{"signature" => ""}, as: :verify))
     |> assign(:ipfs_status, Red.Ghost.ipfs_status())
     |> assign(:achievements, achievements)
     |> assign(:reputation, reputation)}
  end

  @impl true
  def handle_event("create_challenge", %{"challenge" => %{"address" => address}}, socket) do
    case Accounts.create_wallet_challenge(address, socket.assigns.current_user.id) do
      {:ok, challenge} ->
        {:noreply,
         socket
         |> assign(:challenge, challenge)
         |> put_flash(:info, "Single-use sign-in challenge generated (expires in 10 minutes).")}

      {:error, :invalid_address} ->
        {:noreply,
         put_flash(socket, :error, "Enter a valid 0x Ethereum address (42 characters).")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not create authentication challenge.")}
    end
  end

  def handle_event("verify_signature", %{"verify" => %{"signature" => sig}}, socket) do
    case socket.assigns.challenge do
      nil ->
        {:noreply, put_flash(socket, :error, "Generate a challenge first.")}

      challenge ->
        case Accounts.verify_and_link_wallet(socket.assigns.current_user.id, challenge.nonce, sig) do
          {:ok, _wallet} ->
            {:noreply,
             socket
             |> assign(:wallets, Accounts.list_wallets(socket.assigns.current_user.id))
             |> assign(:challenge, nil)
             |> put_flash(:info, "Wallet verified and linked.")}

          {:error, :signature_verifier_not_configured} ->
            {:noreply,
             put_flash(
               socket,
               :error,
               "No secp256k1 signature verifier is configured on this server yet. Wallet linking cannot be completed without cryptographic verification."
             )}

          {:error, reason} ->
            {:noreply, put_flash(socket, :error, "Verification failed: #{reason}")}
        end
    end
  end

  def handle_event("set_primary_wallet", %{"id" => wallet_id}, socket) do
    user_id = socket.assigns.current_user.id

    case Accounts.set_primary_wallet(user_id, wallet_id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:wallets, Accounts.list_wallets(user_id))
         |> put_flash(:info, "Primary wallet updated.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not update primary wallet.")}
    end
  end

  def handle_event("unlink_wallet", %{"id" => wallet_id}, socket) do
    user_id = socket.assigns.current_user.id

    case Accounts.unlink_wallet(user_id, wallet_id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:wallets, Accounts.list_wallets(user_id))
         |> put_flash(:info, "Wallet unlinked.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not unlink wallet.")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render current_user={@current_user} active_tab={:wallet} />

        <div class="flex-1 min-w-0 max-w-4xl mx-auto px-4 sm:px-6 py-6 space-y-6">
          <DesignSystem.page_header
            title="Identity & Web3"
            subtitle="Optional decentralized identity and wallet linking. Basic Project Red features never require a wallet."
          />

          <DesignSystem.wallet_panel wallets={@wallets} verifier_configured={@verifier_configured} />

          <section class="red-surface rounded-xl p-5 space-y-4">
            <h2 class="text-base font-semibold">Link a Wallet (Non-Custodial SIWE Challenge)</h2>
            <p class="text-xs text-[var(--color-text-muted)]">
              Enter your public <code>0x</code>
              address to create an expiring, single-use message to sign in your wallet app. Never enter a seed phrase or private key.
            </p>

            <.form
              for={@challenge_form}
              id="wallet-challenge-form"
              phx-submit="create_challenge"
              class="flex flex-col sm:flex-row gap-2"
            >
              <input
                type="text"
                name="challenge[address]"
                placeholder="0x..."
                class="red-input font-mono"
                required
              />
              <button type="submit" class="red-btn-primary px-4 py-2 text-sm shrink-0 cursor-pointer">
                Generate challenge
              </button>
            </.form>

            <%= if @challenge do %>
              <div class="space-y-3 pt-2 border-t border-[var(--color-border)]">
                <p class="text-xs font-medium text-[var(--color-text-muted)]">
                  Sign this exact message with your wallet:
                </p>
                <pre class="p-3 rounded-lg bg-[var(--color-surface-alt)] border border-[var(--color-border)] text-xs font-mono overflow-x-auto whitespace-pre-wrap">{@challenge.message}</pre>

                <.form
                  for={@verify_form}
                  id="wallet-verify-form"
                  phx-submit="verify_signature"
                  class="space-y-2"
                >
                  <input
                    type="text"
                    name="verify[signature]"
                    placeholder="0x signature hex (132 chars)"
                    class="red-input font-mono"
                    required
                  />
                  <button type="submit" class="red-btn-secondary px-4 py-2 text-sm cursor-pointer">
                    Verify &amp; link wallet
                  </button>
                </.form>
              </div>
            <% end %>
          </section>

          <section id="portable-credentials-panel" class="red-surface rounded-xl p-5 space-y-4">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <div>
                <h2 class="text-base font-semibold">
                  Contribution Reputation &amp; Verifiable Credentials
                </h2>
                <p class="text-xs text-[var(--color-text-muted)]">
                  Transparent off-chain contribution breakdown computed by Oracle.
                </p>
              </div>
              <DesignSystem.pill_badge tone="primary">
                {@reputation.level} · {@reputation.total} pts
              </DesignSystem.pill_badge>
            </div>

            <div class="grid grid-cols-2 sm:grid-cols-4 gap-3 text-xs">
              <%= for {factor, pts} <- @reputation.factors do %>
                <div class="rounded-lg border border-[var(--color-border)] bg-[var(--color-surface-alt)] p-3">
                  <span class="block text-[var(--color-text-subtle)] capitalize">
                    {factor |> Atom.to_string() |> String.replace("_", " ")}
                  </span>
                  <span class="font-semibold text-sm">{pts}</span>
                </div>
              <% end %>
            </div>

            <%= if @achievements == [] do %>
              <p class="text-xs text-[var(--color-text-subtle)]">
                No verified achievement badges earned yet.
              </p>
            <% else %>
              <div class="flex flex-wrap gap-2">
                <%= for ach <- @achievements do %>
                  <DesignSystem.pill_badge tone="success">{ach.title}</DesignSystem.pill_badge>
                <% end %>
              </div>
            <% end %>
          </section>

          <section class="red-surface rounded-xl p-5 space-y-2">
            <h2 class="text-base font-semibold">IPFS Ownership Distinction</h2>
            <p class="text-xs text-[var(--color-text-muted)] leading-relaxed">
              Project Red distinguishes between content author account, SHA-256 integrity digest,
              IPFS CID, wallet signature, optional on-chain attestation, and legal copyright.
              IPFS pinning status on this server: <strong>
                {if(@ipfs_status.configured?,
                  do: Atom.to_string(@ipfs_status.provider),
                  else: "unconfigured"
                )}
              </strong>.
            </p>
          </section>
        </div>

        <DesignSystem.mobile_bottom_nav active_tab={:home} />
      </div>
    </Layouts.app>
    """
  end
end
