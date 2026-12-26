defmodule Red.Social.CommentVote do
  @moduledoc """
  Tracks helpful upvotes on answers and replies inside discussions.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "comment_votes" do
    belongs_to :comment, Red.Social.Comment
    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(vote, attrs) do
    vote
    |> cast(attrs, [:comment_id, :user_id])
    |> validate_required([:comment_id, :user_id])
    |> unique_constraint([:comment_id, :user_id])
  end
end
