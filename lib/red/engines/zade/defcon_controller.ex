defmodule Red.Zade.DefconController do
  @moduledoc """
  Zade.DefconController — Automated Threat Response Protocol.

  Maintains a 5-level DEFCON state machine for the Red platform.
  When the threat level changes, Zade broadcasts targeted lockdown
  commands to all relevant engines automatically.

  DEFCON Levels:
    5 — Nominal      : Full open platform, all engines unrestricted.
    4 — Elevated     : Sybil rate rising. Oracle tightens trust scoring.
    3 — Guarded      : Bot flood detected. Sentinel halves rate limits.
    2 — High Risk    : Economic attack. Keeper suspends gas sponsorship.
    1 — Lockdown     : Full compromise. Frontman goes read-only. Ghost denies writes.
  """

  use GenServer
  alias Red.Zade.AuditVault

  @defcon_labels %{
    5 => :nominal,
    4 => :elevated,
    3 => :guarded,
    2 => :high_risk,
    1 => :lockdown
  }

  # --- Public API ---

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Returns the current DEFCON level (1–5)."
  @spec current_level() :: 1..5
  def current_level do
    GenServer.call(__MODULE__, :current_level)
  end

  @doc "Returns the DEFCON label for the current level."
  @spec current_status() :: atom()
  def current_status do
    level = current_level()
    Map.get(@defcon_labels, level, :unknown)
  end

  @doc """
  Transitions the DEFCON level and broadcasts cross-engine commands.
  Lower number = higher threat. 1 is maximum lockdown.
  """
  @spec set_level(1..5) :: :ok
  def set_level(level) when level in 1..5 do
    GenServer.cast(__MODULE__, {:set_level, level})
  end

  # --- GenServer Callbacks ---

  @impl true
  def init(_state) do
    # Start at DEFCON 5 — Nominal
    {:ok, %{level: 5, changed_at: DateTime.utc_now()}}
  end

  @impl true
  def handle_call(:current_level, _from, state) do
    {:reply, state.level, state}
  end

  @impl true
  def handle_cast({:set_level, level}, state) do
    if level != state.level do
      broadcast_defcon_protocol(level)

      AuditVault.record(
        :defcon_transition,
        :all,
        %{from: state.level, to: level, label: @defcon_labels[level]},
        :success,
        "zade:defcon_controller"
      )

      require Logger

      Logger.warning(
        "[ZADE] DEFCON #{level} — #{@defcon_labels[level] |> Atom.to_string() |> String.upcase()}"
      )
    end

    {:noreply, %{state | level: level, changed_at: DateTime.utc_now()}}
  end

  # --- Internal DEFCON Protocol ---

  defp broadcast_defcon_protocol(1) do
    # DEFCON 1: Critical Lockdown
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:defcon, 1, :lockdown})
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:policy_update, :ui_mode, :read_only})

    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:commands",
      {:policy_update, :ghost_writes, :disabled}
    )

    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:revoke_all_sessions})

    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:commands",
      {:policy_update, :gas_sponsorship, :suspended}
    )
  end

  defp broadcast_defcon_protocol(2) do
    # DEFCON 2: High Risk — Economic attack response
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:defcon, 2, :high_risk})

    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:commands",
      {:policy_update, :gas_sponsorship, :suspended}
    )

    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:policy_update, :tip_queue, :paused})
  end

  defp broadcast_defcon_protocol(3) do
    # DEFCON 3: Guarded — Bot flood response
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:defcon, 3, :guarded})

    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:commands",
      {:policy_update, :rate_limit_ceiling, 50}
    )

    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:commands",
      {:policy_update, :min_trust_score, 0.55}
    )
  end

  defp broadcast_defcon_protocol(4) do
    # DEFCON 4: Elevated — Sybil rate rising
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:defcon, 4, :elevated})

    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:commands",
      {:policy_update, :min_trust_score, 0.40}
    )
  end

  defp broadcast_defcon_protocol(5) do
    # DEFCON 5: Nominal — Resume full operations
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:defcon, 5, :nominal})
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:policy_update, :ui_mode, :full})

    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:commands",
      {:policy_update, :ghost_writes, :enabled}
    )

    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:commands",
      {:policy_update, :gas_sponsorship, :active}
    )

    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:commands",
      {:policy_update, :rate_limit_ceiling, 100}
    )

    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:commands",
      {:policy_update, :min_trust_score, 0.15}
    )
  end
end
