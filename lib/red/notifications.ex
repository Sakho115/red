defmodule Red.Notifications do
  @moduledoc """
  Unified Notifications context with preference enforcement, block filtering,
  deduplication, and real-time PubSub delivery.
  """
  import Ecto.Query, warn: false
  alias Red.Accounts.User
  alias Red.Notifications.Notification
  alias Red.Repo

  @preference_map %{
    "follow" => "followers",
    "friend_request" => "followers",
    "friend_request_accepted" => "followers",
    "like" => "interactions",
    "reaction" => "interactions",
    "comment" => "interactions",
    "reply" => "interactions",
    "mention" => "interactions",
    "repost" => "interactions",
    "quote" => "interactions",
    "direct_message" => "messages",
    "community_invite" => "projects",
    "project_invite" => "projects",
    "project_update" => "projects",
    "achievement" => "projects"
  }

  @doc """
  Returns the list of notifications for a user (newest first).
  """
  def list_notifications(user_id, limit \\ 50) do
    Repo.all(
      from n in Notification,
        where: n.user_id == ^user_id,
        order_by: [desc: n.inserted_at, desc: n.id],
        limit: ^limit
    )
  end

  @doc """
  Gets the count of unread notifications for a user.
  """
  def get_unread_count(user_id) do
    Repo.one(
      from n in Notification,
        where: n.user_id == ^user_id and is_nil(n.read_at),
        select: count(n.id)
    ) || 0
  end

  @doc """
  Creates a notification and broadcasts it via PubSub.
  """
  def notify(user_id, title, body, type, metadata \\ %{}, opts \\ []) do
    attrs = %{
      user_id: user_id,
      title: title,
      body: body,
      type: to_string(type),
      link: Keyword.get(opts, :link),
      dedup_key: Keyword.get(opts, :dedup_key),
      metadata: metadata || %{}
    }

    %Notification{}
    |> Notification.changeset(attrs)
    |> Repo.insert()
    |> broadcast(:notification_created)
  end

  @doc """
  Dispatches a preference-aware, block-safe, deduplicated notification for `event_type`.
  Returns `{:ok, %Notification{}}` when created, or `{:ok, atom}` when skipped.
  """
  def notify_for_event(recipient_id, event_type, attrs \\ %{})
      when is_binary(recipient_id) do
    type_str = to_string(event_type)
    actor_id = Map.get(attrs, :actor_id) || Map.get(attrs, "actor_id")
    dedup_key = Map.get(attrs, :dedup_key) || Map.get(attrs, "dedup_key")
    title = Map.get(attrs, :title) || Map.get(attrs, "title") || default_title(type_str)
    body = Map.get(attrs, :body) || Map.get(attrs, "body")
    link = Map.get(attrs, :link) || Map.get(attrs, "link")
    metadata = Map.get(attrs, :metadata) || Map.get(attrs, "metadata") || %{}

    cond do
      is_binary(actor_id) and actor_id == recipient_id ->
        {:ok, :self_skipped}

      is_binary(actor_id) and Red.Social.blocked_between?(recipient_id, actor_id) ->
        {:ok, :blocked_skipped}

      true ->
        case Repo.get(User, recipient_id) do
          %User{suspended_at: nil} = user ->
            if category_enabled?(user, type_str) and
                 not duplicate_recent?(recipient_id, dedup_key) do
              notify(recipient_id, title, body, type_str, metadata,
                link: link,
                dedup_key: dedup_key
              )
            else
              {:ok, :skipped_or_deduplicated}
            end

          _ ->
            {:ok, :recipient_unavailable}
        end
    end
  end

  @doc """
  Marks a notification as read. When `user_id` is passed, enforces ownership.
  """
  def mark_as_read(notification_id, user_id \\ nil) do
    query =
      if is_binary(user_id) do
        from(n in Notification, where: n.id == ^notification_id and n.user_id == ^user_id)
      else
        from(n in Notification, where: n.id == ^notification_id)
      end

    case Repo.one(query) do
      nil ->
        {:error, :not_found}

      notification ->
        notification
        |> Notification.changeset(%{read_at: DateTime.utc_now()})
        |> Repo.update()
        |> broadcast(:notification_updated)
    end
  end

  @doc """
  Marks all notifications as read for a user.
  """
  def mark_all_as_read(user_id) do
    now = DateTime.utc_now(:second)

    from(n in Notification, where: n.user_id == ^user_id and is_nil(n.read_at))
    |> Repo.update_all(set: [read_at: now, updated_at: now])

    if Process.whereis(Red.PubSub) do
      Phoenix.PubSub.broadcast(Red.PubSub, "notifications:#{user_id}", :notifications_cleared)
    end

    :ok
  end

  defp category_enabled?(%User{settings: settings}, type_str) do
    case Map.get(@preference_map, type_str) do
      nil ->
        true

      pref_key ->
        prefs = get_in(settings || %{}, ["notifications"]) || %{}
        Map.get(prefs, pref_key, true) != false
    end
  end

  defp duplicate_recent?(_user_id, nil), do: false
  defp duplicate_recent?(_user_id, ""), do: false

  defp duplicate_recent?(user_id, dedup_key) do
    cutoff = DateTime.add(DateTime.utc_now(:second), -900, :second)

    Repo.exists?(
      from(n in Notification,
        where:
          n.user_id == ^user_id and
            n.dedup_key == ^dedup_key and
            n.inserted_at > ^cutoff and
            is_nil(n.read_at)
      )
    )
  end

  defp default_title("follow"), do: "New follower"
  defp default_title("friend_request"), do: "New friend request"
  defp default_title("friend_request_accepted"), do: "Friend request accepted"
  defp default_title("like"), do: "Post liked"
  defp default_title("reaction"), do: "New reaction"
  defp default_title("comment"), do: "New comment"
  defp default_title("reply"), do: "New reply"
  defp default_title("mention"), do: "You were mentioned"
  defp default_title("repost"), do: "Post reposted"
  defp default_title("quote"), do: "Post quoted"
  defp default_title("direct_message"), do: "New direct message"
  defp default_title("community_invite"), do: "Community invitation"
  defp default_title("project_invite"), do: "Project invitation"
  defp default_title("project_update"), do: "Project update"
  defp default_title("moderation"), do: "Moderation update"
  defp default_title("announcement"), do: "Platform announcement"
  defp default_title("security_alert"), do: "Security alert"
  defp default_title(_), do: "Notification"

  defp broadcast({:ok, notification} = result, event) do
    if Process.whereis(Red.PubSub) do
      Phoenix.PubSub.broadcast(
        Red.PubSub,
        "notifications:#{notification.user_id}",
        {__MODULE__, event, notification}
      )
    end

    result
  end

  defp broadcast(result, _), do: result

  @doc """
  Subscribes the caller to a user's notifications.
  """
  def subscribe(user_id) do
    Phoenix.PubSub.subscribe(Red.PubSub, "notifications:#{user_id}")
  end
end
