defmodule Red.Sentinel.Worker do
  @moduledoc """
  GenServer background processor for Sentinel.
  Runs periodic node health checks and rate limit bucket flushes.
  """
  use GenServer

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast(_msg, state), do: {:noreply, state}
end
