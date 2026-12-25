defmodule Red.Projects.Task do
  @moduledoc """
  Ecto schema for project tasks.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "project_tasks" do
    field :title, :string
    field :description, :string
    field :status, :string, default: "todo"
    field :priority, :string, default: "normal"

    belongs_to :project, Red.Projects.Project
    belongs_to :milestone, Red.Projects.Milestone
    belongs_to :assignee, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def changeset(task, attrs) do
    task
    |> cast(attrs, [
      :project_id,
      :milestone_id,
      :assignee_id,
      :title,
      :description,
      :status,
      :priority
    ])
    |> validate_required([:project_id, :title])
    |> validate_inclusion(:status, ~w(todo in_progress review done))
    |> validate_inclusion(:priority, ~w(low normal high urgent))
  end
end
