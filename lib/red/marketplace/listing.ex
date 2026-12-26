defmodule Red.Marketplace.Listing do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "listings" do
    field :title, :string
    field :description, :string
    field :price_or_exchange, :string
    field :status, :string, default: "open"
    field :category, :string, default: "tool"
    field :tags, {:array, :string}, default: []
    field :expires_at, :utc_datetime
    field :external_url, :string
    field :location, :string
    field :is_open_source, :boolean, default: true
    belongs_to :project, Red.Projects.Project
    belongs_to :seller, Red.Accounts.User

    timestamps(type: :utc_datetime)
  end

  @categories ~w(hackathon open_source internship collaboration recruitment community_event announcement tool template)

  def categories, do: @categories

  @doc false
  def changeset(listing, attrs) do
    attrs = normalize_tags(attrs)

    listing
    |> cast(attrs, [
      :title,
      :description,
      :price_or_exchange,
      :status,
      :category,
      :tags,
      :expires_at,
      :external_url,
      :location,
      :is_open_source,
      :project_id,
      :seller_id
    ])
    |> validate_required([:title, :description, :price_or_exchange, :status])
    |> validate_inclusion(:category, @categories)
  end

  defp normalize_tags(attrs) when is_map(attrs) do
    case Map.get(attrs, "tags") || Map.get(attrs, :tags) do
      val when is_binary(val) ->
        list =
          val
          |> String.split(",")
          |> Enum.map(&String.trim/1)
          |> Enum.reject(&(&1 == ""))
          |> Enum.uniq()

        Map.put(attrs, if(Map.has_key?(attrs, :tags), do: :tags, else: "tags"), list)

      _ ->
        attrs
    end
  end

  defp normalize_tags(attrs), do: attrs
end
