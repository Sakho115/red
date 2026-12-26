defmodule Red.Social.ThreadBookmark do
  @moduledoc """
  Tracks user bookmarks on technical discussions, Q&A threads, and tutorials.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "thread_bookmarks" do
    belongs_to :thread, Red.Social.Thread
    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(bookmark, attrs) do
    bookmark
    |> cast(attrs, [:thread_id, :user_id])
    |> validate_required([:thread_id, :user_id])
    |> unique_constraint([:thread_id, :user_id])
  end
end
