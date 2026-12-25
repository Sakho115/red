defmodule RedWeb.Frontman.Web3Components do
  @moduledoc """
  Validated functional HEEx widgets for the Red Frontman SDUI engine.
  Uses honest status labels and the neutral light/dark design system
  (no fabricated addresses, fake feeds, or misleading encryption labels).
  """
  use Phoenix.Component
  use RedWeb, :verified_routes

  def identity_card_widget(assigns) do
    assigns = assign_new(assigns, :config, fn -> %{} end)

    ~H"""
    <div class="red-surface rounded-xl p-5 space-y-3">
      <div class="flex items-center justify-between gap-2">
        <h3 class="text-sm font-semibold text-[var(--color-text)]">Red Passkey Identity</h3>
        <span class="px-2 py-0.5 rounded-full text-[11px] font-medium bg-[var(--color-accent-soft)] text-[var(--color-accent)]">
          WebAuthn
        </span>
      </div>
      <p class="text-xs text-[var(--color-text-muted)] leading-relaxed">
        Passwordless sign-in via device passkeys, email OTP, or magic links. Optional EVM wallet linking is available in Settings.
      </p>
      <.link
        navigate={~p"/wallet"}
        class="inline-block text-xs font-medium text-[var(--color-primary)] hover:underline"
      >
        Manage identity
      </.link>
    </div>
    """
  end

  def token_gate_widget(assigns) do
    assigns = assign_new(assigns, :config, fn -> %{} end)

    ~H"""
    <div class="red-surface rounded-xl p-5 space-y-3">
      <div class="flex items-center justify-between gap-2">
        <h3 class="text-sm font-semibold text-[var(--color-text)]">
          {Map.get(@config, "gate_title", "Optional Access Gate")}
        </h3>
        <span class="px-2 py-0.5 rounded-full text-[11px] font-medium bg-[var(--color-surface-alt)] text-[var(--color-text-muted)]">
          Optional
        </span>
      </div>
      <p class="text-xs text-[var(--color-text-muted)] leading-relaxed">
        Communities can optionally restrict specialized spaces using verified credentials. Core social features never require tokens.
      </p>
    </div>
    """
  end

  def feed_widget(assigns) do
    assigns = assign_new(assigns, :config, fn -> %{} end)

    ~H"""
    <div class="red-surface rounded-xl p-5 space-y-3">
      <div class="flex items-center justify-between gap-2">
        <h3 class="text-sm font-semibold text-[var(--color-text)]">
          {Map.get(@config, "title", "Red Decentralized Feed")}
        </h3>
        <span class="text-[11px] text-[var(--color-text-subtle)]">PostgreSQL + PubSub</span>
      </div>
      <p class="text-xs text-[var(--color-text-muted)] leading-relaxed">
        Real-time social feed with optional public IPFS pinning for posts and build logs.
      </p>
      <.link
        navigate={~p"/"}
        class="inline-block text-xs font-medium text-[var(--color-primary)] hover:underline"
      >
        Open feed
      </.link>
    </div>
    """
  end

  def ipfs_vault_widget(assigns) do
    status = Red.Ghost.ipfs_status()
    assigns = assigns |> assign_new(:config, fn -> %{} end) |> assign(:ipfs_status, status)

    ~H"""
    <div class="red-surface rounded-xl p-5 space-y-3">
      <div class="flex items-center justify-between gap-2">
        <h3 class="text-sm font-semibold text-[var(--color-text)]">Red IPFS Vault Storage</h3>
        <span class={[
          "px-2 py-0.5 rounded-full text-[11px] font-medium",
          if(@ipfs_status.configured?,
            do: "bg-[var(--color-success-soft)] text-[var(--color-success)]",
            else: "bg-[var(--color-warning-soft)] text-[var(--color-warning)]"
          )
        ]}>
          {if(@ipfs_status.configured?,
            do: Atom.to_string(@ipfs_status.provider),
            else: "Not configured"
          )}
        </span>
      </div>
      <p class="text-xs text-[var(--color-text-muted)] leading-relaxed">
        Public files can be pinned to a configured IPFS node or pinning service. Private files remain stored off-IPFS.
      </p>
      <.link
        navigate={~p"/vault"}
        class="inline-block text-xs font-medium text-[var(--color-primary)] hover:underline"
      >
        Open vault
      </.link>
    </div>
    """
  end

  def chat_pane_widget(assigns) do
    assigns = assign_new(assigns, :config, fn -> %{} end)

    ~H"""
    <div class="red-surface rounded-xl p-5 space-y-3">
      <h3 class="text-sm font-semibold text-[var(--color-text)]">
        Real-Time Messaging (#{Map.get(@config, "channel", "general")})
      </h3>
      <p class="text-xs text-[var(--color-text-muted)] leading-relaxed">
        Live channels and direct messages powered by Phoenix PubSub and Channels. Messages are stored in PostgreSQL (not E2EE).
      </p>
      <.link
        navigate={~p"/dms"}
        class="inline-block text-xs font-medium text-[var(--color-primary)] hover:underline"
      >
        Open messages
      </.link>
    </div>
    """
  end

  def thread_discussion_widget(assigns) do
    assigns = assign_new(assigns, :config, fn -> %{} end)

    ~H"""
    <div class="red-surface rounded-xl p-5 space-y-3">
      <h3 class="text-sm font-semibold text-[var(--color-text)]">Q&amp;A Discussions</h3>
      <p class="text-xs text-[var(--color-text-muted)] leading-relaxed">
        Structured engineering threads with accepted solutions that contribute to transparent reputation scores.
      </p>
      <.link
        navigate={~p"/threads"}
        class="inline-block text-xs font-medium text-[var(--color-primary)] hover:underline"
      >
        Browse discussions
      </.link>
    </div>
    """
  end
end
