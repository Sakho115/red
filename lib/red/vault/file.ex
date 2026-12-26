defmodule Red.Vault.File do
  @moduledoc """
  Ecto schema for uploaded files with optional public IPFS pinning metadata.
  Private files are never publicly pinned to IPFS.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @visibilities ~w(private project public)
  @pin_statuses ~w(not_requested pending pinned unconfigured failed)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "files" do
    field :filename, :string
    field :storage_path, :string
    field :mime_type, :string
    field :size, :integer
    field :cid, :string
    field :sha256, :string
    field :visibility, :string, default: "private"
    field :ipfs_pin_status, :string, default: "not_requested"
    field :pin_error, :string
    field :metadata, :map, default: %{}

    belongs_to :project, Red.Projects.Project
    belongs_to :server, Red.Communities.Server
    belongs_to :channel, Red.Communities.Channel
    belongs_to :uploader, Red.Accounts.User

    has_many :versions, Red.Vault.FileVersion

    timestamps(type: :utc_datetime)
  end

  def visibilities, do: @visibilities

  @doc false
  def changeset(file, attrs) do
    file
    |> cast(attrs, [
      :filename,
      :storage_path,
      :mime_type,
      :size,
      :project_id,
      :uploader_id,
      :server_id,
      :channel_id,
      :cid,
      :sha256,
      :visibility,
      :ipfs_pin_status,
      :pin_error,
      :metadata
    ])
    |> validate_required([:filename, :storage_path, :mime_type, :size, :uploader_id])
    |> validate_number(:size, greater_than: 0)
    |> validate_inclusion(:visibility, @visibilities)
    |> validate_inclusion(:ipfs_pin_status, @pin_statuses)
  end
end
