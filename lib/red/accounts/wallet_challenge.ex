defmodule Red.Accounts.WalletChallenge do
  @moduledoc """
  Single-use, expiring SIWE authentication challenge for wallet ownership verification.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "wallet_challenges" do
    field :address, :string
    field :nonce, :string
    field :message, :string
    field :expires_at, :utc_datetime
    field :consumed_at, :utc_datetime

    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(challenge, attrs) do
    challenge
    |> cast(attrs, [:user_id, :address, :nonce, :message, :expires_at, :consumed_at])
    |> validate_required([:address, :nonce, :message, :expires_at])
    |> update_change(:address, &String.downcase(String.trim(&1)))
    |> unique_constraint(:nonce)
  end
end
