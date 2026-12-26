defmodule Red.Oracle.ReputationEvent do
  @moduledoc """
  Explainable audit log of contribution-based reputation changes for a user.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "reputation_events" do
    field :factor, :string
    field :delta, :integer
    field :reason, :string
    field :source_type, :string
    field :source_id, :string

    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(event, attrs) do
    event
    |> cast(attrs, [:user_id, :factor, :delta, :reason, :source_type, :source_id])
    |> validate_required([:user_id, :factor, :delta, :reason])
  end
end
