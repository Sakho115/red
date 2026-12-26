defmodule Red.Social.Timeline do
  @moduledoc """
  The Timeline context.
  """

  import Ecto.Query, warn: false
  alias Red.Repo

  alias Red.Social.Post
  alias Red.Social.Activity

  # Activities

  @doc """
  Logs a new activity.
  """
  def log_activity(attrs) do
    %Activity{}
    |> Activity.changeset(attrs)
    |> Repo.insert()
    |> case do
      {:ok, activity} ->
        # Broadcast to server-specific timeline
        if activity.server_id do
          Phoenix.PubSub.broadcast(
            Red.PubSub,
            "timeline:server:#{activity.server_id}",
            {:activity_created, activity}
          )
        end

        {:ok, activity}

      error ->
        error
    end
  end

  @doc """
  Lists recent activities for a server.
  """
  def list_activities(server_id) do
    from(a in Activity,
      where: a.server_id == ^server_id,
      order_by: [desc: a.inserted_at],
      preload: [:user, :project],
      limit: 50
    )
    |> Repo.all()
  end

  @doc """
  Returns the list of posts.

  ## Examples

      iex> list_posts()
      [%Post{}, ...]

  """
  def list_posts(opts \\ []) do
    limit = Keyword.get(opts, :limit, 100)
    offset = Keyword.get(opts, :offset, 0)

    cache_key = "timeline_global_#{limit}_#{offset}"

    Red.Cache.get_or_fetch(cache_key, 60, fn ->
      from(p in Post,
        where: is_nil(p.deleted_at),
        order_by: [desc: p.inserted_at],
        preload: [:user],
        limit: ^limit,
        offset: ^offset
      )
      |> Repo.all()
    end)
  end

  @doc """
  Returns the list of posts for a specific channel.
  """
  def list_posts_by_channel(channel_id) do
    from(p in Post,
      where: p.channel_id == ^channel_id and is_nil(p.deleted_at),
      order_by: [desc: p.inserted_at],
      preload: [:user]
    )
    |> Repo.all()
  end

  @doc """
  Returns the list of posts for the user's feed, ordered by newest first.
  Accepts optional `:limit` and `:offset` for pagination.
  """
  def list_feed_posts(user_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 100)
    offset = Keyword.get(opts, :offset, 0)

    from(p in Post,
      where:
        is_nil(p.deleted_at) and
          (p.user_id == ^user_id or
             p.user_id in subquery(
               from(f in Red.Social.Follow,
                 where: f.follower_id == ^user_id,
                 select: f.following_id
               )
             )),
      order_by: [desc: p.inserted_at],
      limit: ^limit,
      offset: ^offset,
      preload: [:user]
    )
    |> Repo.all()
  end

  @doc """
  Gets a single post.

  Raises `Ecto.NoResultsError` if the Post does not exist.

  ## Examples

      iex> get_post!(123)
      %Post{}

      iex> get_post!(456)
      ** (Ecto.NoResultsError)

  """
  def get_post!(id) do
    from(p in Post, where: p.id == ^id and is_nil(p.deleted_at))
    |> Repo.one!()
  end

  def subscribe do
    Phoenix.PubSub.subscribe(Red.PubSub, "posts")
  end

  defp broadcast({:ok, post}, event) do
    preloaded = Repo.preload(post, :user)
    Phoenix.PubSub.broadcast(Red.PubSub, "posts", {event, preloaded})
    {:ok, post}
  end

  defp broadcast({:error, _reason} = error, _event), do: error

  @doc """
  Creates a post.

  ## Examples

      iex> create_post(%{field: value})
      {:ok, %Post{}}

      iex> create_post(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_post(attrs) do
    result =
      %Post{}
      |> Post.changeset(attrs)
      |> Repo.insert()
      |> broadcast(:post_created)

    if match?({:ok, _}, result) do
      Red.Cache.invalidate_prefix("timeline_global_")
      :telemetry.execute([:red, :timeline, :post_created], %{count: 1})
    end

    result
  end

  @doc """
  Updates a post.

  ## Examples

      iex> update_post(post, %{field: new_value})
      {:ok, %Post{}}

      iex> update_post(post, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_post(%Post{} = post, attrs) do
    result =
      post
      |> Post.changeset(attrs)
      |> Repo.update()
      |> broadcast(:post_updated)

    if match?({:ok, _}, result) do
      Red.Cache.invalidate_prefix("timeline_global_")
    end

    result
  end

  @doc """
  Deletes a post.

  ## Examples

      iex> delete_post(post)
      {:ok, %Post{}}

      iex> delete_post(post)
      {:error, %Ecto.Changeset{}}

  """
  def delete_post(%Post{} = post) do
    result =
      post
      |> Ecto.Changeset.change(%{deleted_at: DateTime.truncate(DateTime.utc_now(), :second)})
      |> Repo.update()

    case result do
      {:ok, updated_post} ->
        broadcast({:ok, updated_post}, :post_deleted)
        Red.Cache.invalidate_prefix("timeline_global_")
        :telemetry.execute([:red, :timeline, :post_deleted], %{count: 1})
        {:ok, updated_post}

      error ->
        error
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking post changes.

  ## Examples

      iex> change_post(post)
      %Ecto.Changeset{data: %Post{}}

  """
  def change_post(%Post{} = post, attrs \\ %{}) do
    Post.changeset(post, attrs)
  end

  @doc """
  Performs a full-text search on posts using safe PostgreSQL `websearch_to_tsquery`.
  """
  def search_posts(query) when is_binary(query) and query != "" do
    trimmed = String.trim(query)

    if trimmed == "" do
      list_posts()
    else
      from(p in Post,
        where:
          is_nil(p.deleted_at) and p.status == "published" and
            fragment(
              "to_tsvector('english', coalesce(body, '')) @@ websearch_to_tsquery('english', ?)",
              ^trimmed
            ),
        order_by: [
          desc:
            fragment(
              "ts_rank(to_tsvector('english', coalesce(body, '')), websearch_to_tsquery('english', ?))",
              ^trimmed
            )
        ],
        preload: [:user]
      )
      |> Repo.all()
    end
  end

  def search_posts(_empty_query), do: list_posts()

  @doc """
  Lists posts for the home feed tabs (`:for_you`, `:following`, `:latest`,
  `:trending`, `:build_logs`) with cursor pagination and block/mute filtering.
  """
  def list_tab_feed(user_id, tab, opts \\ []) do
    limit = Keyword.get(opts, :limit, 20)
    cursor = Keyword.get(opts, :cursor)

    blocked_ids =
      from(b in Red.Social.UserBlock,
        where: b.blocker_id == ^user_id or b.blocked_id == ^user_id,
        select: {b.blocker_id, b.blocked_id}
      )
      |> Repo.all()
      |> Enum.map(fn {blocker_id, blocked_id} ->
        if blocker_id == user_id, do: blocked_id, else: blocker_id
      end)

    muted_ids =
      from(m in Red.Social.UserMute, where: m.muter_id == ^user_id, select: m.muted_id)
      |> Repo.all()

    excluded_ids = Enum.uniq(blocked_ids ++ muted_ids)

    base =
      from(p in Post,
        where: is_nil(p.deleted_at) and p.status == "published" and p.visibility != "private",
        preload: [:user, :project],
        limit: ^limit
      )

    base =
      if excluded_ids != [] do
        from(p in base, where: p.user_id not in ^excluded_ids)
      else
        base
      end

    base =
      if is_binary(cursor) and cursor != "" do
        from(p in base, where: p.id < ^cursor)
      else
        base
      end

    query =
      case tab do
        :following ->
          following_subquery =
            from(f in Red.Social.Follow,
              where: f.follower_id == ^user_id,
              select: f.following_id
            )

          from(p in base,
            where: p.user_id == ^user_id or p.user_id in subquery(following_subquery),
            order_by: [desc: p.inserted_at, desc: p.id]
          )

        :build_logs ->
          from(p in base,
            where: p.post_type == "build_log",
            order_by: [desc: p.inserted_at, desc: p.id]
          )

        :trending ->
          from(p in base,
            order_by: [
              desc:
                fragment(
                  "(? + (? * 2) + ?)",
                  p.likes_count,
                  p.comments_count,
                  p.reposts_count
                ),
              desc: p.inserted_at
            ]
          )

        _ ->
          from(p in base, order_by: [desc: p.inserted_at, desc: p.id])
      end

    posts = Repo.all(query)

    if tab == :for_you do
      user_interests =
        case Repo.get(Red.Accounts.User, user_id) do
          %{interests: interests} when is_list(interests) -> interests
          _ -> []
        end

      now = DateTime.utc_now()

      posts
      |> Enum.map(fn post ->
        age_hours = max(DateTime.diff(now, post.inserted_at, :hour), 0)
        Map.put(post, :age_hours, age_hours)
      end)
      |> Red.Oracle.rank_posts(%{interests: user_interests})
    else
      posts
    end
  end

  @doc """
  Lists posts authored by a given user (with optional `post_type` filter).
  """
  def list_user_posts(user_id, opts \\ []) do
    post_type = Keyword.get(opts, :post_type)
    limit = Keyword.get(opts, :limit, 30)

    query =
      from(p in Post,
        where: p.user_id == ^user_id and is_nil(p.deleted_at) and p.status == "published",
        order_by: [desc: p.inserted_at],
        preload: [:user],
        limit: ^limit
      )

    query =
      if post_type do
        from(p in query, where: p.post_type == ^post_type)
      else
        query
      end

    Repo.all(query)
  end

  @doc """
  Toggles a reaction (`like`, `celebrate`, `insightful`, `rocket`) on a post and keeps `likes_count` updated.
  """
  def toggle_reaction(post_id, user_id, kind \\ "like") do
    alias Red.Social.PostReaction

    case Repo.get_by(PostReaction, post_id: post_id, user_id: user_id, kind: kind) do
      nil ->
        Repo.transaction(fn ->
          {:ok, reaction} =
            %PostReaction{}
            |> PostReaction.changeset(%{post_id: post_id, user_id: user_id, kind: kind})
            |> Repo.insert()

          if kind == "like" do
            from(p in Post, where: p.id == ^post_id) |> Repo.update_all(inc: [likes_count: 1])
          end

          {:added, reaction}
        end)

      existing ->
        Repo.transaction(fn ->
          {:ok, _} = Repo.delete(existing)

          if kind == "like" do
            from(p in Post, where: p.id == ^post_id and p.likes_count > 0)
            |> Repo.update_all(inc: [likes_count: -1])
          end

          {:removed, existing}
        end)
    end
  end

  @doc """
  Toggles a bookmark for a post.
  """
  def toggle_bookmark(post_id, user_id) do
    alias Red.Social.PostBookmark

    case Repo.get_by(PostBookmark, post_id: post_id, user_id: user_id) do
      nil ->
        %PostBookmark{}
        |> PostBookmark.changeset(%{post_id: post_id, user_id: user_id})
        |> Repo.insert()
        |> case do
          {:ok, b} -> {:ok, :bookmarked, b}
          err -> err
        end

      existing ->
        case Repo.delete(existing) do
          {:ok, _} -> {:ok, :removed, existing}
          err -> err
        end
    end
  end

  @doc """
  Creates a comment on a post and increments `comments_count`.
  """
  def create_post_comment(attrs) do
    alias Red.Social.PostComment

    Repo.transaction(fn ->
      case %PostComment{} |> PostComment.changeset(attrs) |> Repo.insert() do
        {:ok, comment} ->
          from(p in Post, where: p.id == ^comment.post_id)
          |> Repo.update_all(inc: [comments_count: 1])

          Repo.preload(comment, :user)

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  @doc """
  Lists top hashtags from recent published posts.
  """
  def trending_hashtags(limit \\ 8) do
    from(p in Post,
      where: is_nil(p.deleted_at) and p.status == "published" and p.visibility == "public",
      select: p.hashtags,
      order_by: [desc: p.inserted_at],
      limit: 200
    )
    |> Repo.all()
    |> List.flatten()
    |> Enum.frequencies()
    |> Enum.sort_by(fn {_tag, count} -> count end, :desc)
    |> Enum.take(limit)
  end

  @doc """
  Creates a moderation report.
  """
  def create_report(attrs) do
    %Red.Social.ContentReport{}
    |> Red.Social.ContentReport.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Lists open content reports for the admin moderation queue.
  """
  def list_reports(status \\ "open") do
    from(r in Red.Social.ContentReport,
      where: r.status == ^status,
      order_by: [desc: r.inserted_at],
      preload: [:reporter]
    )
    |> Repo.all()
  end

  @doc """
  Resolves or dismisses a content report.
  """
  def resolve_report(report_id, reviewer_id, status, notes \\ nil) do
    case Repo.get(Red.Social.ContentReport, report_id) do
      nil ->
        {:error, :not_found}

      report ->
        report
        |> Red.Social.ContentReport.changeset(%{
          status: status,
          reviewed_by_id: reviewer_id,
          resolution_notes: notes
        })
        |> Repo.update()
    end
  end

  @doc """
  Returns total count of published, non-deleted posts.
  """
  def count_posts do
    from(p in Post, where: is_nil(p.deleted_at) and p.status == "published")
    |> Repo.aggregate(:count)
  end

  @doc """
  Counts published, non-deleted posts authored by `user_id`.
  """
  def count_user_published_posts(user_id) do
    from(p in Post,
      where: p.user_id == ^user_id and is_nil(p.deleted_at) and p.status == "published"
    )
    |> Repo.aggregate(:count)
  end

  @doc """
  Lists recent activities authored by a user for their public activity tab.
  """
  def list_user_activities(user_id, limit \\ 20) do
    from(a in Activity,
      where: a.user_id == ^user_id,
      order_by: [desc: a.inserted_at],
      preload: [:project],
      limit: ^limit
    )
    |> Repo.all()
  end

  @doc """
  Enqueues an IPFS pin job for a **public** post if IPFS is configured.
  """
  def request_post_ipfs_pin(%Post{visibility: "private"}), do: {:error, :private_post_not_pinned}

  def request_post_ipfs_pin(%Post{} = post) do
    case Red.Ghost.ipfs_status() do
      %{configured?: false} ->
        update_post(post, %{ipfs_pin_status: "unconfigured"})
        {:error, :ipfs_not_configured}

      %{configured?: true} ->
        {:ok, _} = update_post(post, %{ipfs_pin_status: "pending"})

        %{"target" => "post", "id" => post.id}
        |> Red.Workers.IpfsPinWorker.new()
        |> Oban.insert()
    end
  end
end
