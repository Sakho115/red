defmodule Red.Social.PollVote do
  @moduledoc """
  Single-choice vote cast by a user on a poll post.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "poll_votes" do
    field :option_index, :integer

    belongs_to :post, Red.Social.Post
    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(vote, attrs) do
    vote
    |> cast(attrs, [:post_id, :user_id, :option_index])
    |> validate_required([:post_id, :user_id, :option_index])
    |> validate_number(:option_index, greater_than_or_equal_to: 0, less_than: 6)
    |> unique_constraint([:post_id, :user_id], message: "already voted on this poll")
  end
end
