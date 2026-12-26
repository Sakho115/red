defmodule Red.Governance.Vote do
  @moduledoc """
  Tracks unique off-chain votes cast by members on community proposals.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "community_votes" do
    field :option_index, :integer

    belongs_to :proposal, Red.Governance.Proposal
    belongs_to :voter, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(vote, attrs) do
    vote
    |> cast(attrs, [:proposal_id, :voter_id, :option_index])
    |> validate_required([:proposal_id, :voter_id, :option_index])
    |> validate_number(:option_index, greater_than_or_equal_to: 0)
    |> unique_constraint([:proposal_id, :voter_id])
  end
end
