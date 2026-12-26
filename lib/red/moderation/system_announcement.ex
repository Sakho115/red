defmodule Red.Moderation.SystemAnnouncement do
  @moduledoc """
  Platform-wide system announcements published by Zade administrators.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @severities ~w(info warning critical)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "system_announcements" do
    field :title, :string
    field :body, :string
    field :severity, :string, default: "info"
    field :is_active, :boolean, default: true
    field :expires_at, :utc_datetime

    belongs_to :author, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def severities, do: @severities

  def changeset(announcement, attrs) do
    announcement
    |> cast(attrs, [:author_id, :title, :body, :severity, :is_active, :expires_at])
    |> validate_required([:author_id, :title, :body])
    |> validate_inclusion(:severity, @severities)
  end
end
