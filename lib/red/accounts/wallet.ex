defmodule Red.Accounts.Wallet do
  @moduledoc """
  Represents a user-linked public wallet address.
  Never stores seed phrases, recovery phrases, or private keys.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "user_wallets" do
    field :address, :string
    field :chain_id, :integer, default: 1
    field :label, :string
    field :is_primary, :boolean, default: false
    field :verified_at, :utc_datetime
    field :last_signed_at, :utc_datetime

    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def changeset(wallet, attrs) do
    wallet
    |> cast(attrs, [
      :user_id,
      :address,
      :chain_id,
      :label,
      :is_primary,
      :verified_at,
      :last_signed_at
    ])
    |> validate_required([:user_id, :address])
    |> update_change(:address, &String.downcase(String.trim(&1)))
    |> validate_format(:address, ~r/^0x[0-9a-f]{40}$/, message: "must be a valid 0x EVM address")
    |> validate_length(:label, max: 50)
    |> unique_constraint(:address)
  end
end
