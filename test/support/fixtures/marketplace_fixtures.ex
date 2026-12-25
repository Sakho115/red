defmodule Red.MarketplaceFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `Red.Marketplace` context.
  """

  @doc """
  Generate a listing.
  """
  def listing_fixture(attrs \\ %{}) do
    {:ok, listing} =
      attrs
      |> Enum.into(%{
        description: "some description",
        price_or_exchange: "some price_or_exchange",
        status: "some status",
        title: "some title"
      })
      |> Red.Marketplace.create_listing()

    listing
  end
end
