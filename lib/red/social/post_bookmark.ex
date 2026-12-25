defmodule Red.Social.PostBookmark do
  @moduledoc """
  User bookmarks for saving timeline posts.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "post_bookmarks" do
    belongs_to :post, Red.Social.Post
    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(bookmark, attrs) do
    bookmark
    |> cast(attrs, [:post_id, :user_id])
    |> validate_required([:post_id, :user_id])
    |> unique_constraint([:post_id, :user_id])
  end
end
