defmodule Red.Zade.AuditEvent do
  @moduledoc """
  Persistent Ecto schema backing `Red.Zade.AuditVault` and `Red.Sentinel.ThreatLog`.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "audit_events" do
    field :actor, :string
    field :action, :string
    field :target, :string
    field :payload, :map, default: %{}
    field :outcome, :string, default: "success"

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(event, attrs) do
    event
    |> cast(attrs, [:actor, :action, :target, :payload, :outcome])
    |> validate_required([:actor, :action, :target, :outcome])
    |> validate_inclusion(:outcome, ["success", "failed", "partial"])
  end
end
