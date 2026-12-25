defmodule Red.Zade.TelemetryAggregator do
  @moduledoc """
  Zade.TelemetryAggregator — The God Mode System View.

  Subscribes to the `zade:telemetry` PubSub channel where all 5 engines
  publish their health snapshots. Aggregates this into a single live
  system status map that the Engine Command Center UI subscribes to.
  """

  use GenServer
  alias Red.Zade.DefconController

  @engines [:frontman, :ghost, :oracle, :keeper, :sentinel]

  @initial_state Enum.reduce(@engines, %{}, fn engine, acc ->
                   Map.put(acc, engine, %{
                     status: :initializing,
                     memory_mb: 0,
                     queue_length: 0,
                     error_rate: 0,
                     last_seen: nil
                   })
                 end)

  # --- Public API ---

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Returns the full aggregated system snapshot."
  def system_snapshot do
    GenServer.call(__MODULE__, :snapshot)
  end

  @doc "Returns status for a specific engine."
  def engine_status(engine) when engine in @engines do
    GenServer.call(__MODULE__, {:engine_status, engine})
  end

  # --- GenServer Callbacks ---

  @impl true
  def init(_opts) do
    Phoenix.PubSub.subscribe(Red.PubSub, "zade:telemetry")
    {:ok, @initial_state}
  end

  @impl true
  def handle_call(:snapshot, _from, state) do
    snapshot = %{
      engines: state,
      defcon_level: DefconController.current_level(),
      defcon_status: DefconController.current_status(),
      snapshot_at: DateTime.utc_now()
    }

    {:reply, snapshot, state}
  end

  @impl true
  def handle_call({:engine_status, engine}, _from, state) do
    {:reply, Map.get(state, engine), state}
  end

  @impl true
  def handle_info({:engine_heartbeat, engine, metrics}, state) when engine in @engines do
    updated =
      Map.merge(Map.get(state, engine, %{}), Map.put(metrics, :last_seen, DateTime.utc_now()))

    {:noreply, Map.put(state, engine, updated)}
  end

  @impl true
  def handle_info(_msg, state), do: {:noreply, state}
end
