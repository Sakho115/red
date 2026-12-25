defmodule Red.Zade.PolicyEnforcer do
  @moduledoc """
  Zade.PolicyEnforcer — Global Platform Policy State.

  Holds live global configuration for Project Red. When a policy changes,
  Zade pushes the update atomically to all listening engines via PubSub.
  """

  use Agent
  alias Red.Zade.AuditVault

  @default_policies %{
    min_trust_score: 0.15,
    rate_limit_ceiling: 100,
    auth_rate_limit_per_15m: 20,
    active_ui_layout: "default",
    post_max_size_bytes: 5_000,
    ghost_writes: :enabled,
    ui_mode: :full,
    ipfs_pinning_enabled: true,
    keeper_finance_enabled: false,
    registration_open: true,
    maintenance_banner: nil
  }

  def start_link(_opts) do
    Agent.start_link(fn -> @default_policies end, name: __MODULE__)
  end

  @doc "Returns the current value for a policy key."
  def get(key), do: Agent.get(__MODULE__, &Map.get(&1, key))

  @doc "Returns the full global policy map."
  def all, do: Agent.get(__MODULE__, & &1)

  @doc "Updates a policy key and broadcasts the change to all engines."
  def push(key, value, actor \\ "zade:policy_enforcer") do
    Agent.update(__MODULE__, &Map.put(&1, key, value))

    if Process.whereis(Red.PubSub) do
      Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:policy_update, key, value})
    end

    AuditVault.record(:policy_push, :all, %{key: key, value: value}, :success, actor)
    {:ok, %{key: key, value: value}}
  end

  @doc "Resets all policies to platform defaults."
  def reset_to_defaults(actor \\ "developer") do
    Agent.update(__MODULE__, fn _ -> @default_policies end)

    if Process.whereis(Red.PubSub) do
      Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:policy_reset, @default_policies})
    end

    AuditVault.record(:policy_reset, :all, %{reset_to: :defaults}, :success, actor)
    {:ok, :defaults_restored}
  end
end
