defmodule Red.Communities.Channel do
  @moduledoc """
  Schema representing community channels (chat, announcements, forums, projects)
  as well as direct and group message channels (`type: :dm`).
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "channels" do
    field :name, :string
    field :topic, :string

    field :type, Ecto.Enum,
      values: [
        :general_chat,
        :announcement,
        :project,
        :posts,
        :threads,
        :forum,
        :files,
        :hackathons,
        :listings,
        :dm
      ],
      default: :general_chat

    field :position, :integer, default: 0
    field :dm_kind, :string
    field :request_status, :string, default: "accepted"

    belongs_to :server, Red.Communities.Server
    belongs_to :category, Red.Communities.Category
    belongs_to :initiator, Red.Accounts.User
    belongs_to :project_resource, Red.Projects.Project, foreign_key: :project_id

    has_many :messages, Red.Messaging.Message
    has_many :memberships, Red.Communities.ChannelMember
    has_many :members, through: [:memberships, :user]

    timestamps(type: :utc_datetime)
  end

  def changeset(channel, attrs) do
    channel
    |> cast(attrs, [
      :name,
      :type,
      :position,
      :server_id,
      :category_id,
      :project_id,
      :topic,
      :dm_kind,
      :request_status,
      :initiator_id
    ])
    |> validate_required([:type])
    |> validate_inclusion(:request_status, ~w(accepted pending declined))
    |> validate_server_id_based_on_type()
  end

  defp validate_server_id_based_on_type(changeset) do
    case get_field(changeset, :type) do
      :dm -> changeset
      _ -> validate_required(changeset, [:name, :server_id])
    end
  end
end
