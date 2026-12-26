defmodule Red.Governance.Proposal do
  @moduledoc """
  Off-chain community and platform governance proposals stored in PostgreSQL.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @statuses ~w(open closed archived)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "community_proposals" do
    field :title, :string
    field :description, :string
    field :category, :string, default: "general"
    field :options, {:array, :string}, default: ["Approve", "Reject", "Abstain"]
    field :status, :string, default: "open"
    field :closes_at, :utc_datetime

    belongs_to :server, Red.Communities.Server
    belongs_to :author, Red.Accounts.User
    has_many :votes, Red.Governance.Vote, foreign_key: :proposal_id

    timestamps(type: :utc_datetime)
  end

  def statuses, do: @statuses

  def changeset(proposal, attrs) do
    attrs = normalize_options(attrs)

    proposal
    |> cast(attrs, [
      :server_id,
      :author_id,
      :title,
      :description,
      :category,
      :options,
      :status,
      :closes_at
    ])
    |> validate_required([:author_id, :title, :description, :options])
    |> validate_length(:title, min: 3, max: 140)
    |> validate_inclusion(:status, @statuses)
  end

  defp normalize_options(attrs) when is_map(attrs) do
    raw = Map.get(attrs, "options") || Map.get(attrs, :options)

    if is_binary(raw) do
      parsed =
        raw
        |> String.split(~r/[,;\n]/)
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == ""))
        |> Enum.uniq()
        |> Enum.take(6)

      key = if Map.has_key?(attrs, :options), do: :options, else: "options"
      if length(parsed) >= 2, do: Map.put(attrs, key, parsed), else: attrs
    else
      attrs
    end
  end

  defp normalize_options(attrs), do: attrs
end
