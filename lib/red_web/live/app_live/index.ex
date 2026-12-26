defmodule RedWeb.AppLive.Index do
  @moduledoc """
  Unified workspace LiveView handling Communities (`/s/:server_id`, `/s/:server_id/c/:channel_id`),
  Direct & Group Messages (`/dms`, `/dms/:id`), and nested Projects/Discussions workspaces.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Communities
  alias Red.Communities.Server
  alias Red.Notifications
  alias RedWeb.DesignSystem

  @allowed_modals %{
    "create_server" => :create_server,
    "create_channel" => :create_channel,
    "invite" => :invite,
    "server_settings" => :server_settings,
    "report_community" => :report_community
  }

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user
    servers = Communities.list_user_servers(user.id)

    {:ok,
     socket
     |> assign(:page_title, "Workspace")
     |> assign(:servers, servers)
     |> assign(:active_server_id, nil)
     |> assign(:active_channel_id, nil)
     |> assign(:active_dm_id, nil)
     |> assign(:current_view_type, :home)
     |> assign(:active_server, nil)
     |> assign(:server_forbidden?, false)
     |> assign(:server_settings_form, nil)
     |> assign(:active_channel, nil)
     |> assign(:categories, [])
     |> assign(:members, [])
     |> assign(:current_member, nil)
     |> assign(:can_moderate?, false)
     |> assign(:membership_requests, [])
     |> assign(:dm_entries, [])
     |> assign(:dms, [])
     |> assign(:threads, [])
     |> assign(:projects, [])
     |> assign(:generated_invite, nil)
     |> assign(:active_modal, nil)
     |> assign(:nested_action, nil)
     |> assign(:nested_params, %{})
     |> assign(:unread_count, Notifications.get_unread_count(user.id))
     |> assign(
       :create_server_form,
       to_form(Communities.change_server(%Server{owner_id: user.id}))
     )
     |> assign(
       :create_channel_form,
       to_form(%{"name" => "", "type" => "general_chat", "topic" => ""}, as: :channel)
     )
     |> assign(:dm_start_form, to_form(%{"username" => ""}, as: :dm))
     |> assign(:group_dm_form, to_form(%{"name" => "", "usernames" => ""}, as: :group_dm))
     |> assign(:report_form, to_form(%{"reason" => ""}, as: :report)), layout: false}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    socket =
      socket
      |> handle_route_params(socket.assigns.live_action, params)
      |> maybe_open_query_modal(params)

    {:noreply, socket}
  end

  defp maybe_open_query_modal(socket, %{"new" => "community"}) do
    assign(socket, :active_modal, :create_server)
  end

  defp maybe_open_query_modal(socket, _), do: socket

  defp handle_route_params(socket, :home, _params) do
    socket
    |> assign(:active_server_id, nil)
    |> assign(:active_channel_id, nil)
    |> assign(:current_view_type, :home)
    |> load_dms()
  end

  defp handle_route_params(socket, view_type, params)
       when view_type in [:threads, :threads_new, :threads_show, :threads_edit] do
    socket
    |> assign(:active_server_id, nil)
    |> assign(:active_channel_id, nil)
    |> assign(:current_view_type, :threads)
    |> assign(:nested_action, view_type)
    |> assign(:nested_params, params)
    |> assign(:threads, Red.Social.Discussions.list_threads())
  end

  defp handle_route_params(socket, view_type, params)
       when view_type in [:projects, :projects_new, :projects_show, :projects_edit] do
    socket
    |> assign(:active_server_id, nil)
    |> assign(:active_channel_id, nil)
    |> assign(:current_view_type, :projects)
    |> assign(:nested_action, view_type)
    |> assign(:nested_params, params)
    |> assign(:projects, Red.Projects.list_projects())
  end

  defp handle_route_params(socket, :dms, _params) do
    socket
    |> assign(:page_title, "Direct Messages")
    |> assign(:active_server_id, nil)
    |> assign(:active_channel_id, nil)
    |> assign(:active_dm_id, nil)
    |> assign(:current_view_type, :dms_home)
    |> load_dms()
  end

  defp handle_route_params(socket, :dm, %{"id" => dm_id}) do
    socket
    |> assign(:page_title, "Messages")
    |> assign(:active_server_id, nil)
    |> assign(:active_channel_id, nil)
    |> assign(:active_dm_id, dm_id)
    |> assign(:current_view_type, :chat)
    |> load_dms()
  end

  defp handle_route_params(socket, :server, %{"server_id" => server_id}) do
    socket
    |> assign(:active_server_id, server_id)
    |> assign(:active_channel_id, nil)
    |> assign(:active_channel, nil)
    |> load_server_context(server_id)
    |> assign(:current_view_type, :server_home)
  end

  defp handle_route_params(socket, :channel, %{
         "server_id" => server_id,
         "channel_id" => channel_id
       }) do
    socket
    |> assign(:active_server_id, server_id)
    |> assign(:active_channel_id, channel_id)
    |> load_server_context(server_id)
    |> load_channel_context(channel_id)
  end

  defp load_dms(socket) do
    user_id = socket.assigns.current_user.id
    dms = Communities.list_dm_channels(user_id)

    entries =
      Enum.map(dms, fn ch ->
        unread = Communities.unread_count_for_channel(ch.id, user_id)
        pending_for_me? = ch.request_status == "pending" and ch.initiator_id != user_id

        %{
          channel: ch,
          unread: unread,
          pending_for_me?: pending_for_me?,
          label: dm_label(ch, user_id)
        }
      end)

    socket
    |> assign(:dms, dms)
    |> assign(:dm_entries, entries)
  end

  defp dm_label(%{dm_kind: "group", name: name}, _uid), do: name || "Group Chat"

  defp dm_label(%{members: members}, uid) do
    case Enum.find(members || [], &(&1.id != uid)) do
      %{display_name: dn} when is_binary(dn) and dn != "" -> dn
      %{username: u} -> "@#{u}"
      _ -> "Direct message"
    end
  end

  defp load_server_context(socket, server_id) do
    user = socket.assigns.current_user
    {server, categories} = Communities.get_server_tree(server_id)

    if Communities.can_view_server?(server, user.id) do
      members = Communities.list_server_members(server.id)
      current_member = Enum.find(members, &(&1.user_id == user.id))
      can_moderate? = Communities.can_moderate_server?(user.id, server.id)

      requests =
        if can_moderate?, do: Communities.list_membership_requests(server.id, user.id), else: []

      socket
      |> assign(:page_title, server.name)
      |> assign(:active_server, server)
      |> assign(:server_forbidden?, false)
      |> assign(:categories, categories)
      |> assign(:members, members)
      |> assign(:current_member, current_member)
      |> assign(:can_moderate?, can_moderate?)
      |> assign(:membership_requests, requests)
      |> assign(:server_settings_form, to_form(Communities.change_server(server)))
    else
      socket
      |> assign(:page_title, "Private Community")
      |> assign(:active_server, nil)
      |> assign(:server_forbidden?, true)
      |> assign(:categories, [])
      |> assign(:members, [])
      |> assign(:current_member, nil)
      |> assign(:can_moderate?, false)
      |> assign(:membership_requests, [])
    end
  rescue
    Ecto.NoResultsError ->
      socket
      |> put_flash(:error, "Community not found.")
      |> push_navigate(to: ~p"/explore")
  end

  defp load_channel_context(socket, channel_id) do
    if socket.assigns.server_forbidden? do
      assign(socket, :current_view_type, :server_home)
    else
      categories = socket.assigns.categories || []
      all_channels = Enum.flat_map(categories, & &1.channels)
      active_channel = Enum.find(all_channels, &(to_string(&1.id) == channel_id))

      if active_channel do
        socket
        |> assign(:active_channel, active_channel)
        |> assign(:current_view_type, active_channel.type || :general_chat)
      else
        assign(socket, :current_view_type, :server_home)
      end
    end
  end

  # Events

  @impl true
  def handle_event("open_modal", %{"modal" => modal_type}, socket) do
    case Map.get(@allowed_modals, modal_type) do
      nil -> {:noreply, socket}
      modal_atom -> {:noreply, assign(socket, active_modal: modal_atom, generated_invite: nil)}
    end
  end

  def handle_event("close_modal", _, socket) do
    {:noreply, assign(socket, active_modal: nil, generated_invite: nil)}
  end

  def handle_event("create_server", %{"server" => params}, socket) do
    user = socket.assigns.current_user

    case Communities.create_server(params, user.id) do
      {:ok, server} ->
        {:noreply,
         socket
         |> assign(:active_modal, nil)
         |> assign(:servers, Communities.list_user_servers(user.id))
         |> put_flash(:info, "Created community #{server.name}.")
         |> push_navigate(to: ~p"/s/#{server.id}")}

      {:error, cs} ->
        {:noreply, assign(socket, :create_server_form, to_form(cs))}
    end
  end

  def handle_event("create_channel", %{"channel" => params}, socket) do
    user = socket.assigns.current_user
    server = socket.assigns.active_server

    case server && Communities.create_channel_authorized(user, server, params) do
      {:ok, channel} ->
        {:noreply,
         socket
         |> assign(:active_modal, nil)
         |> load_server_context(server.id)
         |> put_flash(:info, "Created channel ##{channel.name}.")
         |> push_navigate(to: ~p"/s/#{server.id}/c/#{channel.id}")}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, "Moderator or admin permission required.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not create channel.")}
    end
  end

  def handle_event("generate_invite", _params, socket) do
    user = socket.assigns.current_user
    server = socket.assigns.active_server

    case server && Communities.create_invite_authorized(server.id, user.id) do
      {:ok, invite} ->
        {:noreply, assign(socket, :generated_invite, invite)}

      _ ->
        {:noreply, put_flash(socket, :error, "You are not authorized to create invites.")}
    end
  end

  def handle_event("save_server_settings", %{"server" => params}, socket) do
    user = socket.assigns.current_user
    server = socket.assigns.active_server

    case server && Communities.update_server_authorized(server, user.id, params) do
      {:ok, _updated} ->
        {:noreply,
         socket
         |> assign(:active_modal, nil)
         |> load_server_context(server.id)
         |> put_flash(:info, "Community settings updated.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not update community settings.")}
    end
  end

  def handle_event("join_current_server", _params, socket) do
    user = socket.assigns.current_user
    server = socket.assigns.active_server

    case server && Communities.join_server(server.id, user.id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:servers, Communities.list_user_servers(user.id))
         |> load_server_context(server.id)
         |> put_flash(:info, "Joined #{server.name}.")}

      {:error, :approval_required} ->
        {:noreply,
         put_flash(socket, :info, "Submit a membership request to join this community.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Unable to join this community.")}
    end
  end

  def handle_event("request_current_server", _params, socket) do
    user = socket.assigns.current_user
    server = socket.assigns.active_server

    case server && Communities.request_membership(server.id, user.id, "Requesting access") do
      {:ok, _} ->
        {:noreply, put_flash(socket, :info, "Membership request sent to moderators.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not submit membership request.")}
    end
  end

  def handle_event("review_request", %{"id" => req_id, "decision" => decision}, socket) do
    user = socket.assigns.current_user
    server = socket.assigns.active_server

    case Communities.review_membership_request(req_id, user.id, decision) do
      {:ok, _} ->
        {:noreply,
         socket
         |> load_server_context(server.id)
         |> put_flash(:info, "Membership request #{decision}.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Not authorized to review requests.")}
    end
  end

  def handle_event("change_member_role", %{"user-id" => target_id, "role" => role}, socket) do
    server = socket.assigns.active_server
    user = socket.assigns.current_user

    case Communities.update_member_role(server.id, user.id, target_id, role) do
      {:ok, _} ->
        {:noreply,
         socket
         |> load_server_context(server.id)
         |> put_flash(:info, "Member role updated to #{role}.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not update member role.")}
    end
  end

  def handle_event("remove_member", %{"user-id" => target_id}, socket) do
    server = socket.assigns.active_server
    user = socket.assigns.current_user

    case Communities.remove_member(server.id, user.id, target_id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> load_server_context(server.id)
         |> put_flash(:info, "Member removed from community.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not remove member.")}
    end
  end

  def handle_event("leave_current_server", _params, socket) do
    user = socket.assigns.current_user
    server = socket.assigns.active_server

    case server && Communities.leave_server(server.id, user.id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Left #{server.name}.")
         |> push_navigate(to: ~p"/explore")}

      {:error, :owner_cannot_leave} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "Community owners cannot leave without transferring ownership."
         )}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("submit_community_report", %{"report" => %{"reason" => reason}}, socket) do
    server = socket.assigns.active_server
    user = socket.assigns.current_user

    if server && String.trim(reason) != "" do
      _ = Communities.report_community(server.id, user.id, reason)

      {:noreply,
       socket
       |> assign(:active_modal, nil)
       |> put_flash(:info, "Community report submitted for moderator review.")}
    else
      {:noreply, put_flash(socket, :error, "Please describe the reason for reporting.")}
    end
  end

  def handle_event("start_dm", %{"dm" => %{"username" => username}}, socket) do
    user = socket.assigns.current_user
    cleaned = String.trim_leading(String.trim(username), "@")

    with target when not is_nil(target) <- Accounts.get_user_by_username(cleaned),
         {:ok, ch} <- Communities.get_or_create_dm_channel(user.id, target.id) do
      {:noreply, push_navigate(socket, to: ~p"/dms/#{ch.id}")}
    else
      nil ->
        {:noreply, put_flash(socket, :error, "User @#{cleaned} not found.")}

      {:error, :cannot_dm_self} ->
        {:noreply, put_flash(socket, :error, "You cannot start a direct message with yourself.")}

      {:error, :blocked} ->
        {:noreply, put_flash(socket, :error, "Messaging is blocked between these accounts.")}

      {:error, :dms_disabled} ->
        {:noreply, put_flash(socket, :error, "This developer does not accept direct messages.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not open direct message.")}
    end
  end

  def handle_event(
        "create_group_dm",
        %{"group_dm" => %{"name" => name, "usernames" => raw}},
        socket
      ) do
    user = socket.assigns.current_user

    target_ids =
      raw
      |> String.split(",")
      |> Enum.map(&(&1 |> String.trim() |> String.trim_leading("@")))
      |> Enum.reject(&(&1 == ""))
      |> Enum.map(&Accounts.get_user_by_username/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.map(& &1.id)

    case Communities.create_group_dm(user.id, name, target_ids) do
      {:ok, ch} ->
        {:noreply,
         socket
         |> put_flash(:info, "Group conversation created.")
         |> push_navigate(to: ~p"/dms/#{ch.id}")}

      {:error, :need_participants} ->
        {:noreply, put_flash(socket, :error, "Enter at least one valid username.")}

      {:error, :blocked} ->
        {:noreply, put_flash(socket, :error, "Cannot include blocked accounts in a group chat.")}

      {:error, :invalid_name} ->
        {:noreply, put_flash(socket, :error, "Group name must be at least 2 characters.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not create group conversation.")}
    end
  end

  def handle_event("accept_dm", %{"id" => channel_id}, socket) do
    case Communities.accept_dm_request(channel_id, socket.assigns.current_user.id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> load_dms()
         |> put_flash(:info, "Message request accepted.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not accept request.")}
    end
  end

  def handle_event("decline_dm", %{"id" => channel_id}, socket) do
    case Communities.decline_dm_request(channel_id, socket.assigns.current_user.id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> load_dms()
         |> put_flash(:info, "Message request declined.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not decline request.")}
    end
  end
end
