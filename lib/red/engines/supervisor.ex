defmodule Red.Engines.Supervisor do
  @moduledoc """
  Supervises the virtual engine fleet data-plane workers (`Frontman.Cache`,
  `Ghost.Worker`, `Oracle.Worker`, `Keeper.Worker`, `Sentinel.Worker`).

  `Red.Zade.HealingCore` restarts degraded workers through this supervisor so
  they remain properly linked to the OTP supervision tree.
  """
  use Supervisor

  def start_link(opts \\ []) do
    Supervisor.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    children = [
      Red.Frontman.Cache,
      Red.Ghost.Worker,
      Red.Oracle.Worker,
      Red.Keeper.Worker,
      Red.Sentinel.Worker
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end

  @doc """
  Restarts a supervised engine worker by module name.
  """
  def restart_worker(worker_mod) when is_atom(worker_mod) do
    case Supervisor.terminate_child(__MODULE__, worker_mod) do
      :ok ->
        Supervisor.restart_child(__MODULE__, worker_mod)

      {:error, :not_found} ->
        Supervisor.start_child(__MODULE__, worker_mod)

      {:error, reason} ->
        {:error, reason}
    end
  end
end
