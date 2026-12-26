defmodule Red.Social.Post do
  @moduledoc """
  Ecto schema for social feed posts, build logs, polls, announcements, and reposts.
  Normal social interactions live in PostgreSQL; IPFS pinning is optional.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @post_types ~w(text image video project build_log poll link_preview announcement)
  @visibilities ~w(public followers private)
  @statuses ~w(draft scheduled published)
  @pin_statuses ~w(not_requested pending pinned unconfigured failed)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "posts" do
    field :body, :string
    field :code_snippet, :string
    field :code_language, :string
    field :github_url, :string
    field :post_type, :string, default: "text"
    field :visibility, :string, default: "public"
    field :media_urls, {:array, :string}, default: []
    field :alt_texts, {:array, :string}, default: []
    field :hashtags, {:array, :string}, default: []
    field :content_warning, :string
    field :link_url, :string
    field :status, :string, default: "published"
    field :scheduled_for, :utc_datetime
    field :is_pinned, :boolean, default: false
    field :poll_options, {:array, :string}, default: []
    field :poll_expires_at, :utc_datetime
    field :likes_count, :integer, default: 0
    field :comments_count, :integer, default: 0
    field :reposts_count, :integer, default: 0
    field :ipfs_cid, :string
    field :ipfs_pin_status, :string, default: "not_requested"
    field :signature_hash, :string
    field :deleted_at, :utc_datetime

    belongs_to :user, Red.Accounts.User
    belongs_to :server, Red.Communities.Server
    belongs_to :channel, Red.Communities.Channel
    belongs_to :project, Red.Projects.Project
    belongs_to :repost_of, Red.Social.Post
    belongs_to :quote_of, Red.Social.Post

    has_many :reactions, Red.Social.PostReaction
    has_many :comments, Red.Social.PostComment
    has_many :bookmarks, Red.Social.PostBookmark
    has_many :poll_votes, Red.Social.PollVote

    timestamps(type: :utc_datetime)
  end

  def post_types, do: @post_types
  def visibilities, do: @visibilities
  def statuses, do: @statuses

  @doc false
  def changeset(post, attrs) do
    post
    |> cast(attrs, [
      :body,
      :code_snippet,
      :code_language,
      :github_url,
      :post_type,
      :visibility,
      :media_urls,
      :alt_texts,
      :hashtags,
      :content_warning,
      :link_url,
      :status,
      :scheduled_for,
      :is_pinned,
      :poll_options,
      :poll_expires_at,
      :user_id,
      :server_id,
      :channel_id,
      :project_id,
      :repost_of_id,
      :quote_of_id,
      :ipfs_cid,
      :ipfs_pin_status,
      :signature_hash
    ])
    |> normalize_poll_options()
    |> validate_required([:body, :user_id])
    |> validate_length(:body, min: 1, max: 5000)
    |> validate_length(:code_language, max: 40)
    |> validate_inclusion(:post_type, @post_types)
    |> validate_inclusion(:visibility, @visibilities)
    |> validate_inclusion(:status, @statuses)
    |> validate_inclusion(:ipfs_pin_status, @pin_statuses)
    |> validate_poll_options()
    |> validate_media_urls()
    |> extract_hashtags()
  end

  defp normalize_poll_options(changeset) do
    case get_change(changeset, :poll_options) do
      nil ->
        changeset

      options when is_list(options) ->
        cleaned =
          options
          |> Enum.map(&String.trim(to_string(&1)))
          |> Enum.reject(&(&1 == ""))
          |> Enum.uniq()
          |> Enum.take(6)

        put_change(changeset, :poll_options, cleaned)

      _ ->
        changeset
    end
  end

  defp validate_poll_options(changeset) do
    if get_field(changeset, :post_type) == "poll" do
      options = get_field(changeset, :poll_options) || []

      if length(options) < 2 do
        add_error(changeset, :poll_options, "must include at least 2 poll options")
      else
        changeset
      end
    else
      changeset
    end
  end

  defp validate_media_urls(changeset) do
    validate_change(changeset, :media_urls, fn :media_urls, urls ->
      valid? =
        Enum.all?(urls, fn url ->
          is_binary(url) and
            (String.starts_with?(url, "/") or String.starts_with?(url, "https://") or
               String.starts_with?(url, "http://"))
        end)

      if valid?, do: [], else: [media_urls: "contain an unsupported media URL scheme"]
    end)
  end

  defp extract_hashtags(changeset) do
    case get_field(changeset, :body) do
      body when is_binary(body) ->
        extracted =
          Regex.scan(~r/#([a-zA-Z0-9_]{2,30})/, body)
          |> Enum.map(fn [_, tag] -> String.downcase(tag) end)

        existing = get_field(changeset, :hashtags) || []
        merged = (existing ++ extracted) |> Enum.map(&String.downcase/1) |> Enum.uniq()
        put_change(changeset, :hashtags, merged)

      _ ->
        changeset
    end
  end
end
