defmodule Red.Messaging do
  @moduledoc """
  The Messaging context managing real-time channel & DM messages, replies,
  reactions, pinning, message search, and server-side access authorization.
  """

  import Ecto.Query, warn: false

  alias Red.Accounts.User
  alias Red.Communities
  alias Red.Communities.{Channel, ChannelMember}
  alias Red.Messaging.{Message, Reaction}
  alias Red.Notifications
  alias Red.Repo

  def subscribe(channel_id) do
    Phoenix.PubSub.subscribe(Red.PubSub, "channels:#{channel_id}")
  end

  defp broadcast({:ok, %Message{} = message}, event) do
    if Process.whereis(Red.PubSub) do
      preloaded = Repo.preload(message, [:user, [parent: :user], reactions: :user])

      Phoenix.PubSub.broadcast(
        Red.PubSub,
        "channels:#{message.channel_id}",
        {__MODULE__, event, preloaded}
      )
    end

    {:ok, message}
  end

  defp broadcast({:error, _reason} = error, _event), do: error

  def list_channels do
    Repo.all(Channel)
  end

  def get_channel!(id), do: Repo.get!(Channel, id)

  def get_channel(id) do
    case Repo.get(Channel, id) do
      nil -> {:error, :not_found}
      ch -> {:ok, ch}
    end
  end

  def create_channel(attrs) do
    %Channel{}
    |> Channel.changeset(attrs)
    |> Repo.insert()
  end

  def update_channel(%Channel{} = channel, attrs) do
    channel
    |> Channel.changeset(attrs)
    |> Repo.update()
  end

  def delete_channel(%Channel{} = channel) do
    Repo.delete(channel)
  end

  def change_channel(%Channel{} = channel, attrs \\ %{}) do
    Channel.changeset(channel, attrs)
  end

  def list_messages do
    Repo.all(Message)
  end

  @doc """
  Lists messages in `channel_id` ordered chronologically (with optional pagination).
  """
  def list_messages_by_channel(channel_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 80)
    before_id = Keyword.get(opts, :before_id)

    base =
      from(m in Message,
        where: m.channel_id == ^channel_id,
        order_by: [desc: m.inserted_at, desc: m.id],
        limit: ^limit
      )

    query =
      if is_binary(before_id) and before_id != "" do
        from(m in base, where: m.id < ^before_id)
      else
        base
      end

    query
    |> Repo.all()
    |> Enum.reverse()
    |> Repo.preload([:user, [parent: :user], reactions: :user])
  end

  @doc """
  Lists pinned messages in `channel_id` (newest first).
  """
  def list_pinned_messages(channel_id) do
    from(m in Message,
      where: m.channel_id == ^channel_id and m.is_pinned == true,
      order_by: [desc: m.inserted_at],
      preload: [:user]
    )
    |> Repo.all()
  end

  @doc """
  Searches messages within a single channel using safe `ilike`.
  """
  def search_channel_messages(channel_id, query_str) when is_binary(query_str) do
    trimmed = String.trim(query_str)

    if trimmed == "" do
      list_messages_by_channel(channel_id)
    else
      pattern = "%#{trimmed}%"

      from(m in Message,
        where: m.channel_id == ^channel_id and ilike(m.content, ^pattern),
        order_by: [asc: m.inserted_at, asc: m.id],
        limit: 50,
        preload: [:user, [parent: :user], reactions: :user]
      )
      |> Repo.all()
    end
  end

  def get_message!(id), do: Repo.get!(Message, id)

  @doc """
  Creates a message (for internal/fixture usage). Use `create_message_authorized/3` in LiveViews.
  """
  def create_message(attrs) do
    case %Message{}
         |> Message.changeset(attrs)
         |> Repo.insert()
         |> broadcast(:message_created) do
      {:ok, %Message{} = message} ->
        maybe_notify_dm_recipients(message)
        {:ok, message}

      error ->
        error
    end
  end

  @doc """
  Authorized message creation checking channel membership and write permissions.
  """
  def create_message_authorized(channel_id, %User{} = user, attrs) do
    with {:ok, channel} <- get_channel(channel_id),
         true <- Communities.can_access_channel?(channel, user.id),
         true <- Communities.can_write_in_channel?(user, channel) do
      merged =
        attrs
        |> Map.put("channel_id", channel.id)
        |> Map.put("user_id", user.id)

      with {:ok, message} <- create_message(merged) do
        Communities.mark_channel_read(channel.id, user.id)
        {:ok, message}
      end
    else
      {:error, _} = err -> err
      false -> {:error, :unauthorized}
    end
  end

  defp maybe_notify_dm_recipients(%Message{} = message) do
    with %Channel{type: :dm} <- Repo.get(Channel, message.channel_id),
         sender when not is_nil(sender) <- Repo.get(User, message.user_id) do
      recipient_ids =
        from(m in ChannelMember,
          where: m.channel_id == ^message.channel_id and m.user_id != ^message.user_id,
          select: m.user_id
        )
        |> Repo.all()

      Enum.each(recipient_ids, fn recipient_id ->
        Notifications.notify_for_event(recipient_id, :direct_message, %{
          actor_id: message.user_id,
          title: "New message from @#{sender.username}",
          body: String.slice(message.content || "", 0, 120),
          link: "/dms/#{message.channel_id}",
          dedup_key: "dm:#{message.channel_id}:#{message.user_id}"
        })
      end)
    else
      _ -> :ok
    end
  end

  def update_message(%Message{} = message, attrs) do
    message
    |> Message.changeset(attrs)
    |> Repo.update()
    |> broadcast(:message_updated)
  end

  @doc """
  Author-only message update with `edited_at` timestamp.
  """
  def update_message_authorized(message_id, user_id, attrs) do
    case Repo.get(Message, message_id) do
      nil ->
        {:error, :not_found}

      %Message{user_id: ^user_id} = message ->
        update_message(message, Map.put(attrs, :edited_at, DateTime.utc_now(:second)))

      %Message{} ->
        {:error, :unauthorized}
    end
  end

  def delete_message(%Message{} = message) do
    Repo.delete(message)
    |> broadcast(:message_deleted)
  end

  @doc """
  Author- or community-moderator-authorized message deletion.
  """
  def delete_message_authorized(message_id, %User{} = actor) do
    with %Message{} = message <- Repo.get(Message, message_id),
         %Channel{} = channel <- Repo.get(Channel, message.channel_id),
         true <-
           message.user_id == actor.id or
             (is_binary(channel.server_id) and
                Communities.can_moderate_server?(actor.id, channel.server_id)) do
      delete_message(message)
    else
      nil -> {:error, :not_found}
      false -> {:error, :unauthorized}
    end
  end

  @doc """
  Toggles `is_pinned` on a message (moderators in server channels, or DM participants).
  """
  def toggle_pin_message(message_id, %User{} = actor) do
    with %Message{} = message <- Repo.get(Message, message_id),
         %Channel{} = channel <- Repo.get(Channel, message.channel_id),
         true <- can_pin_in_channel?(actor, channel) do
      update_message(message, %{is_pinned: not message.is_pinned})
    else
      nil -> {:error, :not_found}
      false -> {:error, :unauthorized}
    end
  end

  defp can_pin_in_channel?(actor, %Channel{type: :dm} = ch) do
    Communities.can_access_channel?(ch, actor.id)
  end

  defp can_pin_in_channel?(actor, %Channel{server_id: sid}) when is_binary(sid) do
    Communities.can_moderate_server?(actor.id, sid)
  end

  defp can_pin_in_channel?(_, _), do: false

  def change_message(%Message{} = message, attrs \\ %{}) do
    Message.changeset(message, attrs)
  end

  # Reactions

  def create_reaction(attrs) do
    %Reaction{}
    |> Reaction.changeset(attrs)
    |> Repo.insert()
    |> broadcast_reaction(:reaction_created)
  end

  def delete_reaction(message_id, user_id, emoji) do
    from(r in Reaction,
      where: r.message_id == ^message_id and r.user_id == ^user_id and r.emoji == ^emoji
    )
    |> Repo.delete_all()
    |> broadcast_reaction_deleted(message_id)
  end

  def toggle_reaction(message_id, user_id, emoji) do
    query =
      from(r in Reaction,
        where: r.message_id == ^message_id and r.user_id == ^user_id and r.emoji == ^emoji
      )

    case Repo.one(query) do
      %Reaction{} -> delete_reaction(message_id, user_id, emoji)
      nil -> create_reaction(%{message_id: message_id, user_id: user_id, emoji: emoji})
    end
  end

  defp broadcast_reaction({:ok, reaction}, event) do
    if Process.whereis(Red.PubSub) do
      case Repo.get(Message, reaction.message_id) do
        %Message{channel_id: channel_id} ->
          Phoenix.PubSub.broadcast(
            Red.PubSub,
            "channels:#{channel_id}",
            {__MODULE__, event, reaction}
          )

        nil ->
          :ok
      end
    end

    {:ok, reaction}
  end

  defp broadcast_reaction({:error, _reason} = error, _event), do: error

  defp broadcast_reaction_deleted({n, _}, message_id) when n > 0 do
    if Process.whereis(Red.PubSub) do
      case Repo.get(Message, message_id) do
        %Message{channel_id: channel_id} ->
          Phoenix.PubSub.broadcast(
            Red.PubSub,
            "channels:#{channel_id}",
            {__MODULE__, :reaction_deleted, %{message_id: message_id}}
          )

        nil ->
          :ok
      end
    end

    {:ok, n}
  end

  defp broadcast_reaction_deleted(result, _), do: result
end
