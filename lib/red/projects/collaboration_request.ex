defmodule Red.Projects.CollaborationRequest do
  @moduledoc """
  Tracks applications from developers requesting to join a project.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "collaboration_requests" do
    field :requested_role, :string, default: "contributor"
    field :message, :string
    field :status, :string, default: "pending"

    belongs_to :project, Red.Projects.Project
    belongs_to :applicant, Red.Accounts.User
    belongs_to :reviewed_by, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def changeset(req, attrs) do
    req
    |> cast(attrs, [
      :project_id,
      :applicant_id,
      :requested_role,
      :message,
      :status,
      :reviewed_by_id
    ])
    |> validate_required([:project_id, :applicant_id, :requested_role])
    |> validate_inclusion(:requested_role, ~w(admin maintainer contributor viewer))
    |> validate_inclusion(:status, ~w(pending approved rejected))
    |> unique_constraint([:project_id, :applicant_id])
  end
end
