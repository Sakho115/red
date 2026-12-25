defmodule Red.Zade.HealingCore do
  @moduledoc """
  Zade.HealingCore — The Self-Repair System.

  Monitors the heartbeat of each virtual engine.
  When an engine goes silent or crashes, HealingCore:
    1. Detects the silence via heartbeat timeout.
    2. Isolates the degraded engine by broadcasting a warning.
    3. Triggers an OTP supervisor restart of the engine's Worker.
    4. Restores the engine's last known global policy config.
    5. Records the full incident in AuditVault.
  """

  use GenServer
  require Logger
  alias Red.Zade.{AuditVault, PolicyEnforcer}

  # Heartbeat tolerance: 30 seconds before engine is considered degraded.
  @heartbeat_timeout_ms 30_000

  @engines [
    {Red.Ghost.Worker, :ghost},
    {Red.Oracle.Worker, :oracle},
    {Red.Keeper.Worker, :keeper},
    {Red.Sentinel.Worker, :sentinel}
  ]

  # --- Public API ---

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Manually triggers a health scan on all engines."
  def scan_all do
    GenServer.cast(__MODULE__, :scan_all)
  end

  # --- GenServer Callbacks ---

  @impl true
  def init(_opts) do
    # Schedule periodic health scan every 30 seconds
    schedule_scan()
    {:ok, %{last_scan: nil, incidents: []}}
  end

  @impl true
  def handle_cast(:scan_all, state) do
    incidents = perform_scan()
    {:noreply, %{state | last_scan: DateTime.utc_now(), incidents: incidents ++ state.incidents}}
  end

  @impl true
  def handle_info(:scheduled_scan, state) do
    incidents = perform_scan()
    schedule_scan()
    {:noreply, %{state | last_scan: DateTime.utc_now(), incidents: incidents ++ state.incidents}}
  end

  @impl true
  def handle_info(_msg, state), do: {:noreply, state}

  # --- Internal Healing Logic ---

  defp perform_scan do
    @engines
    |> Enum.flat_map(fn {worker_mod, engine_key} ->
      case Process.whereis(worker_mod) do
        nil ->
          Logger.error("[ZADE HealingCore] Engine #{engine_key} is DOWN. Initiating recovery...")
          heal_engine(worker_mod, engine_key)
          [{:incident, engine_key, :restarted, DateTime.utc_now()}]

        pid ->
          if Process.alive?(pid) do
            []
          else
            Logger.error(
              "[ZADE HealingCore] Engine #{engine_key} process dead. Initiating recovery..."
            )

            heal_engine(worker_mod, engine_key)
            [{:incident, engine_key, :restarted, DateTime.utc_now()}]
          end
      end
    end)
  end

  defp heal_engine(worker_mod, engine_key) do
    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:telemetry",
      {:engine_heartbeat, engine_key, %{status: :degraded}}
    )

    case Red.Engines.Supervisor.restart_worker(worker_mod) do
      {:ok, _pid} ->
        # Restore last known global policy to the restarted engine
        policies = PolicyEnforcer.all()
        Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:policy_reset, policies})

        Phoenix.PubSub.broadcast(
          Red.PubSub,
          "zade:telemetry",
          {:engine_heartbeat, engine_key, %{status: :online}}
        )

        AuditVault.record(
          :engine_healed,
          engine_key,
          %{action: :restarted_and_restored},
          :success,
          "zade:healing_core"
        )

        Logger.info("[ZADE HealingCore] Engine #{engine_key} recovered successfully.")

      {:error, reason} ->
        AuditVault.record(
          :engine_heal_failed,
          engine_key,
          %{reason: inspect(reason)},
          :failed,
          "zade:healing_core"
        )

        Logger.error("[ZADE HealingCore] Recovery of #{engine_key} FAILED: #{inspect(reason)}")
    end
  end

  defp schedule_scan do
    Process.send_after(self(), :scheduled_scan, @heartbeat_timeout_ms)
  end
end
