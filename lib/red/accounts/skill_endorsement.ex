defmodule Red.Accounts.SkillEndorsement do
  @moduledoc """
  Peer skill endorsement between Project Red developers.
  Self-endorsement is prohibited.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "skill_endorsements" do
    field :skill, :string
    belongs_to :user, Red.Accounts.User
    belongs_to :endorser, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(endorsement, attrs) do
    endorsement
    |> cast(attrs, [:user_id, :endorser_id, :skill])
    |> validate_required([:user_id, :endorser_id, :skill])
    |> update_change(:skill, &String.trim/1)
    |> validate_length(:skill, min: 1, max: 60)
    |> validate_not_self()
    |> unique_constraint([:user_id, :endorser_id, :skill])
  end

  defp validate_not_self(changeset) do
    if get_field(changeset, :user_id) == get_field(changeset, :endorser_id) do
      add_error(changeset, :endorser_id, "cannot endorse your own skill")
    else
      changeset
    end
  end
end
