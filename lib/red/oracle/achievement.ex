defmodule Red.Oracle.Achievement do
  @moduledoc """
  Contribution and collaboration achievement badges earned on Project Red.
  Optional IPFS/on-chain `attestation_cid` is stored separately from off-chain award state.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "user_achievements" do
    field :slug, :string
    field :title, :string
    field :description, :string
    field :icon, :string, default: "hero-trophy"
    field :attestation_cid, :string
    field :awarded_at, :utc_datetime

    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(achievement, attrs) do
    achievement
    |> cast(attrs, [:user_id, :slug, :title, :description, :icon, :attestation_cid, :awarded_at])
    |> validate_required([:user_id, :slug, :title, :awarded_at])
    |> unique_constraint([:user_id, :slug])
  end
end
