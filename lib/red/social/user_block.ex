defmodule Red.Social.UserBlock do
  @moduledoc """
  Records blocked user relationships for safety and feed filtering.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "user_blocks" do
    belongs_to :blocker, Red.Accounts.User
    belongs_to :blocked, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(block, attrs) do
    block
    |> cast(attrs, [:blocker_id, :blocked_id])
    |> validate_required([:blocker_id, :blocked_id])
    |> unique_constraint([:blocker_id, :blocked_id])
  end
end
