defmodule Red.Projects.Project do
  @moduledoc """
  Ecto schema for collaborative developer projects on Project Red.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @statuses ~w(idea planning building testing released archived)
  @visibilities ~w(public unlisted private)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "projects" do
    field :name, :string
    field :description, :string
    field :owner_id, Ecto.ULID
    field :category, :string, default: "software"
    field :tech_stack, {:array, :string}, default: []
    field :repo_url, :string
    field :website_url, :string
    field :visibility, :string, default: "public"
    field :license, :string
    field :cover_url, :string
    field :status, :string, default: "building"
    field :looking_for_developers, :boolean, default: false
    field :required_skills, {:array, :string}, default: []
    field :open_roles, {:array, :string}, default: []
    field :metadata, :map, default: %{}

    belongs_to :server, Red.Communities.Server
    has_many :channels, Red.Communities.Channel
    has_many :milestones, Red.Projects.Milestone
    has_many :tasks, Red.Projects.Task
    has_many :collaboration_requests, Red.Projects.CollaborationRequest

    timestamps(type: :utc_datetime)
  end

  def statuses, do: @statuses
  def visibilities, do: @visibilities

  @doc false
  def changeset(project, attrs) do
    project
    |> cast(attrs, [
      :name,
      :description,
      :category,
      :tech_stack,
      :repo_url,
      :website_url,
      :visibility,
      :license,
      :cover_url,
      :status,
      :looking_for_developers,
      :required_skills,
      :open_roles,
      :server_id,
      :metadata
    ])
    |> validate_required([:name, :description])
    |> validate_length(:name, min: 2, max: 120)
    |> validate_length(:description, max: 4000)
    |> validate_inclusion(:status, @statuses)
    |> validate_inclusion(:visibility, @visibilities)
  end
end
