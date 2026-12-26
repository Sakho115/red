defmodule Red.Marketplace.SavedOpportunity do
  @moduledoc """
  Tracks opportunities and developer resources saved by a user.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "saved_opportunities" do
    belongs_to :listing, Red.Marketplace.Listing
    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(saved, attrs) do
    saved
    |> cast(attrs, [:listing_id, :user_id])
    |> validate_required([:listing_id, :user_id])
    |> unique_constraint([:listing_id, :user_id])
  end
end
