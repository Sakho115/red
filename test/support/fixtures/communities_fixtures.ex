defmodule Red.CommunitiesFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `Red.Communities` context.
  """

  @doc """
  Generate a server.
  """
  def server_fixture(attrs \\ %{}) do
    attrs_map = Enum.into(attrs, %{})
    owner_id = Map.get(attrs_map, :owner_id) || Red.AccountsFixtures.user_fixture().id

    {:ok, server} =
      attrs_map
      |> Map.put_new(:name, "some server")
      |> Map.put(:owner_id, owner_id)
      |> Red.Communities.create_server(owner_id)

    server
  end

  @doc """
  Generate a category.
  """
  def category_fixture(attrs \\ %{}) do
    server = server_fixture()

    {:ok, category} =
      attrs
      |> Enum.into(%{
        name: "some category",
        server_id: server.id
      })
      |> Red.Communities.create_category()

    category
  end

  @doc """
  Generate a channel.
  """
  def channel_fixture(attrs \\ %{}) do
    category = category_fixture()
    server = Red.Communities.get_server!(category.server_id)

    {:ok, channel} =
      attrs
      |> Enum.into(%{
        name: "some channel",
        type: :general_chat,
        server_id: server.id,
        category_id: category.id
      })
      |> Red.Communities.create_channel()

    channel
  end
end
