defmodule Red.Moderation do
  @moduledoc """
  Moderation Appeals, System Announcements, Report Content Enforcement,
  and live Oban Queue inspection for Zade administration.
  """
  import Ecto.Query

  alias Red.Accounts
  alias Red.Accounts.User
  alias Red.Moderation.{ModerationAppeal, SystemAnnouncement}
  alias Red.Notifications
  alias Red.Repo
  alias Red.Social.{ContentReport, Discussions, Timeline}
  alias Red.Zade

  def list_active_announcements do
    now = DateTime.utc_now()

    from(a in SystemAnnouncement,
      where: a.is_active == true and (is_nil(a.expires_at) or a.expires_at >= ^now),
      order_by: [desc: a.inserted_at, desc: a.id]
    )
    |> Repo.all()
  end

  def list_all_announcements(limit \\ 20) do
    from(a in SystemAnnouncement,
      order_by: [desc: a.inserted_at, desc: a.id],
      limit: ^limit,
      preload: [:author]
    )
    |> Repo.all()
  end

  def create_announcement_authorized(%User{role: "admin"} = admin, attrs) do
    normalized =
      attrs
      |> Map.new(fn {k, v} -> {to_string(k), v} end)
      |> Map.put("author_id", admin.id)

    case %SystemAnnouncement{} |> SystemAnnouncement.changeset(normalized) |> Repo.insert() do
      {:ok, ann} ->
        Zade.execute(:broadcast_announcement, %{message: ann.title}, admin.username)
        {:ok, ann}

      err ->
        err
    end
  end

  def create_announcement_authorized(%User{}, _attrs), do: {:error, :unauthorized}

  def deactivate_announcement_authorized(%User{role: "admin"}, id) do
    case Repo.get(SystemAnnouncement, id) do
      nil -> {:error, :not_found}
      ann -> ann |> SystemAnnouncement.changeset(%{is_active: false}) |> Repo.update()
    end
  end

  def deactivate_announcement_authorized(%User{}, _id), do: {:error, :unauthorized}

  def submit_appeal(%User{} = user, attrs) do
    normalized =
      attrs
      |> Map.new(fn {k, v} -> {to_string(k), v} end)
      |> Map.put("user_id", user.id)
      |> Map.put("status", "open")

    %ModerationAppeal{}
    |> ModerationAppeal.changeset(normalized)
    |> Repo.insert()
  end

  def list_user_appeals(user_id) do
    from(a in ModerationAppeal,
      where: a.user_id == ^user_id,
      order_by: [desc: a.inserted_at, desc: a.id]
    )
    |> Repo.all()
  end

  def list_appeals(status \\ "open") do
    from(a in ModerationAppeal,
      where: a.status == ^status,
      order_by: [desc: a.inserted_at, desc: a.id],
      preload: [:user]
    )
    |> Repo.all()
  end

  def review_appeal_authorized(reviewer, appeal_id, status, notes \\ nil)

  def review_appeal_authorized(%User{role: role} = reviewer, appeal_id, status, notes)
      when role in ["admin", "moderator"] and status in ["approved", "declined"] do
    case Repo.get(ModerationAppeal, appeal_id) do
      nil ->
        {:error, :not_found}

      appeal ->
        with {:ok, updated} <-
               appeal
               |> ModerationAppeal.changeset(%{
                 status: status,
                 reviewed_by_id: reviewer.id,
                 reviewer_notes: notes
               })
               |> Repo.update() do
          Notifications.notify_for_event(appeal.user_id, :moderation, %{
            actor_id: reviewer.id,
            title: "Moderation appeal #{status}",
            body: notes || "A moderator has reviewed your appeal.",
            link: "/settings"
          })

          {:ok, updated}
        end
    end
  end

  def review_appeal_authorized(%User{}, _id, _status, _notes), do: {:error, :unauthorized}

  def update_user_role_authorized(%User{role: "admin"} = admin, target_user_id, new_role)
      when new_role in ["member", "moderator", "admin"] do
    case Accounts.get(target_user_id) do
      {:ok, target} ->
        with {:ok, updated} <- target |> User.system_changeset(%{role: new_role}) |> Repo.update() do
          Red.Zade.AuditVault.record(
            :update_role,
            :user,
            %{username: target.username, role: new_role},
            :success,
            admin.username
          )

          {:ok, updated}
        end

      err ->
        err
    end
  end

  def update_user_role_authorized(%User{}, _target, _role), do: {:error, :unauthorized}

  @doc """
  Removes/soft-deletes reported content and resolves the associated report cleanly.
  """
  def remove_reported_content_authorized(moderator, report_id, notes \\ nil)

  def remove_reported_content_authorized(%User{role: role} = moderator, report_id, notes)
      when role in ["admin", "moderator"] do
    case Repo.get(ContentReport, report_id) do
      nil ->
        {:error, :not_found}

      report ->
        remove_target(report.target_type, report.target_id)

        Red.Zade.AuditVault.record(
          :remove_content,
          :report,
          %{target_type: report.target_type, target_id: report.target_id},
          :success,
          moderator.username
        )

        Timeline.resolve_report(
          report.id,
          moderator.id,
          "resolved",
          notes || "Reported content removed by moderator."
        )
    end
  end

  def remove_reported_content_authorized(%User{}, _id, _notes), do: {:error, :unauthorized}

  defp remove_target("post", id) do
    case Repo.get(Red.Social.Post, id) do
      nil -> :ok
      post -> Timeline.delete_post(post)
    end
  end

  defp remove_target("thread", id) do
    case Repo.get(Red.Social.Thread, id) do
      nil -> :ok
      thread -> Discussions.delete_thread(thread)
    end
  end

  defp remove_target("listing", id) do
    case Repo.get(Red.Marketplace.Listing, id) do
      nil -> :ok
      listing -> Red.Marketplace.delete_listing(listing)
    end
  end

  defp remove_target("comment", id) do
    case Repo.get(Red.Social.Comment, id) do
      nil -> :ok
      comment -> Discussions.delete_comment(comment)
    end
  end

  defp remove_target(_, _), do: :ok

  @doc """
  Inspects Oban job counts by state and recent background jobs for AdminLive.
  """
  def oban_status do
    counts =
      from(j in Oban.Job, group_by: j.state, select: {j.state, count(j.id)})
      |> Repo.all()
      |> Map.new()

    recent =
      from(j in Oban.Job, order_by: [desc: j.inserted_at, desc: j.id], limit: 10)
      |> Repo.all()

    %{counts: counts, recent: recent}
  end
end
