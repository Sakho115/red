defmodule Red.Projects.Milestone do
  @moduledoc """
  Ecto schema for project milestones.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "project_milestones" do
    field :title, :string
    field :description, :string
    field :status, :string, default: "open"
    field :due_date, :date

    belongs_to :project, Red.Projects.Project
    has_many :tasks, Red.Projects.Task

    timestamps(type: :utc_datetime)
  end

  def changeset(milestone, attrs) do
    milestone
    |> cast(attrs, [:project_id, :title, :description, :status, :due_date])
    |> validate_required([:project_id, :title])
    |> validate_inclusion(:status, ~w(open in_progress completed))
  end
end
