defmodule Red.Zade.Worker do
  @moduledoc """
  Zade.Worker — The Supreme Engine's Boot Process.

  Registered as the OTP GenServer entry point for Zade.
  Starts all Zade sub-systems and announces readiness to the cluster.
  """
  use GenServer
  require Logger

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    Logger.info("[ZADE] Supreme Engine online. Control plane active.")
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:system", {:zade_online, DateTime.utc_now()})
    {:ok, %{started_at: DateTime.utc_now()}}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, %{status: :online, started_at: state.started_at}, state}
  end

  @impl true
  def handle_cast(_msg, state), do: {:noreply, state}
end
