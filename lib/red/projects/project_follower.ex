defmodule Red.Projects.ProjectFollower do
  @moduledoc """
  Tracks users following a project workspace for updates.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "project_followers" do
    belongs_to :project, Red.Projects.Project
    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(follower, attrs) do
    follower
    |> cast(attrs, [:project_id, :user_id])
    |> validate_required([:project_id, :user_id])
    |> unique_constraint([:project_id, :user_id])
  end
end
