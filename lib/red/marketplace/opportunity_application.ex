defmodule Red.Marketplace.OpportunityApplication do
  @moduledoc """
  Tracks developer applications or expressions of interest for opportunities.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "opportunity_applications" do
    field :message, :string
    field :portfolio_url, :string
    field :status, :string, default: "pending"

    belongs_to :listing, Red.Marketplace.Listing
    belongs_to :applicant, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def changeset(application, attrs) do
    application
    |> cast(attrs, [:listing_id, :applicant_id, :message, :portfolio_url, :status])
    |> validate_required([:listing_id, :applicant_id, :message])
    |> validate_inclusion(:status, ~w(pending reviewed accepted declined))
    |> unique_constraint([:listing_id, :applicant_id])
  end
end
