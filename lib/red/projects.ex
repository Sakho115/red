defmodule Red.Projects do
  @moduledoc """
  The Projects context.
  """

  import Ecto.Query, warn: false
  alias Red.Repo

  alias Red.Projects.Project
  alias Red.Projects.ProjectMember

  @doc """
  Returns the list of projects.

  ## Examples

      iex> list_projects()
      [%Project{}, ...]

  """
  def list_projects do
    Repo.all(Project)
  end

  @doc """
  Gets a single project.

  Raises `Ecto.NoResultsError` if the Project does not exist.

  ## Examples

      iex> get_project!(123)
      %Project{}

      iex> get_project!(456)
      ** (Ecto.NoResultsError)

  """
  def get_project!(id), do: Repo.get!(Project, id)

  @doc """
  Gets a project by its associated channel_id.
  """
  def get_project_by_channel(channel_id) do
    from(p in Project, where: p.channel_id == ^channel_id)
    |> Repo.one()
  end

  @doc """
  Creates a project.

  ## Examples

      iex> create_project(%{field: value})
      {:ok, %Project{}}

      iex> create_project(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_project(attrs) do
    %Project{}
    |> Project.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a project.

  ## Examples

      iex> update_project(project, %{field: new_value})
      {:ok, %Project{}}

      iex> update_project(project, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_project(%Project{} = project, attrs) do
    project
    |> Project.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a project.

  ## Examples

      iex> delete_project(project)
      {:ok, %Project{}}

      iex> delete_project(project)
      {:error, %Ecto.Changeset{}}

  """
  def delete_project(%Project{} = project) do
    Repo.transaction(fn ->
      from(m in ProjectMember, where: m.project_id == ^project.id) |> Repo.delete_all()

      from(c in Red.Communities.Channel, where: c.project_id == ^project.id)
      |> Repo.all()
      |> Enum.each(&Red.Communities.delete_channel/1)

      Repo.delete!(project)
    end)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking project changes.

  ## Examples

      iex> change_project(project)
      %Ecto.Changeset{data: %Project{}}

  """
  def change_project(%Project{} = project, attrs \\ %{}) do
    Project.changeset(project, attrs)
  end

  alias Red.Projects.ProjectMember

  @doc """
  Returns the list of project_members.

  ## Examples

      iex> list_project_members()
      [%ProjectMember{}, ...]

  """
  def list_project_members do
    Repo.all(ProjectMember)
  end

  @doc """
  Gets a single project_member.

  Raises `Ecto.NoResultsError` if the Project member does not exist.

  ## Examples

      iex> get_project_member!(123)
      %ProjectMember{}

      iex> get_project_member!(456)
      ** (Ecto.NoResultsError)

  """
  def get_project_member!(id), do: Repo.get!(ProjectMember, id)

  @doc """
  Creates a project_member.

  ## Examples

      iex> create_project_member(%{field: value})
      {:ok, %ProjectMember{}}

      iex> create_project_member(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_project_member(attrs) do
    %ProjectMember{}
    |> ProjectMember.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a project_member.

  ## Examples

      iex> update_project_member(project_member, %{field: new_value})
      {:ok, %ProjectMember{}}

      iex> update_project_member(project_member, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_project_member(%ProjectMember{} = project_member, attrs) do
    project_member
    |> ProjectMember.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a project_member.

  ## Examples

      iex> delete_project_member(project_member)
      {:ok, %ProjectMember{}}

      iex> delete_project_member(project_member)
      {:error, %Ecto.Changeset{}}

  """
  def delete_project_member(%ProjectMember{} = project_member) do
    Repo.delete(project_member)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking project_member changes.

  ## Examples

      iex> change_project_member(project_member)
      %Ecto.Changeset{data: %ProjectMember{}}

  """
  def change_project_member(%ProjectMember{} = project_member, attrs \\ %{}) do
    ProjectMember.changeset(project_member, attrs)
  end

  # ---------------------------------------------------------------------------
  # RBAC helpers (delegate to Red.Projects.RBAC)
  # ---------------------------------------------------------------------------

  alias Red.Projects.RBAC

  @doc "Returns the role string for `user_id` in `project`, or `nil` if not a member."
  defdelegate get_member_role(project, user_id), to: RBAC, as: :get_role

  @doc "Returns `true` when `user_id` has at least `min_role` in `project`."
  defdelegate can?(project, user_id, min_role), to: RBAC

  @doc "Raises `Red.Projects.RBAC.UnauthorizedError` unless `user_id` meets `min_role`."
  defdelegate authorize!(project, user_id, min_role), to: RBAC

  @doc "Lists all members of `project_id` with preloaded `:user`."
  defdelegate list_members(project_id), to: RBAC

  @doc "Adds or updates a member's role in a project. Returns `{:ok, member}` or `{:error, changeset}`."
  defdelegate upsert_member(project_id, user_id, role), to: RBAC

  @doc "Removes a member from a project. Returns `{:ok, member}` or `{:error, :not_found}`."
  defdelegate remove_member(project_id, user_id), to: RBAC

  @doc """
  Creates a project and automatically adds the creator as `owner`.
  """
  def create_project_for_user(attrs, owner_id) do
    Repo.transaction(fn ->
      changeset =
        %Project{owner_id: owner_id}
        |> Project.changeset(attrs)

      case Repo.insert(changeset) do
        {:ok, project} ->
          case RBAC.upsert_member(project.id, owner_id, "owner") do
            {:ok, _member} -> project
            {:error, reason} -> Repo.rollback(reason)
          end

        {:error, reason} ->
          Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Lists public projects with optional filters (`:status`, `:category`, `:open_only`, `:search`).
  """
  def list_public_projects(filters \\ []) do
    status = Keyword.get(filters, :status)
    category = Keyword.get(filters, :category)
    open_only = Keyword.get(filters, :open_only, false)
    search = Keyword.get(filters, :search)

    query =
      from(p in Project,
        where: p.visibility == "public",
        order_by: [desc: p.inserted_at]
      )

    query =
      if status && status != "", do: from(p in query, where: p.status == ^status), else: query

    query =
      if category && category != "",
        do: from(p in query, where: p.category == ^category),
        else: query

    query =
      if open_only, do: from(p in query, where: p.looking_for_developers == true), else: query

    query =
      if is_binary(search) and String.trim(search) != "" do
        pattern = "%#{String.trim(search)}%"
        from(p in query, where: ilike(p.name, ^pattern) or ilike(p.description, ^pattern))
      else
        query
      end

    Repo.all(query)
  end

  @doc """
  Lists projects created or joined by a user.
  """
  def list_user_projects(user_id) do
    member_subquery =
      from(pm in ProjectMember, where: pm.user_id == ^user_id, select: pm.project_id)

    from(p in Project,
      where: p.owner_id == ^user_id or p.id in subquery(member_subquery),
      order_by: [desc: p.inserted_at]
    )
    |> Repo.all()
  end

  def create_milestone(attrs) do
    %Red.Projects.Milestone{}
    |> Red.Projects.Milestone.changeset(attrs)
    |> Repo.insert()
  end

  def list_milestones(project_id) do
    from(m in Red.Projects.Milestone,
      where: m.project_id == ^project_id,
      order_by: [asc: m.due_date, asc: m.inserted_at]
    )
    |> Repo.all()
  end

  def create_task(attrs) do
    %Red.Projects.Task{}
    |> Red.Projects.Task.changeset(attrs)
    |> Repo.insert()
  end

  def list_tasks(project_id) do
    from(t in Red.Projects.Task,
      where: t.project_id == ^project_id,
      preload: [:assignee],
      order_by: [asc: t.inserted_at]
    )
    |> Repo.all()
  end

  def request_collaboration(project_id, applicant_id, attrs \\ %{}) do
    %Red.Projects.CollaborationRequest{}
    |> Red.Projects.CollaborationRequest.changeset(
      attrs
      |> Map.put(:project_id, project_id)
      |> Map.put(:applicant_id, applicant_id)
      |> Map.put(:status, "pending")
    )
    |> Repo.insert()
  end

  def list_collaboration_requests(project_id) do
    from(r in Red.Projects.CollaborationRequest,
      where: r.project_id == ^project_id,
      preload: [:applicant],
      order_by: [desc: r.inserted_at]
    )
    |> Repo.all()
  end

  def review_collaboration_request(request_id, reviewer_id, decision)
      when decision in ["approved", "rejected"] do
    Repo.transaction(fn ->
      case Repo.get(Red.Projects.CollaborationRequest, request_id) do
        nil ->
          Repo.rollback(:not_found)

        req ->
          {:ok, updated} =
            req
            |> Red.Projects.CollaborationRequest.changeset(%{
              status: decision,
              reviewed_by_id: reviewer_id
            })
            |> Repo.update()

          if decision == "approved" do
            RBAC.upsert_member(req.project_id, req.applicant_id, req.requested_role)
          end

          updated
      end
    end)
  end

  def count_projects, do: Repo.aggregate(Project, :count)
end
