defmodule Red.Social.Timeline do
  @moduledoc """
  The Timeline context managing social posts, feeds, comments, reactions,
  polls, reposts, drafts, scheduled publishing, bookmarks, hiding, and reporting.
  """

  import Ecto.Query, warn: false

  alias Red.Accounts.User
  alias Red.Communities.{Server, ServerMember}
  alias Red.Notifications
  alias Red.Repo
  alias Red.Social

  alias Red.Social.{
    Activity,
    ContentReport,
    Follow,
    HiddenPost,
    PollVote,
    Post,
    PostBookmark,
    PostComment,
    PostReaction,
    UserBlock,
    UserMute
  }

  @max_comment_depth 3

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

  # Posts

  @doc """
  Returns the list of published posts.
  """
  def list_posts(opts \\ []) do
    limit = Keyword.get(opts, :limit, 100)
    offset = Keyword.get(opts, :offset, 0)

    cache_key = "timeline_global_#{limit}_#{offset}"

    Red.Cache.get_or_fetch(cache_key, 60, fn ->
      from(p in Post,
        where: is_nil(p.deleted_at) and p.status == "published",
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
      where: p.channel_id == ^channel_id and is_nil(p.deleted_at) and p.status == "published",
      order_by: [desc: p.inserted_at],
      preload: [:user]
    )
    |> Repo.all()
  end

  @doc """
  Returns the list of posts for the user's following feed, ordered newest first.
  """
  def list_feed_posts(user_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 100)
    offset = Keyword.get(opts, :offset, 0)

    from(p in Post,
      where:
        is_nil(p.deleted_at) and
          p.status == "published" and
          (p.user_id == ^user_id or
             p.user_id in subquery(
               from(f in Follow,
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
  Gets a single post. Raises `Ecto.NoResultsError` if deleted or missing.
  """
  def get_post!(id) do
    from(p in Post, where: p.id == ^id and is_nil(p.deleted_at))
    |> Repo.one!()
  end

  @doc """
  Loads a post for `viewer_id` enforcing deleted status, draft/schedule ownership,
  visibility (`public`, `followers`, `private`), and block lists.
  """
  def get_post_for_viewer(post_id, viewer_id) do
    post =
      from(p in Post,
        where: p.id == ^post_id and is_nil(p.deleted_at),
        preload: [:user, :project, [repost_of: :user], [quote_of: :user], :poll_votes]
      )
      |> Repo.one()

    cond do
      is_nil(post) ->
        {:error, :not_found}

      viewer_id == post.user_id ->
        {:ok, post}

      post.status != "published" ->
        {:error, :forbidden}

      is_binary(viewer_id) and Social.blocked_between?(viewer_id, post.user_id) ->
        {:error, :forbidden}

      post.visibility == "private" ->
        {:error, :forbidden}

      post.visibility == "followers" and
          not (is_binary(viewer_id) and Social.following?(viewer_id, post.user_id)) ->
        {:error, :forbidden}

      true ->
        {:ok, post}
    end
  end

  def subscribe do
    Phoenix.PubSub.subscribe(Red.PubSub, "posts")
  end

  def subscribe_post(post_id) do
    Phoenix.PubSub.subscribe(Red.PubSub, "post:#{post_id}")
  end

  defp broadcast({:ok, post}, event) do
    if Process.whereis(Red.PubSub) do
      preloaded = Repo.preload(post, [:user, :project, [repost_of: :user], [quote_of: :user]])
      Phoenix.PubSub.broadcast(Red.PubSub, "posts", {event, preloaded})
      Phoenix.PubSub.broadcast(Red.PubSub, "post:#{post.id}", {event, preloaded})
    end

    {:ok, post}
  end

  defp broadcast({:error, _reason} = error, _event), do: error

  @doc """
  Creates a post (`published`, `draft`, or `scheduled`).
  Only published posts broadcast immediately or trigger mention/repost notifications.
  """
  def create_post(attrs) do
    case %Post{} |> Post.changeset(attrs) |> Repo.insert() do
      {:ok, %Post{status: "published"} = post} ->
        handle_post_published(post)
        {:ok, post}

      {:ok, %Post{status: "scheduled", scheduled_for: %DateTime{} = at} = post} ->
        %{"post_id" => post.id}
        |> Red.Workers.ScheduledPostWorker.new(scheduled_at: at)
        |> Oban.insert()

        {:ok, post}

      {:ok, %Post{} = draft} ->
        {:ok, draft}

      error ->
        error
    end
  end

  @doc """
  Publishes a previously saved draft or scheduled post (enforcing authorship for drafts).
  """
  def publish_draft_post(%Post{user_id: user_id} = post, user_id) do
    publish_scheduled_post(post)
  end

  def publish_draft_post(%Post{}, _other_user_id), do: {:error, :unauthorized}

  @doc false
  def publish_scheduled_post(%Post{} = post) do
    case post
         |> Ecto.Changeset.change(%{status: "published"})
         |> Repo.update() do
      {:ok, published} ->
        handle_post_published(published)
        :ok

      error ->
        error
    end
  end

  defp handle_post_published(%Post{} = post) do
    increment_origin_repost_count(post)
    broadcast({:ok, post}, :post_created)
    Red.Cache.invalidate_prefix("timeline_global_")
    :telemetry.execute([:red, :timeline, :post_created], %{count: 1})
    notify_mentions(post.body, post.user_id, post.id, "/posts/#{post.id}")
    notify_repost_origin(post)
  end

  defp increment_origin_repost_count(%Post{repost_of_id: id}) when is_binary(id) do
    from(p in Post, where: p.id == ^id) |> Repo.update_all(inc: [reposts_count: 1])
  end

  defp increment_origin_repost_count(%Post{quote_of_id: id}) when is_binary(id) do
    from(p in Post, where: p.id == ^id) |> Repo.update_all(inc: [reposts_count: 1])
  end

  defp increment_origin_repost_count(_post), do: :ok

  defp notify_repost_origin(%Post{repost_of_id: target_id} = post) when is_binary(target_id) do
    notify_repost_event(target_id, post, :repost, "reposted your post")
  end

  defp notify_repost_origin(%Post{quote_of_id: target_id} = post) when is_binary(target_id) do
    notify_repost_event(target_id, post, :quote, "quoted your post")
  end

  defp notify_repost_origin(_), do: :ok

  defp notify_repost_event(target_id, post, event_type, phrase) do
    with %Post{} = origin <- Repo.get(Post, target_id),
         %User{} = actor <- Repo.get(User, post.user_id) do
      Notifications.notify_for_event(origin.user_id, event_type, %{
        actor_id: actor.id,
        title: "@#{actor.username} #{phrase}",
        body: String.slice(post.body || "", 0, 120),
        link: "/posts/#{post.id}",
        dedup_key: "#{event_type}:#{origin.id}:#{actor.id}"
      })
    else
      _ -> :ok
    end
  end

  @doc """
  Updates a post without additional actor checks (preserved for internal/fixture use).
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
  Author-authorized post edit. Rejects non-authors with `{:error, :unauthorized}`.
  """
  def update_post_authorized(%Post{user_id: user_id} = post, user_id, attrs) do
    update_post(post, attrs)
  end

  def update_post_authorized(%Post{}, _other_user_id, _attrs), do: {:error, :unauthorized}

  @doc """
  Soft-deletes a post (preserved for context/fixture compatibility).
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
  Author- or moderator-authorized soft deletion.
  """
  def delete_post_authorized(%Post{user_id: user_id} = post, %User{id: user_id}) do
    delete_post(post)
  end

  def delete_post_authorized(%Post{} = post, %User{role: role})
      when role in ["admin", "moderator"] do
    delete_post(post)
  end

  def delete_post_authorized(%Post{user_id: user_id} = post, user_id) when is_binary(user_id) do
    delete_post(post)
  end

  def delete_post_authorized(%Post{}, _actor), do: {:error, :unauthorized}

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking post changes.
  """
  def change_post(%Post{} = post, attrs \\ %{}) do
    Post.changeset(post, attrs)
  end

  @doc """
  Lists draft and scheduled posts belonging to `user_id`.
  """
  def list_user_drafts(user_id) do
    from(p in Post,
      where:
        p.user_id == ^user_id and is_nil(p.deleted_at) and p.status in ["draft", "scheduled"],
      order_by: [desc: p.updated_at, desc: p.id],
      preload: [:user, :project]
    )
    |> Repo.all()
  end

  @doc """
  Performs a full-text search on published public posts.
  """
  def search_posts(query) when is_binary(query) and query != "" do
    trimmed = String.trim(query)

    if trimmed == "" do
      list_posts()
    else
      from(p in Post,
        where:
          is_nil(p.deleted_at) and p.status == "published" and p.visibility == "public" and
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
  `:trending`, `:build_logs`, `:interests`, `:communities`, `:projects`)
  with cursor pagination, visibility enforcement, block/mute/hidden filtering,
  and eager preloading.
  """
  def list_tab_feed(user_id, tab, opts \\ []) do
    limit = Keyword.get(opts, :limit, 20)
    cursor = Keyword.get(opts, :cursor)
    tag_filter = Keyword.get(opts, :tag)

    blocked_ids =
      from(b in UserBlock,
        where: b.blocker_id == ^user_id or b.blocked_id == ^user_id,
        select: {b.blocker_id, b.blocked_id}
      )
      |> Repo.all()
      |> Enum.map(fn {blocker_id, blocked_id} ->
        if blocker_id == user_id, do: blocked_id, else: blocker_id
      end)

    muted_ids =
      from(m in UserMute, where: m.muter_id == ^user_id, select: m.muted_id)
      |> Repo.all()

    hidden_post_ids =
      from(h in HiddenPost, where: h.user_id == ^user_id, select: h.post_id)
      |> Repo.all()

    excluded_user_ids = Enum.uniq(blocked_ids ++ muted_ids)

    following_subquery =
      from(f in Follow,
        where: f.follower_id == ^user_id,
        select: f.following_id
      )

    base =
      from(p in Post,
        where:
          is_nil(p.deleted_at) and
            p.status == "published" and
            (p.visibility == "public" or
               p.user_id == ^user_id or
               (p.visibility == "followers" and p.user_id in subquery(following_subquery))),
        preload: [:user, :project, [repost_of: :user], [quote_of: :user], :poll_votes],
        limit: ^limit
      )

    base =
      if excluded_user_ids != [] do
        from(p in base, where: p.user_id not in ^excluded_user_ids)
      else
        base
      end

    base =
      if hidden_post_ids != [] do
        from(p in base, where: p.id not in ^hidden_post_ids)
      else
        base
      end

    base =
      if is_binary(cursor) and cursor != "" do
        from(p in base, where: p.id < ^cursor)
      else
        base
      end

    base =
      if is_binary(tag_filter) and tag_filter != "" do
        normalized_tag = tag_filter |> String.trim_leading("#") |> String.downcase()
        from(p in base, where: fragment("? = ANY(?)", ^normalized_tag, p.hashtags))
      else
        base
      end

    user_record = Repo.get(User, user_id)

    query = build_tab_query(base, tab, user_id, following_subquery, user_record)
    posts = Repo.all(query)

    if tab == :for_you do
      user_interests =
        case user_record do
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

  defp build_tab_query(base, :following, user_id, following_subquery, _user) do
    from(p in base,
      where: p.user_id == ^user_id or p.user_id in subquery(following_subquery),
      order_by: [desc: p.inserted_at, desc: p.id]
    )
  end

  defp build_tab_query(base, :build_logs, _user_id, _following_subquery, _user) do
    from(p in base,
      where: p.post_type == "build_log",
      order_by: [desc: p.inserted_at, desc: p.id]
    )
  end

  defp build_tab_query(base, :projects, _user_id, _following_subquery, _user) do
    from(p in base,
      where: not is_nil(p.project_id) or p.post_type == "project",
      order_by: [desc: p.inserted_at, desc: p.id]
    )
  end

  defp build_tab_query(base, :communities, user_id, _following_subquery, _user) do
    joined_server_ids =
      from(sm in ServerMember, where: sm.user_id == ^user_id, select: sm.server_id)

    public_server_ids =
      from(s in Server, where: s.visibility == "public", select: s.id)

    from(p in base,
      where:
        not is_nil(p.server_id) and
          (p.server_id in subquery(joined_server_ids) or
             p.server_id in subquery(public_server_ids)),
      order_by: [desc: p.inserted_at, desc: p.id]
    )
  end

  defp build_tab_query(base, :interests, _user_id, _following_subquery, user_record) do
    tags =
      case user_record do
        %User{interests: interests, skills: skills} ->
          ((interests || []) ++ (skills || []))
          |> Enum.map(&(&1 |> to_string() |> String.trim() |> String.downcase()))
          |> Enum.reject(&(&1 == ""))
          |> Enum.uniq()

        _ ->
          []
      end

    if tags == [] do
      from(p in base, order_by: [desc: p.inserted_at, desc: p.id])
    else
      from(p in base,
        where: fragment("? && ?", p.hashtags, type(^tags, {:array, :string})),
        order_by: [desc: p.inserted_at, desc: p.id]
      )
    end
  end

  defp build_tab_query(base, :trending, _user_id, _following_subquery, _user) do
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
  end

  defp build_tab_query(base, _other, _user_id, _following_subquery, _user) do
    from(p in base, order_by: [desc: p.inserted_at, desc: p.id])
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
        preload: [:user, :project, [repost_of: :user], [quote_of: :user], :poll_votes],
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

  # Engagement: Reactions, Bookmarks, Reposts, Polls, Hide

  @doc """
  Toggles a reaction (`like`, `celebrate`, `insightful`, `rocket`) on a post
  and updates `likes_count` + dispatches a deduplicated notification.
  """
  def toggle_reaction(post_id, user_id, kind \\ "like") do
    case Repo.get_by(PostReaction, post_id: post_id, user_id: user_id, kind: kind) do
      nil ->
        result =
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

        with {:ok, {:added, _reaction}} <- result,
             %Post{} = post <- Repo.get(Post, post_id),
             %User{} = actor <- Repo.get(User, user_id) do
          Notifications.notify_for_event(post.user_id, :like, %{
            actor_id: user_id,
            title: "@#{actor.username} liked your post",
            body: String.slice(post.body || "", 0, 100),
            link: "/posts/#{post.id}",
            dedup_key: "reaction:#{post.id}:#{user_id}:#{kind}"
          })
        end

        result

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
  Creates a plain repost for `user_id` if visible and not already reposted.
  """
  def repost_post(user_id, target_post_id) do
    with {:ok, origin} <- get_post_for_viewer(target_post_id, user_id),
         false <-
           Repo.exists?(
             from(p in Post,
               where:
                 p.user_id == ^user_id and p.repost_of_id == ^origin.id and is_nil(p.deleted_at)
             )
           ) do
      create_post(%{
        user_id: user_id,
        repost_of_id: origin.id,
        body: origin.body,
        post_type: origin.post_type,
        visibility: "public",
        status: "published"
      })
    else
      true -> {:error, :already_reposted}
      error -> error
    end
  end

  @doc """
  Creates a quote repost referencing `target_post_id`.
  """
  def quote_post(user_id, target_post_id, attrs) when is_map(attrs) do
    with {:ok, origin} <- get_post_for_viewer(target_post_id, user_id) do
      params =
        attrs
        |> Map.put("user_id", user_id)
        |> Map.put("quote_of_id", origin.id)
        |> Map.put_new("status", "published")

      create_post(params)
    end
  end

  @doc """
  Casts a single-choice vote on a poll post (validating expiry and bounds).
  """
  def vote_poll(post_id, user_id, option_index) when is_integer(option_index) do
    case Repo.get(Post, post_id) do
      %Post{post_type: "poll", poll_options: options, deleted_at: nil} = post ->
        expired? =
          is_struct(post.poll_expires_at, DateTime) and
            DateTime.compare(post.poll_expires_at, DateTime.utc_now()) != :gt

        cond do
          expired? ->
            {:error, :poll_expired}

          option_index < 0 or option_index >= length(options) ->
            {:error, :invalid_option}

          true ->
            %PollVote{}
            |> PollVote.changeset(%{
              post_id: post_id,
              user_id: user_id,
              option_index: option_index
            })
            |> Repo.insert()
        end

      _ ->
        {:error, :not_a_poll}
    end
  end

  @doc """
  Computes option tallies and percentages for a poll post.
  """
  def poll_results(post, viewer_id \\ nil)

  def poll_results(%Post{post_type: "poll"} = post, viewer_id) do
    votes =
      case post.poll_votes do
        list when is_list(list) -> list
        _ -> from(v in PollVote, where: v.post_id == ^post.id) |> Repo.all()
      end

    total = length(votes)
    counts = Enum.frequencies_by(votes, & &1.option_index)

    viewer_vote =
      if is_binary(viewer_id) do
        case Enum.find(votes, &(&1.user_id == viewer_id)) do
          %PollVote{option_index: idx} -> idx
          nil -> nil
        end
      end

    expired? =
      is_struct(post.poll_expires_at, DateTime) and
        DateTime.compare(post.poll_expires_at, DateTime.utc_now()) != :gt

    options =
      (post.poll_options || [])
      |> Enum.with_index()
      |> Enum.map(fn {label, idx} ->
        count = Map.get(counts, idx, 0)
        percent = if total > 0, do: round(count * 100 / total), else: 0
        %{index: idx, label: label, count: count, percent: percent}
      end)

    %{options: options, total: total, viewer_vote: viewer_vote, expired?: expired?}
  end

  def poll_results(_, _), do: %{options: [], total: 0, viewer_vote: nil, expired?: false}

  @doc """
  Lists top hashtags from recent published public posts.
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
  Hides a post from `user_id`'s feed.
  """
  def hide_post(post_id, user_id) do
    %HiddenPost{}
    |> HiddenPost.changeset(%{post_id: post_id, user_id: user_id})
    |> Repo.insert(on_conflict: :nothing)
  end

  @doc """
  Unhides a previously hidden post for `user_id`.
  """
  def unhide_post(post_id, user_id) do
    from(h in HiddenPost, where: h.post_id == ^post_id and h.user_id == ^user_id)
    |> Repo.delete_all()

    :ok
  end

  # Nested Comments (depth <= 3)

  @doc """
  Lists active comments for a post ordered chronologically, with author preloaded.
  """
  def list_post_comments(post_id) do
    from(c in PostComment,
      where: c.post_id == ^post_id and is_nil(c.deleted_at),
      order_by: [asc: c.inserted_at, asc: c.id],
      preload: [:user]
    )
    |> Repo.all()
  end

  @doc """
  Returns the 1-based depth of a comment by walking its parent chain (nil => 0).
  """
  def comment_depth(nil), do: 0

  def comment_depth(parent_id) when is_binary(parent_id) do
    do_comment_depth(parent_id, 0)
  end

  defp do_comment_depth(nil, depth), do: depth
  defp do_comment_depth(_id, depth) when depth >= 4, do: depth

  defp do_comment_depth(comment_id, depth) do
    case Repo.one(from c in PostComment, where: c.id == ^comment_id, select: c.parent_id) do
      nil -> depth + 1
      next_parent -> do_comment_depth(next_parent, depth + 1)
    end
  end

  @doc """
  Creates a comment or nested reply (maximum depth 3), updates `comments_count`,
  broadcasts over PubSub, and sends comment/reply/mention notifications.
  """
  def create_post_comment(attrs) do
    post_id = Map.get(attrs, :post_id) || Map.get(attrs, "post_id")
    parent_id = Map.get(attrs, :parent_id) || Map.get(attrs, "parent_id")
    parent_id = if parent_id == "", do: nil, else: parent_id

    parent_comment =
      if is_binary(parent_id) do
        Repo.get(PostComment, parent_id)
      end

    cond do
      is_binary(parent_id) and
          (is_nil(parent_comment) or not is_nil(parent_comment.deleted_at) or
             parent_comment.post_id != post_id) ->
        {:error, :invalid_parent}

      is_binary(parent_id) and comment_depth(parent_id) >= @max_comment_depth ->
        {:error, :max_reply_depth}

      true ->
        tx_result =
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

        with {:ok, comment} <- tx_result do
          if Process.whereis(Red.PubSub) do
            Phoenix.PubSub.broadcast(
              Red.PubSub,
              "post:#{comment.post_id}",
              {:comment_created, comment}
            )
          end

          dispatch_comment_notifications(comment, parent_comment)
          {:ok, comment}
        end
    end
  end

  defp dispatch_comment_notifications(%PostComment{} = comment, parent_comment) do
    actor = comment.user || Repo.get(User, comment.user_id)
    post = Repo.get(Post, comment.post_id)

    if actor && post do
      Notifications.notify_for_event(post.user_id, :comment, %{
        actor_id: actor.id,
        title: "@#{actor.username} commented on your post",
        body: String.slice(comment.body || "", 0, 120),
        link: "/posts/#{post.id}",
        dedup_key: "comment:#{post.id}:#{actor.id}:#{comment.id}"
      })

      if parent_comment && parent_comment.user_id != post.user_id do
        Notifications.notify_for_event(parent_comment.user_id, :reply, %{
          actor_id: actor.id,
          title: "@#{actor.username} replied to your comment",
          body: String.slice(comment.body || "", 0, 120),
          link: "/posts/#{post.id}",
          dedup_key: "reply:#{parent_comment.id}:#{actor.id}:#{comment.id}"
        })
      end

      notify_mentions(comment.body, actor.id, post.id, "/posts/#{post.id}")
    end
  end

  @doc """
  Soft-deletes a comment (author, post author, or moderator/admin only).
  """
  def delete_post_comment(comment_id, actor) do
    actor_id = if is_struct(actor, User), do: actor.id, else: actor
    role = if is_struct(actor, User), do: actor.role, else: "member"

    with %PostComment{deleted_at: nil} = comment <-
           Repo.get(PostComment, comment_id) |> Repo.preload(:post),
         true <-
           comment.user_id == actor_id or
             (comment.post && comment.post.user_id == actor_id) or
             role in ["admin", "moderator"] do
      Repo.transaction(fn ->
        now = DateTime.truncate(DateTime.utc_now(), :second)
        {:ok, deleted} = comment |> Ecto.Changeset.change(%{deleted_at: now}) |> Repo.update()

        from(p in Post, where: p.id == ^comment.post_id and p.comments_count > 0)
        |> Repo.update_all(inc: [comments_count: -1])

        deleted
      end)
    else
      nil -> {:error, :not_found}
      false -> {:error, :unauthorized}
      _ -> {:error, :not_found}
    end
  end

  # Mentions

  @doc """
  Extracts unique lowercase usernames mentioned with `@username` syntax.
  """
  def extract_mentions(text) when is_binary(text) do
    Regex.scan(~r/(?:^|[\s(])@([a-zA-Z0-9_]{3,20})\b/, text)
    |> Enum.map(fn [_, username] -> String.downcase(username) end)
    |> Enum.uniq()
    |> Enum.take(10)
  end

  def extract_mentions(_), do: []

  defp notify_mentions(body, actor_id, _source_id, link) do
    usernames = extract_mentions(body)

    if usernames != [] and is_binary(actor_id) do
      actor = Repo.get(User, actor_id)

      targets =
        from(u in User,
          where: fragment("lower(?)", u.username) in ^usernames and is_nil(u.suspended_at)
        )
        |> Repo.all()

      if actor do
        Enum.each(targets, fn target ->
          Notifications.notify_for_event(target.id, :mention, %{
            actor_id: actor.id,
            title: "@#{actor.username} mentioned you",
            body: String.slice(body || "", 0, 120),
            link: link,
            dedup_key: "mention:#{link}:#{actor.id}:#{target.id}"
          })
        end)
      end
    end
  end

  # Moderation & Analytics

  @doc """
  Creates a moderation report.
  """
  def create_report(attrs) do
    %ContentReport{}
    |> ContentReport.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Lists open content reports for the admin moderation queue.
  """
  def list_reports(status \\ "open") do
    from(r in ContentReport,
      where: r.status == ^status,
      order_by: [desc: r.inserted_at],
      preload: [:reporter]
    )
    |> Repo.all()
  end

  @doc """
  Resolves or dismisses a content report and notifies the reporter.
  """
  def resolve_report(report_id, reviewer_id, status, notes \\ nil) do
    case Repo.get(ContentReport, report_id) do
      nil ->
        {:error, :not_found}

      report ->
        case report
             |> ContentReport.changeset(%{
               status: status,
               reviewed_by_id: reviewer_id,
               resolution_notes: notes
             })
             |> Repo.update() do
          {:ok, updated} ->
            _ =
              Notifications.notify_for_event(report.reporter_id, :moderation, %{
                actor_id: reviewer_id,
                title: "Moderation report #{status}",
                body: notes || "Your report has been reviewed by moderators.",
                link: "/notifications",
                dedup_key: "report:#{report.id}:#{status}"
              })

            {:ok, updated}

          error ->
            error
        end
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
