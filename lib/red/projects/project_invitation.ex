defmodule Red.Projects.ProjectInvitation do
  @moduledoc """
  Contributor invitations issued by project owners or admins.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "project_invitations" do
    field :role, :string, default: "editor"
    field :status, :string, default: "pending"

    belongs_to :project, Red.Projects.Project
    belongs_to :inviter, Red.Accounts.User
    belongs_to :invitee, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def changeset(invitation, attrs) do
    invitation
    |> cast(attrs, [:project_id, :inviter_id, :invitee_id, :role, :status])
    |> validate_required([:project_id, :inviter_id, :invitee_id, :role])
    |> validate_inclusion(:role, ~w(viewer editor admin))
    |> validate_inclusion(:status, ~w(pending accepted declined))
    |> unique_constraint([:project_id, :invitee_id])
  end
end
