defmodule Red.Messaging.Message do
  use Ecto.Schema
  import Ecto.Changeset
  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "messages" do
    field :content, :string
    field :type, :string, default: "default"
    field :edited_at, :utc_datetime
    field :is_pinned, :boolean, default: false
    field :attachments, :map, default: %{}
    field :link_preview, :map

    belongs_to :user, Red.Accounts.User, type: Ecto.ULID
    belongs_to :channel, Red.Communities.Channel
    belongs_to :parent, Red.Messaging.Message
    has_many :replies, Red.Messaging.Message, foreign_key: :parent_id
    has_many :reactions, Red.Messaging.Reaction

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(message, attrs) do
    message
    |> cast(attrs, [
      :content,
      :user_id,
      :channel_id,
      :parent_id,
      :type,
      :edited_at,
      :is_pinned,
      :attachments,
      :link_preview
    ])
    |> validate_required([:content, :user_id, :channel_id])
  end
end
