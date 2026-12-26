defmodule Red.Projects.ProjectAnnouncement do
  @moduledoc """
  Official updates and release announcements published inside a project workspace.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "project_announcements" do
    field :title, :string
    field :body, :string

    belongs_to :project, Red.Projects.Project
    belongs_to :author, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def changeset(announcement, attrs) do
    announcement
    |> cast(attrs, [:project_id, :author_id, :title, :body])
    |> validate_required([:project_id, :author_id, :title, :body])
    |> validate_length(:title, min: 2, max: 140)
  end
end
