defmodule Red.Communities.Server do
  @moduledoc """
  Schema representing a Project Red community (`public`, `restricted`, or `private`).
  """
  use Ecto.Schema
  import Ecto.Changeset

  @visibilities ~w(public restricted private)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "servers" do
    field :name, :string
    field :description, :string
    field :visibility, :string, default: "public"
    field :category, :string, default: "engineering"
    field :rules, :string
    field :avatar_url, :string
    field :banner_url, :string
    field :deleted_at, :utc_datetime
    field :settings, :map, default: %{}

    belongs_to :owner, Red.Accounts.User
    has_many :members, Red.Communities.ServerMember
    has_many :categories, Red.Communities.Category
    has_many :channels, Red.Communities.Channel, foreign_key: :server_id
    has_many :membership_requests, Red.Communities.MembershipRequest

    timestamps(type: :utc_datetime)
  end

  def visibilities, do: @visibilities

  def changeset(server, attrs) do
    server
    |> cast(attrs, [
      :name,
      :description,
      :visibility,
      :category,
      :rules,
      :avatar_url,
      :banner_url,
      :owner_id,
      :deleted_at,
      :settings
    ])
    |> validate_required([:name, :owner_id])
    |> validate_length(:name, min: 2, max: 80)
    |> validate_length(:description, max: 600)
    |> validate_inclusion(:visibility, @visibilities)
  end
end
