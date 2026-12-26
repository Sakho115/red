defmodule Red.Communities.ServerMember do
  @moduledoc """
  Membership and role assignment for a user in a community server.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @roles ~w(owner admin moderator member guest)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "server_members" do
    field :role, :string, default: "member"

    belongs_to :user, Red.Accounts.User
    belongs_to :server, Red.Communities.Server
    many_to_many :roles, Red.Communities.Role, join_through: "server_member_roles"

    timestamps(type: :utc_datetime)
  end

  def roles, do: @roles

  def changeset(member, attrs) do
    member
    |> cast(attrs, [:user_id, :server_id, :role])
    |> validate_required([:user_id, :server_id, :role])
    |> validate_inclusion(:role, @roles)
    |> unique_constraint([:server_id, :user_id])
  end
end
