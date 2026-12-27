defmodule Red.Zade.AuditVault do
  @moduledoc """
  Zade.AuditVault — Immutable Action Log.

  Maintains a fast in-memory ring buffer (Agent) and persists entries to the
  PostgreSQL `audit_events` table when the Repo is available.
  """

  use Agent

  alias Red.Repo
  alias Red.Zade.AuditEvent

  @max_buffer 500

  @type entry :: %{
          id: String.t(),
          actor: String.t(),
          action: atom(),
          target: atom() | :all,
          payload: map(),
          outcome: :success | :failed | :partial,
          timestamp: DateTime.t()
        }

  def start_link(_opts) do
    Agent.start_link(fn -> [] end, name: __MODULE__)
  end

  @doc """
  Records a new action entry in memory and attempts persistence to PostgreSQL.
  """
  @spec record(atom(), atom() | :all, map(), atom(), String.t()) :: {:ok, entry()}
  def record(action, target, payload, outcome \\ :success, actor \\ "zade:system") do
    entry = %{
      id: "audit_" <> (:crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)),
      actor: to_string(actor),
      action: action,
      target: target,
      payload: payload || %{},
      outcome: outcome,
      timestamp: DateTime.utc_now(:second)
    }

    Agent.update(__MODULE__, fn log -> Enum.take([entry | log], @max_buffer) end)
    persist_async(entry)
    {:ok, entry}
  end

  @doc """
  Returns the in-memory audit log, newest first.
  """
  @spec all() :: [entry()]
  def all do
    Agent.get(__MODULE__, & &1)
  end

  @doc """
  Returns the N most recent audit entries.
  """
  @spec recent(non_neg_integer()) :: [entry()]
  def recent(n \\ 20)

  def recent(n) when is_integer(n) and n > 0 do
    Agent.get(__MODULE__, &Enum.take(&1, n))
  end

  def recent(_n), do: []

  @doc """
  Filters in-memory audit log by action type.
  """
  @spec filter_by_action(atom()) :: [entry()]
  def filter_by_action(action) do
    Agent.get(__MODULE__, &Enum.filter(&1, fn e -> e.action == action end))
  end

  defp persist_async(entry) do
    if Process.whereis(Repo) do
      Task.start(fn ->
        try do
          %AuditEvent{}
          |> AuditEvent.changeset(%{
            actor: entry.actor,
            action: to_string(entry.action),
            target: to_string(entry.target),
            payload: stringify_map(entry.payload),
            outcome: to_string(entry.outcome)
          })
          |> Repo.insert()
        rescue
          _ -> :ok
        end
      end)
    end
  end

  defp stringify_map(map) when is_map(map) do
    Map.new(map, fn {k, v} -> {to_string(k), stringify_val(v)} end)
  end

  defp stringify_val(v) when is_atom(v), do: to_string(v)
  defp stringify_val(v) when is_tuple(v), do: Tuple.to_list(v)

  defp stringify_val(v) when is_struct(v) do
    if String.Chars.impl_for(v), do: to_string(v), else: inspect(v)
  end

  defp stringify_val(v) when is_map(v), do: stringify_map(v)
  defp stringify_val(v), do: v
end
