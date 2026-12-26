defmodule Red.Social.Discussions do
  @moduledoc """
  The Discussions context.
  """

  import Ecto.Query, warn: false
  alias Red.Repo

  alias Red.Social.Thread

  @doc """
  Subscribes to the threads PubSub topic.
  """
  def subscribe do
    Phoenix.PubSub.subscribe(Red.PubSub, "threads")
  end

  defp broadcast({:ok, thread}, event) do
    preloaded = Repo.preload(thread, :author)
    Phoenix.PubSub.broadcast(Red.PubSub, "threads", {__MODULE__, event, preloaded})
    {:ok, thread}
  end

  defp broadcast({:error, _reason} = error, _event), do: error

  @doc """
  Returns the list of threads.
  """
  def list_threads do
    Repo.all(Thread)
  end

  @doc """
  Returns the list of threads for a specific channel.
  """
  def list_threads_by_channel(channel_id) do
    from(t in Thread, where: t.channel_id == ^channel_id, order_by: [desc: t.inserted_at])
    |> Repo.all()
    |> Repo.preload(:author)
  end

  @doc """
  Returns the list of threads for a specific user, based on their project memberships.
  """
  def list_threads_for_user(user_id) do
    from(t in Thread,
      join: m in Red.Projects.ProjectMember,
      on: m.project_id == t.project_id,
      where: m.user_id == ^user_id,
      order_by: [desc: t.inserted_at]
    )
    |> Repo.all()
  end

  @doc """
  Gets a single thread.

  Raises `Ecto.NoResultsError` if the Thread does not exist.

  ## Examples

      iex> get_thread!(123)
      %Thread{}

      iex> get_thread!(456)
      ** (Ecto.NoResultsError)

  """
  def get_thread!(id), do: Repo.get!(Thread, id)

  @doc """
  Creates a thread.

  ## Examples

      iex> create_thread(%{field: value})
      {:ok, %Thread{}}

      iex> create_thread(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_thread(attrs) do
    %Thread{}
    |> Thread.changeset(attrs)
    |> Repo.insert()
    |> broadcast(:thread_created)
  end

  @doc """
  Updates a thread.

  ## Examples

      iex> update_thread(thread, %{field: new_value})
      {:ok, %Thread{}}

      iex> update_thread(thread, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_thread(%Thread{} = thread, attrs) do
    thread
    |> Thread.changeset(attrs)
    |> Repo.update()
    |> broadcast(:thread_updated)
  end

  @doc """
  Deletes a thread.

  ## Examples

      iex> delete_thread(thread)
      {:ok, %Thread{}}

      iex> delete_thread(thread)
      {:error, %Ecto.Changeset{}}

  """
  def delete_thread(%Thread{} = thread) do
    Repo.delete(thread)
    |> broadcast(:thread_deleted)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking thread changes.

  ## Examples

      iex> change_thread(thread)
      %Ecto.Changeset{data: %Thread{}}

  """
  def change_thread(%Thread{} = thread, attrs \\ %{}) do
    Thread.changeset(thread, attrs)
  end

  alias Red.Social.Comment

  @doc """
  Returns the list of comments.

  ## Examples

      iex> list_comments()
      [%Comment{}, ...]

  """
  def list_comments do
    Repo.all(Comment)
  end

  @doc """
  Gets a single comment.

  Raises `Ecto.NoResultsError` if the Comment does not exist.

  ## Examples

      iex> get_comment!(123)
      %Comment{}

      iex> get_comment!(456)
      ** (Ecto.NoResultsError)

  """
  def get_comment!(id), do: Repo.get!(Comment, id)

  @doc """
  Creates a comment.

  ## Examples

      iex> create_comment(%{field: value})
      {:ok, %Comment{}}

      iex> create_comment(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_comment(attrs) do
    %Comment{}
    |> Comment.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a comment.

  ## Examples

      iex> update_comment(comment, %{field: new_value})
      {:ok, %Comment{}}

      iex> update_comment(comment, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_comment(%Comment{} = comment, attrs) do
    comment
    |> Comment.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Marks a comment as the solution for its thread.
  """
  def mark_as_solution(%Comment{} = comment) do
    Repo.transaction(fn ->
      # 1. Unmark any previous solution in the same thread
      from(c in Comment, where: c.thread_id == ^comment.thread_id and c.is_solution == true)
      |> Repo.update_all(set: [is_solution: false])

      # 2. Mark current comment as solution
      updated =
        comment
        |> Comment.changeset(%{is_solution: true})
        |> Repo.update!()

      # 3. Record accepted_comment_id on thread when linked
      if comment.thread_id do
        from(t in Thread, where: t.id == ^comment.thread_id)
        |> Repo.update_all(set: [accepted_comment_id: updated.id])
      end

      updated
    end)
    |> case do
      {:ok, comment} ->
        broadcast({:ok, Repo.preload(comment, :thread)}, :comment_updated)
        {:ok, comment}

      error ->
        error
    end
  end

  @doc """
  Deletes a comment.
  """

  def delete_comment(%Comment{} = comment) do
    Repo.delete(comment)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking comment changes.

  ## Examples

      iex> change_comment(comment)
      %Ecto.Changeset{data: %Comment{}}

  """
  def change_comment(%Comment{} = comment, attrs \\ %{}) do
    Comment.changeset(comment, attrs)
  end

  def count_user_solutions(user_id) do
    from(c in Comment, where: c.author_id == ^user_id and c.is_solution == true)
    |> Repo.aggregate(:count)
  end

  def count_user_threads(user_id) do
    from(t in Thread, where: t.author_id == ^user_id) |> Repo.aggregate(:count)
  end

  alias Red.Social.{CommentVote, ThreadBookmark, ThreadVote}

  @doc """
  Lists threads with search, type, category, tag, solved status, or bookmark filters.
  """
  def list_threads_filtered(opts \\ []) do
    search = Keyword.get(opts, :search)
    type = Keyword.get(opts, :type)
    category = Keyword.get(opts, :category)
    tag = Keyword.get(opts, :tag)
    project_id = Keyword.get(opts, :project_id)
    solved_only = Keyword.get(opts, :solved_only, false)
    bookmarked_by = Keyword.get(opts, :bookmarked_by)

    from(t in Thread,
      order_by: [desc: t.inserted_at, desc: t.id],
      preload: [:author, :comments]
    )
    |> maybe_filter_thread_search(search)
    |> maybe_filter_thread_type(type)
    |> maybe_filter_thread_category(category)
    |> maybe_filter_thread_tag(tag)
    |> maybe_filter_thread_project(project_id)
    |> maybe_filter_thread_solved(solved_only)
    |> maybe_filter_thread_bookmarked(bookmarked_by)
    |> Repo.all()
  end

  defp maybe_filter_thread_search(q, s) when s in [nil, ""], do: q

  defp maybe_filter_thread_search(q, s) do
    pattern = "%#{String.trim(s)}%"

    from(t in q,
      where: ilike(t.title, ^pattern) or ilike(t.content, ^pattern) or ilike(t.category, ^pattern)
    )
  end

  defp maybe_filter_thread_type(q, t) when t in [nil, "", "all"], do: q
  defp maybe_filter_thread_type(q, t), do: from(th in q, where: th.type == ^t)

  defp maybe_filter_thread_category(q, c) when c in [nil, "", "all"], do: q
  defp maybe_filter_thread_category(q, c), do: from(th in q, where: ilike(th.category, ^c))

  defp maybe_filter_thread_tag(q, tag) when tag in [nil, ""], do: q

  defp maybe_filter_thread_tag(q, tag) do
    cleaned = String.trim(tag)
    from(th in q, where: ^cleaned in th.tags)
  end

  defp maybe_filter_thread_project(q, nil), do: q
  defp maybe_filter_thread_project(q, pid), do: from(th in q, where: th.project_id == ^pid)

  defp maybe_filter_thread_solved(q, true),
    do: from(th in q, where: not is_nil(th.accepted_comment_id))

  defp maybe_filter_thread_solved(q, _), do: q

  defp maybe_filter_thread_bookmarked(q, nil), do: q

  defp maybe_filter_thread_bookmarked(q, uid) do
    from(th in q,
      join: b in ThreadBookmark,
      on: b.thread_id == th.id,
      where: b.user_id == ^uid
    )
  end

  @doc """
  Fetches a thread preloaded with author, project, and sorted comments/replies.
  """
  def get_thread_detail!(id) do
    replies_query = from(r in Comment, order_by: [asc: r.inserted_at], preload: [:author])

    comments_query =
      from(c in Comment,
        where: is_nil(c.parent_id),
        order_by: [desc: c.is_solution, desc: c.upvotes_count, asc: c.inserted_at],
        preload: [:author, replies: ^replies_query]
      )

    Thread
    |> Repo.get!(id)
    |> Repo.preload([:author, :project, comments: comments_query])
  end

  @doc """
  Checks whether `user` can edit or delete `thread`.
  """
  def can_manage_thread?(%Thread{} = thread, %Red.Accounts.User{} = user) do
    thread.author_id == user.id or
      user.role in ["admin", "moderator"] or
      (not is_nil(thread.project_id) and
         Red.Projects.RBAC.can?(thread.project_id, user.id, "editor"))
  end

  def update_thread_authorized(%Thread{} = thread, %Red.Accounts.User{} = user, attrs) do
    if can_manage_thread?(thread, user) do
      update_thread(thread, attrs)
    else
      {:error, :unauthorized}
    end
  end

  def delete_thread_authorized(%Thread{} = thread, %Red.Accounts.User{} = user) do
    if can_manage_thread?(thread, user) do
      delete_thread(thread)
    else
      {:error, :unauthorized}
    end
  end

  @doc """
  Accepts an answer comment if `actor` authored the thread or moderates it.
  """
  def mark_as_solution_authorized(comment_id, %Red.Accounts.User{} = actor) do
    with %Comment{} = comment <- Repo.get(Comment, comment_id),
         %Thread{} = thread <- Repo.get(Thread, comment.thread_id),
         true <-
           thread.author_id == actor.id or actor.role in ["admin", "moderator"] or
             (not is_nil(thread.project_id) and
                Red.Projects.RBAC.can?(thread.project_id, actor.id, "admin")) do
      with {:ok, updated} <- mark_as_solution(comment) do
        if comment.author_id do
          Red.Notifications.notify_for_event(comment.author_id, :reply, %{
            actor_id: actor.id,
            title: "Your answer was accepted",
            body: "Marked as solution on #{thread.title}.",
            link: "/threads/#{thread.id}"
          })
        end

        {:ok, updated}
      end
    else
      nil -> {:error, :not_found}
      false -> {:error, :unauthorized}
    end
  end

  @doc """
  Creates an answer or nested reply on a technical thread and notifies the author.
  """
  def create_thread_comment_authorized(thread_id, %Red.Accounts.User{} = author, attrs) do
    thread = get_thread!(thread_id)

    normalized =
      attrs
      |> Map.new(fn {k, v} -> {to_string(k), v} end)
      |> Map.put("thread_id", thread.id)
      |> Map.put("author_id", author.id)

    with :ok <- validate_reply_parent(normalized["parent_id"], thread.id),
         {:ok, comment} <- create_comment(normalized) do
      cond do
        normalized["parent_id"] ->
          if parent = Repo.get(Comment, normalized["parent_id"]),
            do:
              Red.Notifications.notify_for_event(parent.author_id, :reply, %{
                actor_id: author.id,
                title: "New reply on #{thread.title}",
                body: String.slice(comment.content || "", 0, 120),
                link: "/threads/#{thread.id}"
              })

        thread.author_id ->
          Red.Notifications.notify_for_event(thread.author_id, :comment, %{
            actor_id: author.id,
            title: "New answer on #{thread.title}",
            body: String.slice(comment.content || "", 0, 120),
            link: "/threads/#{thread.id}"
          })

        true ->
          :ok
      end

      {:ok, Repo.preload(comment, [:author, :replies])}
    end
  end

  defp validate_reply_parent(nil, _thread_id), do: :ok
  defp validate_reply_parent("", _thread_id), do: :ok

  defp validate_reply_parent(parent_id, thread_id) do
    case Repo.get(Comment, parent_id) do
      %Comment{thread_id: ^thread_id, parent_id: nil} -> :ok
      %Comment{thread_id: ^thread_id} -> {:error, :max_reply_depth}
      _ -> {:error, :invalid_parent}
    end
  end

  def toggle_thread_vote(thread_id, user_id) do
    Repo.transaction(fn ->
      case Repo.get_by(ThreadVote, thread_id: thread_id, user_id: user_id) do
        nil ->
          %ThreadVote{}
          |> ThreadVote.changeset(%{thread_id: thread_id, user_id: user_id})
          |> Repo.insert!()

          from(t in Thread, where: t.id == ^thread_id)
          |> Repo.update_all(inc: [upvotes_count: 1])

          :upvoted

        vote ->
          Repo.delete!(vote)

          from(t in Thread, where: t.id == ^thread_id and t.upvotes_count > 0)
          |> Repo.update_all(inc: [upvotes_count: -1])

          :removed
      end
    end)
  end

  def toggle_comment_vote(comment_id, user_id) do
    Repo.transaction(fn ->
      case Repo.get_by(CommentVote, comment_id: comment_id, user_id: user_id) do
        nil ->
          %CommentVote{}
          |> CommentVote.changeset(%{comment_id: comment_id, user_id: user_id})
          |> Repo.insert!()

          from(c in Comment, where: c.id == ^comment_id)
          |> Repo.update_all(inc: [upvotes_count: 1])

          :upvoted

        vote ->
          Repo.delete!(vote)

          from(c in Comment, where: c.id == ^comment_id and c.upvotes_count > 0)
          |> Repo.update_all(inc: [upvotes_count: -1])

          :removed
      end
    end)
  end

  def toggle_thread_bookmark(thread_id, user_id) do
    case Repo.get_by(ThreadBookmark, thread_id: thread_id, user_id: user_id) do
      nil ->
        %ThreadBookmark{}
        |> ThreadBookmark.changeset(%{thread_id: thread_id, user_id: user_id})
        |> Repo.insert()
        |> case do
          {:ok, _} -> {:ok, :bookmarked}
          err -> err
        end

      bm ->
        Repo.delete(bm)
        {:ok, :unbookmarked}
    end
  end

  def voted_thread_ids(nil), do: MapSet.new()

  def voted_thread_ids(user_id) do
    from(v in ThreadVote, where: v.user_id == ^user_id, select: v.thread_id)
    |> Repo.all()
    |> MapSet.new()
  end

  def bookmarked_thread_ids(nil), do: MapSet.new()

  def bookmarked_thread_ids(user_id) do
    from(b in ThreadBookmark, where: b.user_id == ^user_id, select: b.thread_id)
    |> Repo.all()
    |> MapSet.new()
  end

  def voted_comment_ids(nil), do: MapSet.new()

  def voted_comment_ids(user_id) do
    from(v in CommentVote, where: v.user_id == ^user_id, select: v.comment_id)
    |> Repo.all()
    |> MapSet.new()
  end
end
