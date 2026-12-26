defmodule Red.Communities do
  @moduledoc """
  The Communities context for managing Servers, Categories, Channels,
  Membership Requests, Invites, Permissions, and Direct/Group Messaging channels.
  """

  import Ecto.Query, warn: false

  alias Red.Accounts.User

  alias Red.Communities.{
    Category,
    Channel,
    ChannelMember,
    ChannelPermissionOverride,
    Invite,
    MembershipRequest,
    Permissions,
    Role,
    Server,
    ServerMember
  }

  alias Red.Notifications
  alias Red.Repo
  alias Red.Social
  alias Red.Social.Timeline

  # Servers

  def list_servers do
    Repo.all(from s in Server, where: is_nil(s.deleted_at), order_by: [asc: s.name])
  end

  def list_user_servers(user_id) do
    from(s in Server,
      join: m in ServerMember,
      on: m.server_id == s.id,
      where: m.user_id == ^user_id and is_nil(s.deleted_at),
      order_by: [asc: s.name]
    )
    |> Repo.all()
  end

  def list_servers_for_user(user_id), do: list_user_servers(user_id)

  def get_server!(id), do: Repo.get!(Server, id)

  def get_server(id) do
    case Repo.get(Server, id) do
      nil -> {:error, :not_found}
      %Server{deleted_at: %DateTime{}} -> {:error, :not_found}
      server -> {:ok, server}
    end
  end

  def get_server_tree(server_id) do
    server = Repo.get!(Server, server_id)

    categories =
      from(c in Category,
        where: c.server_id == ^server_id,
        order_by: [asc: c.position],
        preload: [channels: ^from(ch in Channel, order_by: [asc: ch.position, asc: ch.name])]
      )
      |> Repo.all()

    {server, categories}
  end

  def create_server(attrs, owner_id) do
    Repo.transaction(fn ->
      case %Server{owner_id: owner_id} |> Server.changeset(attrs) |> Repo.insert() do
        {:ok, server} ->
          {:ok, _} =
            create_server_member(%{
              server_id: server.id,
              user_id: owner_id,
              role: "owner"
            })

          {:ok, _everyone} =
            create_role(%{
              server_id: server.id,
              name: "@everyone",
              permissions: Permissions.default_permissions(),
              position: 0
            })

          {:ok, general} =
            create_category(%{
              server_id: server.id,
              name: "General",
              emoji: "📢",
              position: 0
            })

          create_channel(%{
            server_id: server.id,
            category_id: general.id,
            name: "announcements",
            type: :announcement,
            topic: "Official updates and team announcements",
            position: 0
          })

          create_channel(%{
            server_id: server.id,
            category_id: general.id,
            name: "general",
            type: :general_chat,
            topic: "General team discussion and watercooler",
            position: 1
          })

          {:ok, engineering} =
            create_category(%{
              server_id: server.id,
              name: "Engineering",
              emoji: "🛠️",
              position: 1
            })

          create_channel(%{
            server_id: server.id,
            category_id: engineering.id,
            name: "projects",
            type: :project,
            topic: "Active engineering projects and workspaces",
            position: 0
          })

          create_channel(%{
            server_id: server.id,
            category_id: engineering.id,
            name: "technical-talk",
            type: :threads,
            topic: "Deep-dive technical discussions and Q&A",
            position: 1
          })

          {:ok, resources} =
            create_category(%{
              server_id: server.id,
              name: "Resources",
              emoji: "📚",
              position: 2
            })

          create_channel(%{
            server_id: server.id,
            category_id: resources.id,
            name: "docs",
            type: :files,
            topic: "Project documentation, assets, and shared resources",
            position: 0
          })

          create_channel(%{
            server_id: server.id,
            category_id: resources.id,
            name: "showcase",
            type: :posts,
            topic: "Share your progress and project reveals!",
            position: 1
          })

          server

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  def update_server(%Server{} = server, attrs) do
    server
    |> Server.changeset(attrs)
    |> Repo.update()
  end

  def update_server_authorized(%Server{} = server, actor_id, attrs) do
    if can_moderate_server?(actor_id, server.id) do
      update_server(server, attrs)
    else
      {:error, :unauthorized}
    end
  end

  def change_server(%Server{} = server, attrs \\ %{}) do
    Server.changeset(server, attrs)
  end

  @doc """
  Returns a list of servers where both user_a and user_b are members.
  """
  def get_mutual_servers(user_a_id, user_b_id) do
    query =
      from s in Server,
        join: m1 in ServerMember,
        on: m1.server_id == s.id,
        join: m2 in ServerMember,
        on: m2.server_id == s.id,
        where: m1.user_id == ^user_a_id and m2.user_id == ^user_b_id and is_nil(s.deleted_at),
        select: s

    Repo.all(query)
  end

  @doc """
  Checks whether `user_id` is allowed to view a community's overview.
  `public` and `restricted` communities are discoverable; `private` requires membership.
  """
  def can_view_server?(%Server{deleted_at: %DateTime{}}, _user_id), do: false
  def can_view_server?(%Server{visibility: "public"}, _user_id), do: true
  def can_view_server?(%Server{visibility: "restricted"}, _user_id), do: true

  def can_view_server?(%Server{id: server_id}, user_id) when is_binary(user_id) do
    not is_nil(get_server_member(server_id, user_id))
  end

  def can_view_server?(_, _), do: false

  @doc """
  Checks whether `user_id` can read messages in `channel`.
  DMs strictly require `ChannelMember`; private/restricted server channels require `ServerMember`.
  """
  def can_access_channel?(%Channel{type: :dm, id: channel_id}, user_id) when is_binary(user_id) do
    Repo.exists?(
      from m in ChannelMember, where: m.channel_id == ^channel_id and m.user_id == ^user_id
    )
  end

  def can_access_channel?(%Channel{server_id: server_id}, user_id)
      when is_binary(server_id) and is_binary(user_id) do
    case Repo.get(Server, server_id) do
      %Server{deleted_at: nil, visibility: "public"} -> true
      %Server{deleted_at: nil} -> not is_nil(get_server_member(server_id, user_id))
      _ -> false
    end
  end

  def can_access_channel?(_, _), do: false

  # Invites & Membership Requests

  @doc """
  Generates a new invite for a server (authorized for server managers/moderators).
  """
  def create_invite(server_id, inviter_id, attrs \\ %{}) do
    code =
      attrs[:code] ||
        :crypto.strong_rand_bytes(6)
        |> Base.url_encode64()
        |> String.replace(~r/[^a-zA-Z0-9]/, "")

    %Invite{}
    |> Invite.changeset(
      Map.merge(attrs, %{server_id: server_id, inviter_id: inviter_id, code: code})
    )
    |> Repo.insert()
  end

  def create_invite_authorized(server_id, inviter_id, attrs \\ %{}) do
    member = get_server_member(server_id, inviter_id)

    if member &&
         (member.role in ["owner", "admin", "moderator"] or
            has_permission?(member, server_id, nil, Permissions.create_instant_invite())) do
      create_invite(server_id, inviter_id, attrs)
    else
      {:error, :unauthorized}
    end
  end

  def get_invite_by_code(code) when is_binary(code) do
    from(i in Invite, where: i.code == ^code, preload: [:server, :inviter])
    |> Repo.one()
  end

  @doc """
  Uses an invite code to join a server (works for public, restricted, and private servers).
  """
  def use_invite(code, user_id) do
    Repo.transaction(fn ->
      case Repo.get_by(Invite, code: code) |> Repo.preload(:server) do
        nil ->
          Repo.rollback(:not_found)

        %Invite{server: %Server{deleted_at: %DateTime{}}} ->
          Repo.rollback(:not_found)

        invite ->
          cond do
            invite.expires_at && DateTime.compare(DateTime.utc_now(), invite.expires_at) == :gt ->
              Repo.rollback(:expired)

            invite.max_uses && invite.uses >= invite.max_uses ->
              Repo.rollback(:full)

            true ->
              invite |> Invite.changeset(%{uses: invite.uses + 1}) |> Repo.update!()

              case ensure_server_membership(invite.server_id, user_id) do
                {:ok, _member} -> {:ok, invite.server}
                {:error, reason} -> Repo.rollback(reason)
              end
          end
      end
    end)
  end

  def delete_server(%Server{} = server) do
    server
    |> Server.changeset(%{deleted_at: DateTime.utc_now()})
    |> Repo.update()
  end

  def request_membership(server_id, user_id, message \\ nil) do
    with %Server{deleted_at: nil} = server <- Repo.get(Server, server_id),
         nil <- get_server_member(server_id, user_id) do
      case Repo.get_by(MembershipRequest, server_id: server_id, user_id: user_id) do
        nil ->
          result =
            %MembershipRequest{}
            |> MembershipRequest.changeset(%{
              server_id: server_id,
              user_id: user_id,
              message: message,
              status: "pending"
            })
            |> Repo.insert()

          with {:ok, _req} <- result,
               %User{} = applicant <- Repo.get(User, user_id) do
            Notifications.notify_for_event(server.owner_id, :community_invite, %{
              actor_id: user_id,
              title: "@#{applicant.username} requested to join #{server.name}",
              body: message || "Review pending membership requests in community settings.",
              link: "/s/#{server.id}",
              dedup_key: "community_req:#{server.id}:#{user_id}"
            })
          end

          result

        %MembershipRequest{status: "pending"} = existing ->
          {:ok, existing}

        %MembershipRequest{} = existing ->
          existing
          |> MembershipRequest.changeset(%{message: message, status: "pending"})
          |> Repo.update()
      end
    else
      %ServerMember{} -> {:error, :already_member}
      _ -> {:error, :not_found}
    end
  end

  def list_membership_requests(server_id, actor_id) do
    if can_moderate_server?(actor_id, server_id) do
      from(r in MembershipRequest,
        where: r.server_id == ^server_id and r.status == "pending",
        order_by: [asc: r.inserted_at],
        preload: [:user]
      )
      |> Repo.all()
    else
      []
    end
  end

  def review_membership_request(request_id, reviewer_id, decision)
      when decision in ["approved", "rejected"] do
    with %MembershipRequest{status: "pending"} = req <-
           Repo.get(MembershipRequest, request_id) |> Repo.preload(:server),
         true <- can_moderate_server?(reviewer_id, req.server_id) do
      Repo.transaction(fn ->
        {:ok, updated} =
          req
          |> MembershipRequest.changeset(%{status: decision, reviewed_by_id: reviewer_id})
          |> Repo.update()

        if decision == "approved" do
          {:ok, _} = ensure_server_membership(req.server_id, req.user_id)

          Notifications.notify_for_event(req.user_id, :community_invite, %{
            actor_id: reviewer_id,
            title: "Approved for #{req.server.name}",
            body: "Your community membership request was approved.",
            link: "/s/#{req.server_id}",
            dedup_key: "community_approved:#{req.server_id}:#{req.user_id}"
          })
        end

        updated
      end)
    else
      nil -> {:error, :not_found}
      false -> {:error, :unauthorized}
      _ -> {:error, :already_reviewed}
    end
  end

  def report_community(server_id, reporter_id, reason) do
    Timeline.create_report(%{
      reporter_id: reporter_id,
      target_type: "server",
      target_id: to_string(server_id),
      reason: reason
    })
  end

  # Authorization

  def can_moderate_server?(user_id, server_id) when is_binary(user_id) and is_binary(server_id) do
    member = get_server_member(server_id, user_id)
    not is_nil(member) and member.role in ["owner", "admin", "moderator"]
  end

  def can_moderate_server?(_, _), do: false

  def can_manage_server?(user, server) do
    member = get_server_member(server.id, user.id)

    (member && member.role in ["owner", "admin"]) or
      has_permission?(member, server.id, nil, Permissions.manage_server())
  end

  def can_manage_channels?(user, server) do
    member = get_server_member(server.id, user.id)

    (member && member.role in ["owner", "admin", "moderator"]) or
      has_permission?(member, server.id, nil, Permissions.manage_channels())
  end

  def can_write_in_channel?(%User{id: user_id}, %Channel{type: :dm, id: ch_id} = ch) do
    is_member? = can_access_channel?(ch, user_id)

    cond do
      not is_member? -> false
      ch.request_status == "declined" -> false
      ch.request_status == "pending" -> ch.initiator_id == user_id
      true -> not is_nil(ch_id)
    end
  end

  def can_write_in_channel?(%User{id: user_id}, %Channel{type: :announcement} = channel) do
    member = get_server_member(channel.server_id, user_id)
    not is_nil(member) and member.role in ["owner", "admin", "moderator"]
  end

  def can_write_in_channel?(%User{id: user_id}, %Channel{} = channel) do
    member = get_server_member(channel.server_id, user_id)

    (member && member.role in ["owner", "admin", "moderator"]) or
      has_permission?(member, channel.server_id, channel.id, Permissions.send_messages())
  end

  def can_write_in_channel?(_, _), do: false

  def has_permission?(nil, _server_id, _channel_id, _permission), do: false

  def has_permission?(%ServerMember{} = member, server_id, channel_id, permission) do
    perms = get_effective_permissions(member, server_id, channel_id)
    Permissions.has_permission?(perms, permission)
  end

  def get_effective_permissions(member, server_id, channel_id \\ nil) do
    everyone_role = get_role_by_name(server_id, "@everyone")
    base_permissions = (everyone_role && everyone_role.permissions) || 0
    member = Repo.preload(member, :roles)

    role_permissions =
      Enum.reduce(member.roles, base_permissions, fn role, acc ->
        Bitwise.bor(acc, role.permissions)
      end)

    if channel_id do
      overrides = list_channel_overrides(channel_id)

      everyone_override =
        everyone_role && Enum.find(overrides, &(&1.target_id == everyone_role.id))

      role_permissions = apply_override(role_permissions, everyone_override)
      role_ids = Enum.map(member.roles, & &1.id)
      role_overrides = Enum.filter(overrides, &(&1.type == :role and &1.target_id in role_ids))

      {allow, deny} =
        Enum.reduce(role_overrides, {0, 0}, fn ov, {a, d} ->
          {Bitwise.bor(a, ov.allow), Bitwise.bor(d, ov.deny)}
        end)

      role_permissions =
        role_permissions |> Bitwise.band(Bitwise.bnot(deny)) |> Bitwise.bor(allow)

      member_override =
        Enum.find(overrides, &(&1.type == :member and &1.target_id == member.user_id))

      apply_override(role_permissions, member_override)
    else
      role_permissions
    end
  end

  defp apply_override(permissions, nil), do: permissions

  defp apply_override(permissions, override) do
    permissions |> Bitwise.band(Bitwise.bnot(override.deny)) |> Bitwise.bor(override.allow)
  end

  def get_role_by_name(server_id, name) do
    Repo.one(from r in Role, where: r.server_id == ^server_id and r.name == ^name)
  end

  def list_channel_overrides(channel_id) do
    Repo.all(from o in ChannelPermissionOverride, where: o.channel_id == ^channel_id)
  end

  # Categories

  def create_category(attrs) do
    %Category{}
    |> Category.changeset(attrs)
    |> Repo.insert()
  end

  def update_category(%Category{} = category, attrs) do
    category
    |> Category.changeset(attrs)
    |> Repo.update()
  end

  def delete_category(%Category{} = category) do
    Repo.delete(category)
  end

  # Channels

  def create_channel(attrs) do
    Repo.transaction(fn ->
      case %Channel{} |> Channel.changeset(attrs) |> Repo.insert() do
        {:ok, channel} ->
          case channel.type do
            :project ->
              unless attrs["project_id"] || attrs[:project_id] do
                {:ok, project} =
                  Red.Projects.create_project(%{
                    "name" => channel.name,
                    "description" => "Project workspace for ##{channel.name}",
                    "server_id" => channel.server_id
                  })

                channel |> Channel.changeset(%{project_id: project.id}) |> Repo.update!()
              else
                channel
              end

            _ ->
              channel
          end
          |> broadcast_channel_change(:channel_created)
          |> case do
            {:ok, channel} -> channel
            channel -> channel
          end

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  def create_channel_authorized(%User{} = user, %Server{} = server, attrs) do
    if can_manage_channels?(user, server) do
      category_id =
        Map.get(attrs, "category_id") ||
          Repo.one(
            from c in Category,
              where: c.server_id == ^server.id,
              order_by: [asc: c.position],
              limit: 1,
              select: c.id
          )

      attrs
      |> Map.put("server_id", server.id)
      |> Map.put("category_id", category_id)
      |> create_channel()
    else
      {:error, :unauthorized}
    end
  end

  def update_channel(%Channel{} = channel, attrs) do
    channel
    |> Channel.changeset(attrs)
    |> Repo.update()
    |> broadcast_channel_change(:channel_updated)
  end

  def delete_channel(%Channel{} = channel) do
    Repo.delete(channel)
    |> broadcast_channel_change(:channel_deleted)
  end

  # DMs, Group Chats, Read Tracking & Requests

  def get_or_create_dm_channel(user_a_id, user_a_id), do: {:error, :cannot_dm_self}

  def get_or_create_dm_channel(user_a_id, user_b_id) do
    if Social.blocked_between?(user_a_id, user_b_id) do
      {:error, :blocked}
    else
      query =
        from c in Channel,
          join: cm1 in ChannelMember,
          on: cm1.channel_id == c.id,
          join: cm2 in ChannelMember,
          on: cm2.channel_id == c.id,
          where:
            c.type == :dm and (is_nil(c.dm_kind) or c.dm_kind == "direct") and
              cm1.user_id == ^user_a_id and cm2.user_id == ^user_b_id,
          limit: 1

      case Repo.one(query) do
        %Channel{} = channel ->
          {:ok, channel}

        nil ->
          recipient = Repo.get(User, user_b_id)
          policy = recipient && get_in(recipient.settings || %{}, ["privacy", "dm_policy"])

          cond do
            is_nil(recipient) ->
              {:error, :not_found}

            policy == "nobody" ->
              {:error, :dms_disabled}

            true ->
              req_status =
                if policy == "followers" and
                     not (Social.following?(user_b_id, user_a_id) or
                            Social.following?(user_a_id, user_b_id)) do
                  "pending"
                else
                  "accepted"
                end

              create_dm_with_members("dm", "direct", req_status, user_a_id, [user_a_id, user_b_id])
          end
      end
    end
  end

  def create_group_dm(creator_id, name, participant_ids)
      when is_binary(name) and is_list(participant_ids) do
    trimmed = String.trim(name)
    member_ids = [creator_id | participant_ids] |> Enum.uniq()

    blocked_any? =
      Enum.any?(member_ids -- [creator_id], &Social.blocked_between?(creator_id, &1))

    cond do
      String.length(trimmed) < 2 -> {:error, :invalid_name}
      length(member_ids) < 2 -> {:error, :need_participants}
      blocked_any? -> {:error, :blocked}
      true -> create_dm_with_members(trimmed, "group", "accepted", creator_id, member_ids)
    end
  end

  defp create_dm_with_members(name, kind, request_status, initiator_id, member_ids) do
    now_naive = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)
    now_utc = DateTime.utc_now(:second)

    Repo.transaction(fn ->
      {:ok, channel} =
        create_channel(%{
          type: :dm,
          name: name,
          dm_kind: kind,
          request_status: request_status,
          initiator_id: initiator_id
        })

      rows =
        Enum.map(member_ids, fn uid ->
          %{
            id: Ecto.ULID.generate(),
            channel_id: channel.id,
            user_id: uid,
            last_read_at: if(uid == initiator_id, do: now_utc, else: nil),
            inserted_at: now_naive,
            updated_at: now_naive
          }
        end)

      Repo.insert_all(ChannelMember, rows)
      Repo.preload(channel, :members)
    end)
  end

  def list_dm_channels(user_id) do
    from(c in Channel,
      join: cm in ChannelMember,
      on: cm.channel_id == c.id,
      where: c.type == :dm and cm.user_id == ^user_id and c.request_status != "declined",
      order_by: [desc: c.updated_at, desc: c.id],
      preload: [:members, :memberships]
    )
    |> Repo.all()
  end

  def accept_dm_request(channel_id, user_id) do
    with %Channel{type: :dm, request_status: "pending"} = ch <- Repo.get(Channel, channel_id),
         true <- can_access_channel?(ch, user_id),
         true <- ch.initiator_id != user_id do
      ch |> Channel.changeset(%{request_status: "accepted"}) |> Repo.update()
    else
      _ -> {:error, :not_found_or_unauthorized}
    end
  end

  def decline_dm_request(channel_id, user_id) do
    with %Channel{type: :dm, request_status: "pending"} = ch <- Repo.get(Channel, channel_id),
         true <- can_access_channel?(ch, user_id),
         true <- ch.initiator_id != user_id do
      ch |> Channel.changeset(%{request_status: "declined"}) |> Repo.update()
    else
      _ -> {:error, :not_found_or_unauthorized}
    end
  end

  def mark_channel_read(channel_id, user_id) do
    now = DateTime.utc_now(:second)

    from(cm in ChannelMember, where: cm.channel_id == ^channel_id and cm.user_id == ^user_id)
    |> Repo.update_all(set: [last_read_at: now, updated_at: now])

    :ok
  end

  def unread_count_for_channel(channel_id, user_id) do
    alias Red.Messaging.Message

    case Repo.get_by(ChannelMember, channel_id: channel_id, user_id: user_id) do
      nil ->
        0

      %ChannelMember{last_read_at: nil} ->
        from(m in Message,
          where: m.channel_id == ^channel_id and m.user_id != ^user_id
        )
        |> Repo.aggregate(:count)

      %ChannelMember{last_read_at: last_read_at} ->
        from(m in Message,
          where:
            m.channel_id == ^channel_id and m.user_id != ^user_id and
              m.inserted_at > ^last_read_at
        )
        |> Repo.aggregate(:count)
    end
  end

  defp broadcast_channel_change({:ok, channel} = result, event) do
    broadcast_to_targets(channel, event)
    result
  end

  defp broadcast_channel_change(%Channel{} = channel, event) do
    broadcast_to_targets(channel, event)
    {:ok, channel}
  end

  defp broadcast_channel_change(result, _), do: result

  defp broadcast_to_targets(%Channel{type: :dm} = channel, event) do
    if Process.whereis(Red.PubSub) do
      channel = Repo.preload(channel, :members)

      Enum.each(channel.members || [], fn member ->
        Phoenix.PubSub.broadcast(
          Red.PubSub,
          "user:#{member.id}",
          {__MODULE__, event, channel}
        )
      end)
    end
  end

  defp broadcast_to_targets(%Channel{} = channel, event) do
    if is_binary(channel.server_id) and not is_nil(Process.whereis(Red.PubSub)) do
      Phoenix.PubSub.broadcast(
        Red.PubSub,
        "server:#{channel.server_id}",
        {__MODULE__, event, channel}
      )
    end
  end

  # Roles & Server Members

  def create_role(attrs) do
    %Role{}
    |> Role.changeset(attrs)
    |> Repo.insert()
  end

  def update_role(%Role{} = role, attrs) do
    role
    |> Role.changeset(attrs)
    |> Repo.update()
  end

  def delete_role(%Role{} = role) do
    Repo.delete(role)
  end

  def list_roles(server_id) do
    Repo.all(from r in Role, where: r.server_id == ^server_id, order_by: [asc: r.position])
  end

  def add_role_to_member(member_id, role_id) do
    Repo.insert_all("server_member_roles", [[server_member_id: member_id, role_id: role_id]],
      on_conflict: :nothing
    )
  end

  def create_channel_override(attrs) do
    %ChannelPermissionOverride{}
    |> ChannelPermissionOverride.changeset(attrs)
    |> Repo.insert()
  end

  def create_server_member(attrs) do
    %ServerMember{}
    |> ServerMember.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Joins a `public` community. Rejects `private` and `restricted` servers unless joined via invite or approval.
  """
  def join_server(server_id, user_id) do
    case Repo.get(Server, server_id) do
      nil ->
        {:error, :not_found}

      %Server{deleted_at: %DateTime{}} ->
        {:error, :not_found}

      %Server{visibility: "private"} ->
        case get_server_member(server_id, user_id) do
          nil -> {:error, :private_community}
          member -> {:ok, member}
        end

      %Server{visibility: "restricted"} ->
        case get_server_member(server_id, user_id) do
          nil -> {:error, :approval_required}
          member -> {:ok, member}
        end

      %Server{visibility: "public"} ->
        ensure_server_membership(server_id, user_id)
    end
  end

  defp ensure_server_membership(server_id, user_id) do
    case get_server_member(server_id, user_id) do
      nil -> create_server_member(%{server_id: server_id, user_id: user_id, role: "member"})
      member -> {:ok, member}
    end
  end

  def leave_server(server_id, user_id) do
    case get_server_member(server_id, user_id) do
      nil -> {:error, :not_a_member}
      %ServerMember{role: "owner"} -> {:error, :owner_cannot_leave}
      member -> Repo.delete(member)
    end
  end

  def update_member_role(server_id, actor_id, target_user_id, new_role)
      when new_role in ["admin", "moderator", "member", "guest"] do
    actor = get_server_member(server_id, actor_id)
    target = get_server_member(server_id, target_user_id)

    cond do
      is_nil(actor) or actor.role not in ["owner", "admin"] -> {:error, :unauthorized}
      is_nil(target) or target.role == "owner" -> {:error, :forbidden}
      true -> target |> ServerMember.changeset(%{role: new_role}) |> Repo.update()
    end
  end

  def remove_member(server_id, actor_id, target_user_id) do
    target = get_server_member(server_id, target_user_id)

    cond do
      is_nil(target) -> {:error, :not_found}
      target.role == "owner" -> {:error, :forbidden}
      not can_moderate_server?(actor_id, server_id) -> {:error, :unauthorized}
      true -> Repo.delete(target)
    end
  end

  def get_server_member(server_id, user_id) when is_binary(server_id) and is_binary(user_id) do
    Repo.one(from m in ServerMember, where: m.server_id == ^server_id and m.user_id == ^user_id)
  end

  def get_server_member(_, _), do: nil

  def list_server_members(server_id) do
    from(m in ServerMember,
      where: m.server_id == ^server_id,
      preload: [:user, :roles],
      order_by: [asc: m.inserted_at]
    )
    |> Repo.all()
  end

  # Ordering

  def reorder_categories(server_id, category_ids) do
    Repo.transaction(fn ->
      category_ids
      |> Enum.with_index()
      |> Enum.each(fn {id, index} ->
        from(c in Category, where: c.id == ^id and c.server_id == ^server_id)
        |> Repo.update_all(set: [position: index])
      end)
    end)
  end

  def reorder_channels(category_id, channel_ids) do
    Repo.transaction(fn ->
      channel_ids
      |> Enum.with_index()
      |> Enum.each(fn {id, index} ->
        from(c in Channel, where: c.id == ^id and c.category_id == ^category_id)
        |> Repo.update_all(set: [position: index])
      end)
    end)
  end

  @doc """
  Lists discoverable communities (`public` and `restricted`, never `private`).
  """
  def list_public_servers(limit \\ 24) do
    from(s in Server,
      where: is_nil(s.deleted_at) and s.visibility in ["public", "restricted"],
      order_by: [desc: s.inserted_at],
      limit: ^limit
    )
    |> Repo.all()
  end

  @doc """
  Counts active communities for admin telemetry.
  """
  def count_servers do
    from(s in Server, where: is_nil(s.deleted_at)) |> Repo.aggregate(:count)
  end
end
