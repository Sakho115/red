defmodule Red.SocialFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `Red.Social` context.
  """

  @doc """
  Generate a follow.
  """
  def follow_fixture(attrs \\ %{}) do
    follower_id = Map.get(attrs, :follower_id) || Red.AccountsFixtures.user_fixture().id
    following_id = Map.get(attrs, :following_id) || Red.AccountsFixtures.user_fixture().id

    {:ok, follow} =
      attrs
      |> Enum.into(%{
        follower_id: follower_id,
        following_id: following_id
      })
      |> Red.Social.create_follow()

    follow
  end
end
