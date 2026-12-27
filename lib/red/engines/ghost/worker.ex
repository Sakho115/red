defmodule Red.Ghost.Worker do
  @moduledoc """
  Async GenServer background processor for Ghost.
  Handles background tasks like reputation updates, batch IPFS pinning, and indexing.
  """
  use GenServer

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def dispatch_async(task) do
    GenServer.cast(__MODULE__, {:dispatch, task})
  end

  @impl true
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast({:dispatch, %{type: type, payload: payload} = task}, state) do
    user_session = Map.get(task, :user_session, %{})
    Red.Ghost.Engine.execute_action(type, payload, user_session)
    {:noreply, state}
  end

  @impl true
  def handle_cast({:dispatch, task}, state) when is_function(task, 0) do
    task.()
    {:noreply, state}
  end

  @impl true
  def handle_cast(_msg, state) do
    {:noreply, state}
  end
end
