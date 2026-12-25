defmodule Red.Shared.QueryHelpers do
  @moduledoc """
  Reusable query filter and helper functions for Ecto schemas in Red.
  """
  import Ecto.Query

  @doc """
  Filters out soft-deleted records.
  """
  def filter_active(query) do
    from q in query, where: is_nil(q.deleted_at)
  end

  @doc """
  Applies fuzzy ILIKE search filter on specified field.
  """
  def search_field(query, _field, nil), do: query
  def search_field(query, _field, ""), do: query

  def search_field(query, field, term) when is_binary(term) do
    search_term = "%#{term}%"
    from q in query, where: ilike(field(q, ^field), ^search_term)
  end
end
