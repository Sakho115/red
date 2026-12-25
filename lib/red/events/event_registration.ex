defmodule Red.Events.EventRegistration do
  @moduledoc """
  Tracks user registrations for community events and hackathons.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "event_registrations" do
    belongs_to :hackathon, Red.Events.Hackathon
    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(reg, attrs) do
    reg
    |> cast(attrs, [:hackathon_id, :user_id])
    |> validate_required([:hackathon_id, :user_id])
    |> unique_constraint([:hackathon_id, :user_id])
  end
end
