defmodule Red.Projects.ProjectBookmark do
  @moduledoc """
  Tracks user-saved project bookmarks.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "project_bookmarks" do
    belongs_to :project, Red.Projects.Project
    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(bookmark, attrs) do
    bookmark
    |> cast(attrs, [:project_id, :user_id])
    |> validate_required([:project_id, :user_id])
    |> unique_constraint([:project_id, :user_id])
  end
end
