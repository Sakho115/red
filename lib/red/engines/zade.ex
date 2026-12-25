defmodule Red.Zade do
  @moduledoc """
  Red.Zade — The Supreme Engine.

  The Control Plane of the Red Web3 platform. Zade does not move data.
  Zade moves the rules that govern data. Silent until it needs to act.
  Commanding when it does.

  ## Public API

      Red.Zade.execute(:ban_wallet, %{address: "0xabc"})
      Red.Zade.trigger_defcon(2)
      Red.Zade.push_policy(:royalty_split, {85, 15})
      Red.Zade.system_status()
      Red.Zade.audit_log()
  """

  alias Red.Zade.{
    Commander,
    DefconController,
    PolicyEnforcer,
    TelemetryAggregator,
    AuditVault,
    HealingCore
  }

  # --- Commander ---

  @doc "Executes a named administrative command across the engine fleet."
  defdelegate execute(command, payload \\ %{}, actor \\ "developer"), to: Commander

  @doc "Returns list of all valid Zade commands."
  defdelegate list_commands(), to: Commander

  # --- DEFCON ---

  @doc "Transitions the platform to the specified DEFCON level (1–5)."
  defdelegate trigger_defcon(level), to: DefconController, as: :set_level

  @doc "Returns the current DEFCON level."
  defdelegate defcon_level(), to: DefconController, as: :current_level

  @doc "Returns the human-readable DEFCON status."
  defdelegate defcon_status(), to: DefconController, as: :current_status

  # --- Policy ---

  @doc "Pushes a live policy change to all relevant engines instantly."
  defdelegate push_policy(key, value, actor \\ "developer"), to: PolicyEnforcer, as: :push

  @doc "Returns the full live global policy map."
  defdelegate policies(), to: PolicyEnforcer, as: :all

  @doc "Returns a specific policy value."
  defdelegate get_policy(key), to: PolicyEnforcer, as: :get

  @doc "Resets all policies to factory defaults."
  defdelegate reset_policies(actor \\ "developer"), to: PolicyEnforcer, as: :reset_to_defaults

  # --- Telemetry ---

  @doc "Returns a full aggregated snapshot of all 5 engine health metrics."
  defdelegate system_status(), to: TelemetryAggregator, as: :system_snapshot

  @doc "Returns health metrics for a single engine."
  defdelegate engine_status(engine), to: TelemetryAggregator

  # --- Audit Vault ---

  @doc "Returns the full immutable audit log, newest first."
  defdelegate audit_log(), to: AuditVault, as: :all

  @doc "Returns the N most recent audit entries."
  defdelegate recent_audit(n \\ 20), to: AuditVault, as: :recent

  # --- Healing Core ---

  @doc "Manually triggers a health scan of all engines."
  defdelegate heal(), to: HealingCore, as: :scan_all
end
