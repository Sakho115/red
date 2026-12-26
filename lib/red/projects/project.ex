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
    field :primary_language, :string
    field :demo_url, :string
    field :docs_url, :string
    field :is_open_source, :boolean, default: true
    field :is_featured, :boolean, default: false
    field :screenshots, {:array, :string}, default: []
    field :metadata, :map, default: %{}

    belongs_to :server, Red.Communities.Server
    has_many :channels, Red.Communities.Channel
    has_many :members, Red.Projects.ProjectMember
    has_many :milestones, Red.Projects.Milestone
    has_many :tasks, Red.Projects.Task
    has_many :collaboration_requests, Red.Projects.CollaborationRequest

    timestamps(type: :utc_datetime)
  end

  def statuses, do: @statuses
  def visibilities, do: @visibilities

  @doc false
  def changeset(project, attrs) do
    attrs = normalize_array_fields(attrs)

    project
    |> cast(attrs, [
      :name,
      :description,
      :category,
      :tech_stack,
      :repo_url,
      :website_url,
      :demo_url,
      :docs_url,
      :primary_language,
      :visibility,
      :license,
      :cover_url,
      :status,
      :looking_for_developers,
      :required_skills,
      :open_roles,
      :is_open_source,
      :is_featured,
      :screenshots,
      :server_id,
      :metadata
    ])
    |> validate_required([:name, :description])
    |> validate_length(:name, min: 2, max: 120)
    |> validate_length(:description, max: 4000)
    |> validate_inclusion(:status, @statuses)
    |> validate_inclusion(:visibility, @visibilities)
  end

  defp normalize_array_fields(attrs) when is_map(attrs) do
    Enum.reduce([:tech_stack, :required_skills, :open_roles, :screenshots], attrs, fn key, acc ->
      str_key = Atom.to_string(key)

      cond do
        is_binary(Map.get(acc, key)) ->
          Map.put(acc, key, split_csv(Map.get(acc, key)))

        is_binary(Map.get(acc, str_key)) ->
          Map.put(acc, str_key, split_csv(Map.get(acc, str_key)))

        true ->
          acc
      end
    end)
  end

  defp normalize_array_fields(attrs), do: attrs

  defp split_csv(val) do
    val
    |> String.split(",")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end
end
