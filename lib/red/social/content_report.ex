defmodule Red.Social.ContentReport do
  @moduledoc """
  Moderation reports for posts, users, messages, projects, communities, or files.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @target_types ~w(post user message project community file comment thread listing)
  @statuses ~w(open reviewing resolved dismissed)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "content_reports" do
    field :target_type, :string
    field :target_id, :string
    field :reason, :string
    field :details, :string
    field :status, :string, default: "open"
    field :resolution_notes, :string

    belongs_to :reporter, Red.Accounts.User
    belongs_to :reviewed_by, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def target_types, do: @target_types
  def statuses, do: @statuses

  def changeset(report, attrs) do
    report
    |> cast(attrs, [
      :reporter_id,
      :target_type,
      :target_id,
      :reason,
      :details,
      :status,
      :reviewed_by_id,
      :resolution_notes
    ])
    |> validate_required([:reporter_id, :target_type, :target_id, :reason])
    |> validate_inclusion(:target_type, @target_types)
    |> validate_inclusion(:status, @statuses)
    |> validate_length(:reason, max: 120)
    |> validate_length(:details, max: 2000)
  end
end
