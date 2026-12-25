defmodule Red.Social.UserMute do
  @moduledoc """
  Records muted user relationships to hide posts without blocking interaction.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "user_mutes" do
    belongs_to :muter, Red.Accounts.User
    belongs_to :muted, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(mute, attrs) do
    mute
    |> cast(attrs, [:muter_id, :muted_id])
    |> validate_required([:muter_id, :muted_id])
    |> unique_constraint([:muter_id, :muted_id])
  end
end
