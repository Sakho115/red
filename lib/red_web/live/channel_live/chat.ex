defmodule RedWeb.ChannelLive.Chat do
  @moduledoc """
  Real-time channel and DM chat LiveView with server-side channel membership
  enforcement, ownership/moderator authorization, pinned messages, message search,
  DM request acceptance, attachments, Presence, and light/dark theme support.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Communities
  alias Red.Messaging
  alias Red.Messaging.Message
  alias Red.Repo
  alias RedWeb.Presence

  @impl true
  def mount(_params, %{"channel_id" => channel_id, "current_user_id" => current_user_id}, socket) do
    with {:ok, user} <- Accounts.get(current_user_id),
         {:ok, channel} <- Messaging.get_channel(channel_id),
         true <- Communities.can_access_channel?(channel, user.id) do
      if connected?(socket) do
        Messaging.subscribe(to_string(channel.id))
        Phoenix.PubSub.subscribe(Red.PubSub, "typing:#{channel.id}")
        Phoenix.PubSub.subscribe(Red.PubSub, "channel:presence:#{channel.id}")

        Presence.track(self(), "channel:presence:#{channel.id}", to_string(user.id), %{
          username: user.username
        })
      end

      _ = Communities.mark_channel_read(channel.id, user.id)
      channel = Repo.preload(channel, [:members, :server])
      raw_messages = Messaging.list_messages_by_channel(channel.id, limit: 60)
      messages = annotate_messages(raw_messages)

      oldest_id =
        case raw_messages do
          [first | _] -> first.id
          [] -> nil
        end

      online_ids =
        if connected?(socket) do
          Presence.list("channel:presence:#{channel.id}") |> Map.keys()
        else
          [to_string(user.id)]
        end

      {:ok,
       socket
       |> assign(:forbidden?, false)
       |> assign(:current_user, user)
       |> assign(:active_channel, channel)
       |> assign(:can_write?, Communities.can_write_in_channel?(user, channel))
       |> assign(:pinned_messages, Messaging.list_pinned_messages(channel.id))
       |> assign(:show_pinned?, false)
       |> assign(:search_query, "")
       |> assign(:searching?, false)
       |> assign(:oldest_message_id, oldest_id)
       |> assign(:online_user_ids, online_ids)
       |> assign(:form, to_form(%{"content" => ""}, as: :msg))
       |> assign(:typing_users, %{})
       |> assign(:replying_to, nil)
       |> assign(:editing_id, nil)
       |> assign(:edit_form, nil)
       |> assign(:last_message_meta, last_meta(raw_messages))
       |> allow_upload(:attachment,
         accept: ~w(.png .jpg .jpeg .webp .pdf .txt .md),
         max_entries: 1,
         max_file_size: 5_000_000
       )
       |> stream(:messages, messages, reset: true), layout: false}
    else
      _ ->
        {:ok,
         socket
         |> assign(:forbidden?, true)
         |> assign(:active_channel, nil), layout: false}
    end
  end

  @impl true
  def handle_event("send_message", %{"content" => content}, socket) do
    do_send_message(socket, content)
  end

  def handle_event("send_message", %{"msg" => %{"content" => content}}, socket) do
    do_send_message(socket, content)
  end

  def handle_event("edit_message", %{"id" => id}, socket) do
    if socket.assigns.forbidden? do
      {:noreply, socket}
    else
      message = Messaging.get_message!(id)

      if message.user_id == socket.assigns.current_user.id do
        {:noreply,
         assign(socket, editing_id: id, edit_form: to_form(%{"content" => message.content}))}
      else
        {:noreply, put_flash(socket, :error, "You can only edit your own messages.")}
      end
    end
  end

  def handle_event("save_edit", %{"content" => content}, socket) do
    user = socket.assigns.current_user

    case Messaging.update_message_authorized(socket.assigns.editing_id, user.id, %{
           content: content
         }) do
      {:ok, updated} ->
        preloaded = Repo.preload(updated, [:user, [parent: :user], reactions: :user])

        {:noreply,
         socket
         |> stream_insert(:messages, preloaded)
         |> assign(editing_id: nil, edit_form: nil)}

      {:error, :unauthorized} ->
        {:noreply,
         socket
         |> assign(editing_id: nil, edit_form: nil)
         |> put_flash(:error, "You are not authorized to edit this message.")}

      {:error, changeset} ->
        {:noreply, assign(socket, edit_form: to_form(changeset))}
    end
  end

  def handle_event("cancel_edit", _, socket) do
    {:noreply, assign(socket, editing_id: nil, edit_form: nil)}
  end

  def handle_event("delete_message", %{"id" => id}, socket) do
    case Messaging.delete_message_authorized(id, socket.assigns.current_user) do
      {:ok, deleted} ->
        {:noreply, stream_delete(socket, :messages, deleted)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "You are not authorized to delete this message.")}
    end
  end

  def handle_event("toggle_pin", %{"id" => id}, socket) do
    case Messaging.toggle_pin_message(id, socket.assigns.current_user) do
      {:ok, updated} ->
        preloaded = Repo.preload(updated, [:user, [parent: :user], reactions: :user])
        pinned = Messaging.list_pinned_messages(socket.assigns.active_channel.id)
        notice = if updated.is_pinned, do: "Message pinned.", else: "Message unpinned."

        {:noreply,
         socket
         |> stream_insert(:messages, preloaded)
         |> assign(:pinned_messages, pinned)
         |> put_flash(:info, notice)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Moderator permission required to pin messages.")}
    end
  end

  def handle_event("toggle_pinned_drawer", _params, socket) do
    {:noreply, assign(socket, :show_pinned?, !socket.assigns.show_pinned?)}
  end

  def handle_event("search_messages", %{"q" => q}, socket) do
    channel_id = socket.assigns.active_channel.id
    trimmed = String.trim(q)

    results =
      if trimmed == "" do
        Messaging.list_messages_by_channel(channel_id, limit: 60)
      else
        Messaging.search_channel_messages(channel_id, trimmed)
      end

    {:noreply,
     socket
     |> assign(:search_query, q)
     |> assign(:searching?, trimmed != "")
     |> stream(:messages, annotate_messages(results), reset: true)}
  end

  def handle_event("load_older", _params, socket) do
    oldest = socket.assigns.oldest_message_id

    if is_binary(oldest) do
      channel_id = socket.assigns.active_channel.id
      older = Messaging.list_messages_by_channel(channel_id, before_id: oldest, limit: 40)

      case older do
        [] ->
          {:noreply, assign(socket, :oldest_message_id, nil)}

        list ->
          all_loaded = annotate_messages(list)
          new_oldest = List.first(list).id

          socket =
            Enum.reduce(Enum.reverse(all_loaded), socket, fn msg, acc ->
              stream_insert(acc, :messages, msg, at: 0)
            end)

          {:noreply, assign(socket, :oldest_message_id, new_oldest)}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("accept_dm_request", _params, socket) do
    ch = socket.assigns.active_channel
    user = socket.assigns.current_user

    case Communities.accept_dm_request(ch.id, user.id) do
      {:ok, updated} ->
        updated = Repo.preload(updated, [:members, :server])

        {:noreply,
         socket
         |> assign(:active_channel, updated)
         |> assign(:can_write?, true)
         |> put_flash(:info, "Message request accepted.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not accept request.")}
    end
  end

  def handle_event("decline_dm_request", _params, socket) do
    ch = socket.assigns.active_channel
    user = socket.assigns.current_user

    case Communities.decline_dm_request(ch.id, user.id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Message request declined.")
         |> push_navigate(to: ~p"/dms")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not decline request.")}
    end
  end

  def handle_event("set_reply", %{"id" => id}, socket) do
    message = Messaging.get_message!(id) |> Repo.preload(:user)
    {:noreply, assign(socket, replying_to: message)}
  end

  def handle_event("cancel_reply", _, socket) do
    {:noreply, assign(socket, replying_to: nil)}
  end

  def handle_event("cancel_attachment", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :attachment, ref)}
  end

  def handle_event("toggle_reaction", %{"id" => id, "emoji" => emoji}, socket) do
    user_id = socket.assigns.current_user.id

    if not socket.assigns.forbidden? do
      _ = Messaging.toggle_reaction(id, user_id, emoji)
    end

    {:noreply, socket}
  end

  def handle_event("typing_started", _, socket), do: {:noreply, socket}

  def handle_event("typing", params, socket) do
    content = Map.get(params, "content", "")

    if connected?(socket) and not socket.assigns.forbidden? and String.trim(content) != "" do
      user = socket.assigns.current_user

      Phoenix.PubSub.broadcast(
        Red.PubSub,
        "typing:#{socket.assigns.active_channel.id}",
        {:typing, {user.id, user.display_name || user.username}}
      )
    end

    {:noreply, socket}
  end

  # PubSub Handlers

  @impl true
  def handle_info({Messaging, :message_created, message}, socket) do
    ch = socket.assigns.active_channel

    if ch && to_string(message.channel_id) == to_string(ch.id) do
      _ = Communities.mark_channel_read(ch.id, socket.assigns.current_user.id)
      {:noreply, push_message_to_stream(socket, message)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({Messaging, :message_updated, message}, socket) do
    ch = socket.assigns.active_channel

    if ch && to_string(message.channel_id) == to_string(ch.id) do
      {:noreply,
       socket
       |> assign(:pinned_messages, Messaging.list_pinned_messages(ch.id))
       |> stream_insert(:messages, message)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({Messaging, :message_deleted, message}, socket) do
    {:noreply, stream_delete(socket, :messages, message)}
  end

  def handle_info({Messaging, :reaction_created, reaction}, socket) do
    reload_message_into_stream(socket, reaction.message_id)
  end

  def handle_info({Messaging, :reaction_deleted, %{message_id: msg_id}}, socket) do
    reload_message_into_stream(socket, msg_id)
  end

  def handle_info(%{event: "presence_diff"}, socket) do
    ch = socket.assigns.active_channel

    if ch do
      online = Presence.list("channel:presence:#{ch.id}") |> Map.keys()
      {:noreply, assign(socket, :online_user_ids, online)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:typing, {user_id, display_name}}, socket) do
    if user_id == socket.assigns.current_user.id do
      {:noreply, socket}
    else
      Process.send_after(self(), {:stop_typing, user_id}, 3000)

      {:noreply,
       assign(socket, typing_users: Map.put(socket.assigns.typing_users, user_id, display_name))}
    end
  end

  def handle_info({:stop_typing, user_id}, socket) do
    {:noreply, assign(socket, typing_users: Map.delete(socket.assigns.typing_users, user_id))}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  defp reload_message_into_stream(socket, msg_id) do
    case Repo.get(Message, msg_id) do
      nil ->
        {:noreply, socket}

      msg ->
        preloaded = Repo.preload(msg, [:user, [parent: :user], reactions: :user])
        {:noreply, stream_insert(socket, :messages, preloaded)}
    end
  end

  defp do_send_message(socket, content) do
    if socket.assigns.forbidden? do
      {:noreply, socket}
    else
      trimmed = String.trim(content || "")
      uploaded = consume_chat_attachment(socket)
      attachments = if uploaded != [], do: %{"files" => uploaded}, else: %{}
      link_preview = extract_link_preview(trimmed)

      if trimmed == "" and uploaded == [] do
        {:noreply, socket}
      else
        body = if trimmed == "", do: "Shared an attachment", else: trimmed

        attrs = %{
          "content" => body,
          "parent_id" => socket.assigns.replying_to && socket.assigns.replying_to.id,
          "attachments" => attachments,
          "link_preview" => link_preview
        }

        case Messaging.create_message_authorized(
               socket.assigns.active_channel.id,
               socket.assigns.current_user,
               attrs
             ) do
          {:ok, message} ->
            {:noreply,
             socket
             |> push_message_to_stream(message)
             |> assign(form: to_form(%{"content" => ""}, as: :msg), replying_to: nil)}

          {:error, :unauthorized} ->
            {:noreply,
             put_flash(socket, :error, "You do not have permission to post in this channel.")}

          {:error, _} ->
            {:noreply, put_flash(socket, :error, "Message could not be sent.")}
        end
      end
    end
  end

  defp consume_chat_attachment(socket) do
    upload_dir = Path.join(:code.priv_dir(:red), "static/uploads")
    File.mkdir_p!(upload_dir)

    consume_uploaded_entries(socket, :attachment, fn %{path: tmp_path}, entry ->
      ext = Path.extname(entry.client_name) |> String.downcase()
      ext = if ext in ~w(.png .jpg .jpeg .webp .pdf .txt .md), do: ext, else: ".bin"
      filename = "chat_#{Ecto.ULID.generate()}#{ext}"
      File.cp!(tmp_path, Path.join(upload_dir, filename))
      {:ok, %{"url" => "/uploads/#{filename}", "name" => entry.client_name}}
    end)
  end

  defp extract_link_preview(content) do
    case Regex.run(~r/(https?:\/\/[^\s]+)/, content) do
      [url | _] ->
        uri = URI.parse(url)
        %{"url" => url, "host" => uri.host || url}

      _ ->
        nil
    end
  end

  defp annotate_messages(messages) do
    messages
    |> Enum.map_reduce(nil, fn msg, last_msg ->
      continuous? =
        last_msg && last_msg.user_id == msg.user_id &&
          DateTime.diff(msg.inserted_at, last_msg.inserted_at) < 300 &&
          Date.diff(DateTime.to_date(msg.inserted_at), DateTime.to_date(last_msg.inserted_at)) ==
            0

      new_day? =
        is_nil(last_msg) ||
          Date.diff(DateTime.to_date(msg.inserted_at), DateTime.to_date(last_msg.inserted_at)) !=
            0

      {msg |> Map.put(:continuous?, continuous? && !new_day?) |> Map.put(:new_day?, new_day?),
       msg}
    end)
    |> elem(0)
  end

  defp push_message_to_stream(socket, %Message{} = message) do
    ch = socket.assigns.active_channel
    last_meta = socket.assigns.last_message_meta

    cond do
      is_nil(ch) or to_string(message.channel_id) != to_string(ch.id) ->
        socket

      last_meta && last_meta[:id] == message.id ->
        socket

      true ->
        preloaded =
          if Ecto.assoc_loaded?(message.user) do
            message
          else
            Repo.preload(message, [:user, [parent: :user], reactions: :user])
          end

        continuous? =
          last_meta && last_meta.user_id == preloaded.user_id &&
            DateTime.diff(preloaded.inserted_at, last_meta.inserted_at) < 300

        annotated = Map.put(preloaded, :continuous?, continuous?)

        socket
        |> stream_insert(:messages, annotated)
        |> assign(
          last_message_meta: %{
            id: preloaded.id,
            user_id: preloaded.user_id,
            inserted_at: preloaded.inserted_at
          }
        )
    end
  end

  defp last_meta([]), do: nil

  defp last_meta(messages) do
    last = List.last(messages)
    %{id: last.id, user_id: last.user_id, inserted_at: last.inserted_at}
  end

  defp format_date(date) do
    today = Date.utc_today()
    date_val = DateTime.to_date(date)

    cond do
      date_val == today -> "Today"
      Date.diff(today, date_val) == 1 -> "Yesterday"
      true -> Calendar.strftime(date, "%B %d, %Y")
    end
  end

  defp channel_title(%{type: :dm, dm_kind: "group", name: name}, _current_user_id) do
    name || "Group Chat"
  end

  defp channel_title(%{type: :dm, members: members}, current_user_id) do
    case Enum.find(members || [], &(&1.id != current_user_id)) do
      %{display_name: dn} when is_binary(dn) and dn != "" -> dn
      %{username: u} -> "@#{u}"
      _ -> "Direct message"
    end
  end

  defp channel_title(%{name: name}, _), do: "##{name}"

  defp display_sender(%{display_name: dn}) when is_binary(dn) and dn != "", do: dn
  defp display_sender(%{username: u}), do: u
  defp display_sender(_), do: "Member"

  @impl true
  def render(assigns) do
    ~H"""
    <%= if @forbidden? or is_nil(@active_channel) do %>
      <div
        id="channel-access-denied"
        class="flex-1 flex flex-col items-center justify-center p-10 text-center bg-[var(--color-bg)] text-[var(--color-text)]"
      >
        <div class="w-12 h-12 rounded-full bg-[var(--color-surface-alt)] flex items-center justify-center mb-3">
          <.icon name="hero-lock-closed" class="w-6 h-6 text-[var(--color-text-subtle)]" />
        </div>
        <h2 class="text-lg font-semibold">Channel unavailable</h2>
        <p class="mt-1 text-sm text-[var(--color-text-muted)] max-w-sm">
          You do not have access to view this conversation or channel.
        </p>
      </div>
    <% else %>
      <div class="flex-1 flex flex-col min-w-0 bg-[var(--color-bg)] text-[var(--color-text)] overflow-hidden relative h-full">
        <%!-- Header --%>
        <header class="h-14 shrink-0 flex items-center justify-between gap-3 px-4 bg-[var(--color-surface)] border-b border-[var(--color-border)]">
          <div class="flex items-center gap-2 min-w-0">
            <.icon
              name={
                if(@active_channel.type == :dm,
                  do: "hero-chat-bubble-left-right",
                  else: "hero-hashtag"
                )
              }
              class="w-5 h-5 text-[var(--color-text-subtle)] shrink-0"
            />
            <h2 class="font-semibold text-sm sm:text-base truncate">
              {channel_title(@active_channel, @current_user.id)}
            </h2>
            <span class="hidden sm:inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[11px] bg-[var(--color-success-soft)] text-[var(--color-success)]">
              {length(@online_user_ids)} online
            </span>
          </div>

          <div class="flex items-center gap-2">
            <form phx-change="search_messages" phx-submit="search_messages" id="channel-search-form">
              <input
                type="search"
                name="q"
                value={@search_query}
                placeholder="Search messages..."
                class="red-input text-xs py-1.5 px-2.5 w-36 sm:w-48"
              />
            </form>

            <button
              type="button"
              id="toggle-pinned-btn"
              phx-click="toggle_pinned_drawer"
              class="red-btn-secondary px-2.5 py-1.5 text-xs inline-flex items-center gap-1 cursor-pointer"
            >
              <.icon name="hero-bookmark" class="w-3.5 h-3.5" />
              <span>{length(@pinned_messages)}</span>
            </button>
          </div>
        </header>

        <%= if @show_pinned? do %>
          <div
            id="pinned-messages-panel"
            class="px-4 py-3 bg-[var(--color-surface-alt)] border-b border-[var(--color-border)] space-y-2 max-h-48 overflow-y-auto"
          >
            <div class="flex items-center justify-between text-xs font-semibold">
              <span>Pinned Messages</span>
              <button
                type="button"
                phx-click="toggle_pinned_drawer"
                class="text-[var(--color-text-subtle)] hover:text-[var(--color-text)] cursor-pointer"
              >
                Close
              </button>
            </div>
            <%= if @pinned_messages == [] do %>
              <p class="text-xs text-[var(--color-text-subtle)]">No pinned messages yet.</p>
            <% else %>
              <%= for pin <- @pinned_messages do %>
                <div class="red-surface rounded-lg p-2.5 text-xs flex justify-between gap-2">
                  <div>
                    <span class="font-semibold">{display_sender(pin.user)}:</span>
                    <span class="text-[var(--color-text-muted)] ml-1">{pin.content}</span>
                  </div>
                </div>
              <% end %>
            <% end %>
          </div>
        <% end %>

        <%= if @active_channel.type == :dm && @active_channel.request_status == "pending" do %>
          <div
            id="dm-request-banner"
            class="px-4 py-3 bg-[var(--color-warning-soft)] border-b border-[var(--color-border)] flex flex-wrap items-center justify-between gap-3 text-xs"
          >
            <%= if @active_channel.initiator_id != @current_user.id do %>
              <span class="font-medium text-[var(--color-text)]">
                Message request: accept to continue chatting or decline to hide.
              </span>
              <div class="flex items-center gap-2">
                <button
                  type="button"
                  id="accept-dm-request-btn"
                  phx-click="accept_dm_request"
                  class="red-btn-primary px-3 py-1.5 text-xs cursor-pointer"
                >
                  Accept
                </button>
                <button
                  type="button"
                  id="decline-dm-request-btn"
                  phx-click="decline_dm_request"
                  class="red-btn-secondary px-3 py-1.5 text-xs cursor-pointer"
                >
                  Decline
                </button>
              </div>
            <% else %>
              <span class="text-[var(--color-text-muted)]">
                Message request pending recipient acceptance.
              </span>
            <% end %>
          </div>
        <% end %>

        <%!-- Scrollable Messages --%>
        <div
          class="flex-1 overflow-y-auto px-4 py-3 space-y-1"
          id={"chat-messages-container-#{@active_channel.id}"}
          phx-hook="SmartScroll"
          data-at-bottom="true"
        >
          <%= if @oldest_message_id && not @searching? do %>
            <div class="text-center pb-2">
              <button
                type="button"
                phx-click="load_older"
                class="text-xs font-medium text-[var(--color-primary)] hover:underline cursor-pointer"
              >
                Load older messages
              </button>
            </div>
          <% end %>

          <div
            id={"chat-messages-#{@active_channel.id}"}
            phx-update="stream"
            class="space-y-1"
          >
            <div
              :for={{dom_id, message} <- @streams.messages}
              id={dom_id}
              class={[
                "group relative flex items-start gap-3 px-3 py-1.5 rounded-lg hover:bg-[var(--color-surface-alt)] transition-colors",
                if(Map.get(message, :continuous?), do: "pt-0.5", else: "pt-2")
              ]}
            >
              <div class="w-8 shrink-0">
                <%= if !Map.get(message, :continuous?) do %>
                  <div class="w-8 h-8 rounded-full bg-[var(--color-primary-soft)] text-[var(--color-primary)] flex items-center justify-center font-semibold text-xs border border-[var(--color-border)]">
                    {String.at(display_sender(message.user), 0) |> String.upcase()}
                  </div>
                <% else %>
                  <span class="text-[10px] text-[var(--color-text-subtle)] opacity-0 group-hover:opacity-100">
                    {Calendar.strftime(message.inserted_at, "%H:%M")}
                  </span>
                <% end %>
              </div>

              <div class="flex-1 min-w-0">
                <%= if !Map.get(message, :continuous?) do %>
                  <%= if message.parent do %>
                    <div class="flex items-center gap-1.5 text-[11px] text-[var(--color-text-subtle)] mb-0.5">
                      <span>Replying to @{message.parent.user.username}:</span>
                      <span class="truncate italic">{message.parent.content}</span>
                    </div>
                  <% end %>

                  <div class="flex items-baseline gap-2">
                    <span class="text-sm font-semibold text-[var(--color-text)]">
                      {display_sender(message.user)}
                    </span>
                    <span class="text-[11px] text-[var(--color-text-subtle)]">
                      @{message.user.username} · {format_date(message.inserted_at)} {Calendar.strftime(
                        message.inserted_at,
                        "%H:%M"
                      )}
                    </span>
                    <%= if message.edited_at do %>
                      <span class="text-[10px] text-[var(--color-text-subtle)]">(edited)</span>
                    <% end %>
                    <%= if message.is_pinned do %>
                      <span class="text-[10px] font-medium text-[var(--color-primary)]">Pinned</span>
                    <% end %>
                  </div>
                <% end %>

                <%= if @editing_id == to_string(message.id) do %>
                  <.form
                    for={@edit_form}
                    id="edit-message-form"
                    phx-submit="save_edit"
                    class="mt-1 flex gap-2"
                  >
                    <input
                      type="text"
                      name="content"
                      value={@edit_form[:content].value}
                      class="red-input text-sm py-1 px-2.5 flex-1"
                    />
                    <button type="submit" class="red-btn-primary px-3 py-1 text-xs cursor-pointer">
                      Save
                    </button>
                    <button
                      type="button"
                      phx-click="cancel_edit"
                      class="red-btn-secondary px-3 py-1 text-xs cursor-pointer"
                    >
                      Cancel
                    </button>
                  </.form>
                <% else %>
                  <p class="text-sm text-[var(--color-text)] leading-relaxed break-words">
                    {message.content}
                  </p>
                <% end %>

                <%= if is_list(get_in(message.attachments || %{}, ["files"])) do %>
                  <div class="mt-1.5 flex flex-wrap gap-2">
                    <%= for file <- get_in(message.attachments, ["files"]) do %>
                      <a
                        href={file["url"]}
                        target="_blank"
                        rel="noopener noreferrer"
                        class="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg bg-[var(--color-surface)] border border-[var(--color-border)] text-xs text-[var(--color-primary)] hover:underline"
                      >
                        <.icon name="hero-paper-clip" class="w-3.5 h-3.5" />
                        <span>{file["name"] || "Attachment"}</span>
                      </a>
                    <% end %>
                  </div>
                <% end %>

                <%= if message.link_preview && message.link_preview["url"] do %>
                  <a
                    href={message.link_preview["url"]}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="mt-1.5 block max-w-md rounded-lg border border-[var(--color-border)] bg-[var(--color-surface)] p-2 text-xs hover:border-[var(--color-primary)]"
                  >
                    <span class="font-medium text-[var(--color-accent)] block truncate">
                      {message.link_preview["host"]}
                    </span>
                    <span class="text-[var(--color-text-subtle)] truncate block">
                      {message.link_preview["url"]}
                    </span>
                  </a>
                <% end %>

                <.message_reactions message={message} current_user={@current_user} />
              </div>

              <div class="flex items-center gap-1 opacity-0 group-hover:opacity-100 focus-within:opacity-100 transition-opacity">
                <%= for emoji <- ["👍", "❤️", "🚀"] do %>
                  <button
                    type="button"
                    phx-click="toggle_reaction"
                    phx-value-id={message.id}
                    phx-value-emoji={emoji}
                    class="px-1.5 py-1 rounded hover:bg-[var(--color-surface)] text-xs cursor-pointer"
                  >
                    {emoji}
                  </button>
                <% end %>
                <button
                  type="button"
                  phx-click="set_reply"
                  phx-value-id={message.id}
                  aria-label="Reply"
                  class="p-1 text-[var(--color-text-subtle)] hover:text-[var(--color-text)] cursor-pointer"
                >
                  <.icon name="hero-arrow-uturn-left" class="w-3.5 h-3.5" />
                </button>
                <button
                  type="button"
                  phx-click="toggle_pin"
                  phx-value-id={message.id}
                  aria-label="Pin message"
                  class="p-1 text-[var(--color-text-subtle)] hover:text-[var(--color-primary)] cursor-pointer"
                >
                  <.icon name="hero-bookmark" class="w-3.5 h-3.5" />
                </button>
                <%= if message.user_id == @current_user.id do %>
                  <button
                    type="button"
                    phx-click="edit_message"
                    phx-value-id={message.id}
                    aria-label="Edit message"
                    class="p-1 text-[var(--color-text-subtle)] hover:text-[var(--color-text)] cursor-pointer"
                  >
                    <.icon name="hero-pencil" class="w-3.5 h-3.5" />
                  </button>
                <% end %>
                <button
                  type="button"
                  phx-click="delete_message"
                  phx-value-id={message.id}
                  aria-label="Delete message"
                  class="p-1 text-[var(--color-text-subtle)] hover:text-[var(--color-danger)] cursor-pointer"
                >
                  <.icon name="hero-trash" class="w-3.5 h-3.5" />
                </button>
              </div>
            </div>
          </div>
        </div>

        <%!-- Composer --%>
        <div class="px-4 py-3 bg-[var(--color-surface)] border-t border-[var(--color-border)] space-y-2 shrink-0">
          <%= if map_size(@typing_users) > 0 do %>
            <p class="text-[11px] text-[var(--color-text-subtle)] italic">
              {Map.values(@typing_users) |> Enum.join(", ")} typing...
            </p>
          <% end %>

          <%= if @replying_to do %>
            <div class="px-3 py-1.5 rounded-lg bg-[var(--color-surface-alt)] flex items-center justify-between text-xs">
              <span class="truncate text-[var(--color-text-muted)]">
                Replying to @{@replying_to.user.username}: {@replying_to.content}
              </span>
              <button
                type="button"
                phx-click="cancel_reply"
                class="text-[var(--color-text-subtle)] cursor-pointer"
              >
                Cancel
              </button>
            </div>
          <% end %>

          <%= if @can_write? do %>
            <.form
              for={@form}
              id="channel-message-form"
              phx-submit="send_message"
              phx-change="typing"
              class="space-y-2"
            >
              <div class="flex items-center gap-2">
                <label class="red-btn-secondary px-2.5 py-2 text-xs cursor-pointer shrink-0">
                  <.icon name="hero-paper-clip" class="w-4 h-4" />
                  <.live_file_input upload={@uploads.attachment} class="hidden" />
                </label>
                <input
                  type="text"
                  name="content"
                  value={@form[:content].value}
                  placeholder={"Message #{channel_title(@active_channel, @current_user.id)}"}
                  autocomplete="off"
                  class="red-input flex-1 text-sm py-2 px-3"
                />
                <button type="submit" class="red-btn-primary px-4 py-2 text-sm cursor-pointer">
                  Send
                </button>
              </div>
              <%= for entry <- @uploads.attachment.entries do %>
                <div class="flex items-center justify-between text-xs px-2 py-1 rounded bg-[var(--color-surface-alt)]">
                  <span>{entry.client_name}</span>
                  <button
                    type="button"
                    phx-click="cancel_attachment"
                    phx-value-ref={entry.ref}
                    class="text-[var(--color-danger)] cursor-pointer"
                  >
                    Remove
                  </button>
                </div>
              <% end %>
            </.form>
          <% else %>
            <p class="text-xs text-[var(--color-text-subtle)] py-1">
              Read-only channel. Join the community or wait for moderator permissions to post.
            </p>
          <% end %>
        </div>
      </div>
    <% end %>
    """
  end

  def message_reactions(assigns) do
    ~H"""
    <%= if not Enum.empty?(@message.reactions) do %>
      <div class="flex flex-wrap gap-1.5 mt-1.5">
        <%= for {emoji, reactions} <- Enum.group_by(@message.reactions, & &1.emoji) do %>
          <% user_reacted = Enum.any?(reactions, &(&1.user_id == @current_user.id)) %>
          <button
            type="button"
            phx-click="toggle_reaction"
            phx-value-id={@message.id}
            phx-value-emoji={emoji}
            class={[
              "px-2 py-0.5 rounded-full flex items-center gap-1 text-xs border cursor-pointer transition-colors",
              if(user_reacted,
                do:
                  "bg-[var(--color-primary-soft)] border-[var(--color-primary)] text-[var(--color-primary)]",
                else:
                  "bg-[var(--color-surface)] border-[var(--color-border)] text-[var(--color-text-muted)]"
              )
            ]}
          >
            <span>{emoji}</span>
            <span>{length(reactions)}</span>
          </button>
        <% end %>
      </div>
    <% end %>
    """
  end
end
