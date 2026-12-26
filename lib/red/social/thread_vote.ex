defmodule Red.Social.ThreadVote do
  @moduledoc """
  Tracks helpful upvotes on technical discussions and articles.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "thread_votes" do
    belongs_to :thread, Red.Social.Thread
    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(vote, attrs) do
    vote
    |> cast(attrs, [:thread_id, :user_id])
    |> validate_required([:thread_id, :user_id])
    |> unique_constraint([:thread_id, :user_id])
  end
end
