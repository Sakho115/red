defmodule Red.Notifications.Notification do
  @moduledoc """
  Unified notification record stored in PostgreSQL and streamed over PubSub.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "notifications" do
    field :title, :string
    field :body, :string
    field :type, :string
    field :read_at, :utc_datetime
    field :dedup_key, :string
    field :link, :string
    field :metadata, :map, default: %{}

    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def changeset(notification, attrs) do
    notification
    |> cast(attrs, [:user_id, :title, :body, :type, :read_at, :dedup_key, :link, :metadata])
    |> validate_required([:user_id, :title, :type])
    |> validate_safe_link()
  end

  defp validate_safe_link(changeset) do
    validate_change(changeset, :link, fn :link, value ->
      if is_nil(value) or value == "" or String.starts_with?(value, "/") do
        []
      else
        [link: "must be an internal application path"]
      end
    end)
  end
end
