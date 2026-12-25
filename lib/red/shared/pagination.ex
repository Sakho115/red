defmodule Red.Shared.Pagination do
  @moduledoc """
  Reusable pagination helper for Ecto queries across the Red application.
  """
  import Ecto.Query

  @default_limit 20
  @max_limit 100

  @doc """
  Applies limit and offset options to an Ecto query.
  """
  def paginate(query, opts \\ %{}) do
    limit = normalize_limit(Map.get(opts, :limit) || Map.get(opts, "limit") || @default_limit)
    offset = normalize_offset(Map.get(opts, :offset) || Map.get(opts, "offset") || 0)

    query
    |> limit(^limit)
    |> offset(^offset)
  end

  defp normalize_limit(val) when is_integer(val), do: max(1, min(val, @max_limit))

  defp normalize_limit(val) when is_binary(val) do
    case Integer.parse(val) do
      {num, _} -> normalize_limit(num)
      :error -> @default_limit
    end
  end

  defp normalize_limit(_), do: @default_limit

  defp normalize_offset(val) when is_integer(val), do: max(0, val)

  defp normalize_offset(val) when is_binary(val) do
    case Integer.parse(val) do
      {num, _} -> normalize_offset(num)
      :error -> 0
    end
  end

  defp normalize_offset(_), do: 0
end
