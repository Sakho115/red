defmodule Red.Communities.MembershipRequest do
  @moduledoc """
  Join request submitted by a user to join a `restricted` (or approval-gated) community.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @statuses ~w(pending approved rejected)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "community_membership_requests" do
    field :message, :string
    field :status, :string, default: "pending"

    belongs_to :server, Red.Communities.Server
    belongs_to :user, Red.Accounts.User
    belongs_to :reviewed_by, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def changeset(req, attrs) do
    req
    |> cast(attrs, [:server_id, :user_id, :message, :status, :reviewed_by_id])
    |> validate_required([:server_id, :user_id])
    |> validate_length(:message, max: 500)
    |> validate_inclusion(:status, @statuses)
    |> unique_constraint([:server_id, :user_id])
  end
end
