defmodule Red.Keeper.Worker do
  @moduledoc """
  GenServer background processor for Keeper.
  Handles pending tip queues, batch gas settlement, and escrow releases.
  """
  use GenServer

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def process_tip_async(tipper, creator, amount) do
    GenServer.cast(__MODULE__, {:tip, tipper, creator, amount})
  end

  @impl true
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast({:tip, tipper, creator, amount}, state) do
    Red.Keeper.Monetization.tip_creator(tipper, creator, amount)
    {:noreply, state}
  end

  @impl true
  def handle_cast(_msg, state), do: {:noreply, state}
end
