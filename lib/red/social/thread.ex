defmodule Red.Social.Thread do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "threads" do
    field :category, :string
    field :title, :string
    field :content, :string
    field :type, :string, default: "discussion"
    field :tags, {:array, :string}, default: []
    field :code_snippet, :string
    field :code_language, :string
    field :upvotes_count, :integer, default: 0
    field :accepted_comment_id, :binary_id
    belongs_to :author, Red.Accounts.User
    belongs_to :project, Red.Projects.Project
    belongs_to :server, Red.Communities.Server
    belongs_to :channel, Red.Communities.Channel

    has_many :comments, Red.Social.Comment

    timestamps(type: :utc_datetime)
  end

  @types ~w(question discussion tutorial article)

  def types, do: @types

  @doc false
  def changeset(thread, attrs) do
    attrs = normalize_tags(attrs)

    thread
    |> cast(attrs, [
      :category,
      :title,
      :content,
      :project_id,
      :author_id,
      :server_id,
      :channel_id,
      :type,
      :tags,
      :code_snippet,
      :code_language,
      :upvotes_count,
      :accepted_comment_id
    ])
    |> validate_required([:category, :title, :content, :author_id])
    |> validate_inclusion(:type, @types)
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
