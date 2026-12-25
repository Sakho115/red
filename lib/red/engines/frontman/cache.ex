defmodule Red.Frontman.Cache do
  @moduledoc """
  Sub-millisecond ETS cache for compiled Red Frontman virtual engine layouts and AST trees.
  """
  use GenServer

  @table :red_frontman_compiled_cache

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def get(slug) when is_binary(slug) do
    case :ets.lookup(@table, slug) do
      [{^slug, compiled_tree, timestamp}] ->
        if System.system_time(:second) - timestamp < 600 do
          {:ok, compiled_tree}
        else
          :ets.delete(@table, slug)
          {:error, :expired}
        end

      [] ->
        {:error, :not_found}
    end
  rescue
    _ -> {:error, :cache_unavailable}
  end

  def put(slug, compiled_tree) when is_binary(slug) do
    try do
      :ets.insert(@table, {slug, compiled_tree, System.system_time(:second)})
      :ok
    rescue
      _ -> :ok
    end
  end

  def invalidate(slug) when is_binary(slug) do
    try do
      :ets.delete(@table, slug)
      :ok
    rescue
      _ -> :ok
    end
  end

  @impl true
  def init(_opts) do
    table = :ets.new(@table, [:set, :public, :named_table, read_concurrency: true])
    {:ok, %{table: table}}
  end
end
