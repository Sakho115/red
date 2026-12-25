defmodule Red.Events.Hackathon do
  @moduledoc """
  Ecto schema for hackathons, workshops, community events, and project launches.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @event_types ~w(hackathon workshop community launch)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "hackathons" do
    field :title, :string
    field :event_type, :string, default: "hackathon"
    field :description, :string
    field :location, :string
    field :is_online, :boolean, default: true
    field :registration_url, :string
    field :start_date, :utc_datetime
    field :end_date, :utc_datetime

    belongs_to :project, Red.Projects.Project
    belongs_to :server, Red.Communities.Server
    belongs_to :channel, Red.Communities.Channel
    belongs_to :organizer, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def event_types, do: @event_types

  @doc false
  def changeset(hackathon, attrs) do
    hackathon
    |> cast(attrs, [
      :title,
      :event_type,
      :description,
      :location,
      :is_online,
      :registration_url,
      :start_date,
      :end_date,
      :project_id,
      :server_id,
      :channel_id,
      :organizer_id
    ])
    |> validate_required([:title, :start_date, :end_date])
    |> validate_inclusion(:event_type, @event_types)
  end
end
