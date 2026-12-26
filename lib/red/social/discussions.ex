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
      comment
      |> Comment.changeset(%{is_solution: true})
      |> Repo.update!()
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
end
