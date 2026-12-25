defmodule Red.Oracle.Worker do
  @moduledoc """
  GenServer background processor for Oracle.
  Handles async reputation updates, content scanning queues, and feed ranking jobs.
  """
  use GenServer

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def scan_async(text) do
    GenServer.cast(__MODULE__, {:scan, text})
  end

  @impl true
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast({:scan, text}, state) do
    Red.Oracle.ContentFilter.evaluate_content(text)
    {:noreply, state}
  end

  @impl true
  def handle_cast(_msg, state), do: {:noreply, state}
end
