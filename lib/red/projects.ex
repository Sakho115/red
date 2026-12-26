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
      order_by: [asc: m.due_date, asc: m.inserted_at],
      preload: [:tasks]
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
    normalized =
      attrs
      |> Map.new(fn {k, v} -> {to_string(k), v} end)
      |> Map.put("project_id", project_id)
      |> Map.put("applicant_id", applicant_id)
      |> Map.put("status", "pending")

    case %Red.Projects.CollaborationRequest{}
         |> Red.Projects.CollaborationRequest.changeset(normalized)
         |> Repo.insert() do
      {:ok, request} ->
        project = get_project!(project_id)

        if project.owner_id do
          Red.Notifications.notify_for_event(project.owner_id, :project_update, %{
            actor_id: applicant_id,
            title: "Collaboration request for #{project.name}",
            body: String.slice(request.message || "New contributor application", 0, 120),
            link: "/projects/#{project.id}"
          })
        end

        {:ok, request}

      error ->
        error
    end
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
    case Repo.get(Red.Projects.CollaborationRequest, request_id) do
      nil ->
        {:error, :not_found}

      req ->
        if RBAC.can?(req.project_id, reviewer_id, "admin") do
          result =
            Repo.transaction(fn ->
              {:ok, updated} =
                req
                |> Red.Projects.CollaborationRequest.changeset(%{
                  status: decision,
                  reviewed_by_id: reviewer_id
                })
                |> Repo.update()

              if decision == "approved" do
                mapped_role =
                  case req.requested_role do
                    "admin" -> "admin"
                    "viewer" -> "viewer"
                    _ -> "editor"
                  end

                {:ok, _} = RBAC.upsert_member(req.project_id, req.applicant_id, mapped_role)
              end

              updated
            end)

          with {:ok, updated} <- result do
            project = get_project!(req.project_id)

            log_project_activity(reviewer_id, project.id, "collaboration_#{decision}", %{
              "applicant_id" => req.applicant_id
            })

            Red.Notifications.notify_for_event(req.applicant_id, :project_update, %{
              actor_id: reviewer_id,
              title: "Collaboration request #{decision}",
              body: "Your request to join #{project.name} was #{decision}.",
              link: "/projects/#{project.id}"
            })

            {:ok, updated}
          end
        else
          {:error, :unauthorized}
        end
    end
  end

  def count_projects, do: Repo.aggregate(Project, :count)

  alias Red.Projects.{
    ProjectAnnouncement,
    ProjectBookmark,
    ProjectFollower,
    ProjectInvitation
  }

  @doc """
  Returns true when `viewer_id` can view `project`.
  Public and unlisted projects are viewable by all authenticated/public visitors;
  private projects require ownership or project membership.
  """
  def can_view_project?(%Project{visibility: vis}, _viewer_id)
      when vis in ["public", "unlisted"],
      do: true

  def can_view_project?(%Project{}, nil), do: false

  def can_view_project?(%Project{} = project, viewer_id) do
    RBAC.can?(project, viewer_id, "viewer")
  end

  @doc """
  Lists projects visible to `viewer_id` (all public projects plus private ones where
  the viewer is owner or member), supporting rich discovery filters.
  """
  def list_visible_projects(viewer_id, opts \\ []) do
    status = Keyword.get(opts, :status)
    category = Keyword.get(opts, :category)
    primary_language = Keyword.get(opts, :primary_language)
    tech = Keyword.get(opts, :tech)
    skill = Keyword.get(opts, :skill)
    license = Keyword.get(opts, :license)
    search = Keyword.get(opts, :search)
    open_only = Keyword.get(opts, :open_only, false)
    open_source = Keyword.get(opts, :open_source, false)

    base =
      if is_nil(viewer_id) do
        from(p in Project, where: p.visibility == "public")
      else
        member_subquery =
          from(pm in ProjectMember, where: pm.user_id == ^viewer_id, select: pm.project_id)

        from(p in Project,
          where:
            p.visibility == "public" or p.owner_id == ^viewer_id or
              p.id in subquery(member_subquery)
        )
      end

    base
    |> maybe_filter_proj_status(status)
    |> maybe_filter_proj_category(category)
    |> maybe_filter_proj_language(primary_language)
    |> maybe_filter_proj_tech(tech)
    |> maybe_filter_proj_skill(skill)
    |> maybe_filter_proj_license(license)
    |> maybe_filter_proj_search(search)
    |> maybe_filter_proj_open_collab(open_only)
    |> maybe_filter_proj_open_source(open_source)
    |> order_by([p], desc: p.is_featured, desc: p.inserted_at, desc: p.id)
    |> preload([:members])
    |> Repo.all()
  end

  defp maybe_filter_proj_status(q, v) when v in [nil, "", "all"], do: q
  defp maybe_filter_proj_status(q, v), do: from(p in q, where: p.status == ^v)

  defp maybe_filter_proj_category(q, v) when v in [nil, "", "all"], do: q
  defp maybe_filter_proj_category(q, v), do: from(p in q, where: ilike(p.category, ^v))

  defp maybe_filter_proj_language(q, v) when v in [nil, "", "all"], do: q
  defp maybe_filter_proj_language(q, v), do: from(p in q, where: ilike(p.primary_language, ^v))

  defp maybe_filter_proj_tech(q, v) when v in [nil, ""], do: q

  defp maybe_filter_proj_tech(q, v) do
    cleaned = String.trim(v)
    from(p in q, where: ^cleaned in p.tech_stack)
  end

  defp maybe_filter_proj_skill(q, v) when v in [nil, ""], do: q

  defp maybe_filter_proj_skill(q, v) do
    cleaned = String.trim(v)
    from(p in q, where: ^cleaned in p.required_skills)
  end

  defp maybe_filter_proj_license(q, v) when v in [nil, "", "all"], do: q
  defp maybe_filter_proj_license(q, v), do: from(p in q, where: ilike(p.license, ^v))

  defp maybe_filter_proj_search(q, v) when v in [nil, ""], do: q

  defp maybe_filter_proj_search(q, v) do
    pattern = "%#{String.trim(v)}%"

    from(p in q,
      where:
        ilike(p.name, ^pattern) or ilike(p.description, ^pattern) or
          ilike(p.category, ^pattern) or ilike(p.primary_language, ^pattern)
    )
  end

  defp maybe_filter_proj_open_collab(q, true),
    do: from(p in q, where: p.looking_for_developers == true)

  defp maybe_filter_proj_open_collab(q, _), do: q

  defp maybe_filter_proj_open_source(q, true), do: from(p in q, where: p.is_open_source == true)
  defp maybe_filter_proj_open_source(q, _), do: q

  @doc """
  Loads a project with viewer authorization check.
  """
  def get_project_for_viewer(project_id, viewer_id) do
    case Repo.get(Project, project_id) do
      nil ->
        {:error, :not_found}

      project ->
        if can_view_project?(project, viewer_id) do
          {:ok, Repo.preload(project, [:members, :milestones, :tasks])}
        else
          {:error, :unauthorized}
        end
    end
  end

  @doc """
  Updates a project only when `actor_id` has admin or owner RBAC privileges.
  """
  def update_project_authorized(%Project{} = project, actor_id, attrs) do
    if RBAC.can?(project, actor_id, "admin") do
      with {:ok, updated} <- update_project(project, attrs) do
        log_project_activity(actor_id, project.id, "project_updated", %{"name" => updated.name})
        {:ok, updated}
      end
    else
      {:error, :unauthorized}
    end
  end

  @doc """
  Deletes a project only when `actor_id` is the owner.
  """
  def delete_project_authorized(%Project{owner_id: owner_id} = project, actor_id)
      when owner_id == actor_id do
    delete_project(project)
  end

  def delete_project_authorized(%Project{}, _actor_id), do: {:error, :unauthorized}

  def create_milestone_authorized(project_id, actor_id, attrs) do
    if RBAC.can?(project_id, actor_id, "editor") do
      merged =
        attrs
        |> Map.new(fn {k, v} -> {to_string(k), v} end)
        |> Map.put("project_id", project_id)

      with {:ok, milestone} <- create_milestone(merged) do
        log_project_activity(actor_id, project_id, "milestone_created", %{
          "title" => milestone.title
        })

        {:ok, milestone}
      end
    else
      {:error, :unauthorized}
    end
  end

  def update_milestone_status_authorized(milestone_id, actor_id, status) do
    milestone = Repo.get!(Red.Projects.Milestone, milestone_id)

    if RBAC.can?(milestone.project_id, actor_id, "editor") do
      milestone |> Red.Projects.Milestone.changeset(%{status: status}) |> Repo.update()
    else
      {:error, :unauthorized}
    end
  end

  def create_task_authorized(project_id, actor_id, attrs) do
    if RBAC.can?(project_id, actor_id, "editor") do
      merged =
        attrs
        |> Map.new(fn {k, v} -> {to_string(k), v} end)
        |> Map.put("project_id", project_id)

      with {:ok, task} <- create_task(merged) do
        log_project_activity(actor_id, project_id, "task_created", %{"title" => task.title})
        {:ok, task}
      end
    else
      {:error, :unauthorized}
    end
  end

  def update_task_status_authorized(task_id, actor_id, status) do
    task = Repo.get!(Red.Projects.Task, task_id)

    if RBAC.can?(task.project_id, actor_id, "editor") do
      with {:ok, updated} <-
             task |> Red.Projects.Task.changeset(%{status: status}) |> Repo.update() do
        log_project_activity(actor_id, task.project_id, "task_status_changed", %{
          "title" => updated.title,
          "status" => updated.status
        })

        {:ok, updated}
      end
    else
      {:error, :unauthorized}
    end
  end

  @doc """
  Invites a developer by username to join the project (admin/owner only).
  """
  def invite_contributor(project_id, inviter_id, invitee_username, role \\ "editor") do
    if RBAC.can?(project_id, inviter_id, "admin") do
      project = get_project!(project_id)
      cleaned = invitee_username |> to_string() |> String.trim() |> String.trim_leading("@")

      case Red.Accounts.get_user_by_username(cleaned) do
        nil ->
          {:error, :user_not_found}

        invitee ->
          cond do
            invitee.id == project.owner_id ->
              {:error, :already_member}

            RBAC.get_member(project.id, invitee.id) != nil ->
              {:error, :already_member}

            true ->
              attrs = %{
                project_id: project.id,
                inviter_id: inviter_id,
                invitee_id: invitee.id,
                role: role,
                status: "pending"
              }

              case Repo.get_by(ProjectInvitation, project_id: project.id, invitee_id: invitee.id) do
                nil -> %ProjectInvitation{}
                existing -> existing
              end
              |> ProjectInvitation.changeset(attrs)
              |> Repo.insert_or_update()
              |> case do
                {:ok, inv} ->
                  Red.Notifications.notify_for_event(invitee.id, :project_invite, %{
                    actor_id: inviter_id,
                    title: "Invited to collaborate on #{project.name}",
                    body: "You were invited with role #{role}.",
                    link: "/projects/#{project.id}"
                  })

                  {:ok, Repo.preload(inv, [:invitee, :inviter])}

                err ->
                  err
              end
          end
      end
    else
      {:error, :unauthorized}
    end
  end

  def respond_to_invitation(invitation_id, user_id, decision)
      when decision in ["accepted", "declined"] do
    case Repo.get(ProjectInvitation, invitation_id) do
      %ProjectInvitation{invitee_id: ^user_id, status: "pending"} = inv ->
        Repo.transaction(fn ->
          {:ok, updated} =
            inv |> ProjectInvitation.changeset(%{status: decision}) |> Repo.update()

          if decision == "accepted" do
            {:ok, _} = RBAC.upsert_member(inv.project_id, user_id, inv.role)
          end

          updated
        end)
        |> case do
          {:ok, updated} ->
            if decision == "accepted" do
              log_project_activity(user_id, inv.project_id, "contributor_joined", %{
                "role" => inv.role
              })
            end

            {:ok, updated}

          err ->
            err
        end

      _ ->
        {:error, :not_found_or_unauthorized}
    end
  end

  def list_project_invitations(project_id) do
    from(i in ProjectInvitation,
      where: i.project_id == ^project_id,
      preload: [:invitee, :inviter],
      order_by: [desc: i.inserted_at]
    )
    |> Repo.all()
  end

  def toggle_follow_project(project_id, user_id) do
    case Repo.get_by(ProjectFollower, project_id: project_id, user_id: user_id) do
      nil ->
        %ProjectFollower{}
        |> ProjectFollower.changeset(%{project_id: project_id, user_id: user_id})
        |> Repo.insert()
        |> case do
          {:ok, _} -> {:ok, :followed}
          err -> err
        end

      f ->
        Repo.delete(f)
        {:ok, :unfollowed}
    end
  end

  def following_project?(_project_id, nil), do: false

  def following_project?(project_id, user_id) do
    Repo.exists?(
      from f in ProjectFollower, where: f.project_id == ^project_id and f.user_id == ^user_id
    )
  end

  def count_project_followers(project_id) do
    from(f in ProjectFollower, where: f.project_id == ^project_id) |> Repo.aggregate(:count)
  end

  def toggle_bookmark_project(project_id, user_id) do
    case Repo.get_by(ProjectBookmark, project_id: project_id, user_id: user_id) do
      nil ->
        %ProjectBookmark{}
        |> ProjectBookmark.changeset(%{project_id: project_id, user_id: user_id})
        |> Repo.insert()
        |> case do
          {:ok, _} -> {:ok, :bookmarked}
          err -> err
        end

      b ->
        Repo.delete(b)
        {:ok, :unbookmarked}
    end
  end

  def bookmarked_project?(_project_id, nil), do: false

  def bookmarked_project?(project_id, user_id) do
    Repo.exists?(
      from b in ProjectBookmark, where: b.project_id == ^project_id and b.user_id == ^user_id
    )
  end

  @doc """
  Publishes an announcement inside the project and notifies project followers.
  """
  def create_announcement_authorized(project_id, author_id, attrs) do
    if RBAC.can?(project_id, author_id, "editor") do
      normalized =
        attrs
        |> Map.new(fn {k, v} -> {to_string(k), v} end)
        |> Map.put("project_id", project_id)
        |> Map.put("author_id", author_id)

      case %ProjectAnnouncement{}
           |> ProjectAnnouncement.changeset(normalized)
           |> Repo.insert() do
        {:ok, ann} ->
          project = get_project!(project_id)

          log_project_activity(author_id, project_id, "announcement_published", %{
            "title" => ann.title
          })

          follower_ids =
            from(f in ProjectFollower,
              where: f.project_id == ^project_id and f.user_id != ^author_id,
              select: f.user_id
            )
            |> Repo.all()

          Enum.each(follower_ids, fn fid ->
            Red.Notifications.notify_for_event(fid, :project_update, %{
              actor_id: author_id,
              title: "#{project.name}: #{ann.title}",
              body: String.slice(ann.body || "", 0, 120),
              link: "/projects/#{project.id}"
            })
          end)

          {:ok, Repo.preload(ann, :author)}

        error ->
          error
      end
    else
      {:error, :unauthorized}
    end
  end

  def list_project_announcements(project_id) do
    from(a in ProjectAnnouncement,
      where: a.project_id == ^project_id,
      order_by: [desc: a.inserted_at, desc: a.id],
      preload: [:author]
    )
    |> Repo.all()
  end

  def log_project_activity(user_id, project_id, action_type, metadata \\ %{}) do
    %Red.Social.Activity{}
    |> Red.Social.Activity.changeset(%{
      user_id: user_id,
      project_id: project_id,
      action_type: action_type,
      metadata: metadata
    })
    |> Repo.insert()
  end

  def list_project_activities(project_id, limit \\ 25) do
    from(a in Red.Social.Activity,
      where: a.project_id == ^project_id,
      order_by: [desc: a.inserted_at, desc: a.id],
      limit: ^limit,
      preload: [:user]
    )
    |> Repo.all()
  end
end
