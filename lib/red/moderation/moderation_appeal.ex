defmodule Red.Moderation.ModerationAppeal do
  @moduledoc """
  Tracks moderation appeals submitted by users for human moderator review.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @statuses ~w(open approved declined)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "moderation_appeals" do
    field :subject, :string
    field :message, :string
    field :status, :string, default: "open"
    field :reviewer_notes, :string

    belongs_to :user, Red.Accounts.User
    belongs_to :report, Red.Social.ContentReport
    belongs_to :reviewed_by, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def statuses, do: @statuses

  def changeset(appeal, attrs) do
    appeal
    |> cast(attrs, [
      :user_id,
      :report_id,
      :subject,
      :message,
      :status,
      :reviewer_notes,
      :reviewed_by_id
    ])
    |> validate_required([:user_id, :subject, :message])
    |> validate_length(:subject, min: 3, max: 140)
    |> validate_inclusion(:status, @statuses)
  end
end
