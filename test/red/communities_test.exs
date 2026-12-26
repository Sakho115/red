defmodule Red.CommunitiesTest do
  use Red.DataCase

  alias Red.Communities
  alias Red.AccountsFixtures

  describe "servers" do
    test "create_server/2 creates a richer default structure" do
      user = AccountsFixtures.user_fixture()
      {:ok, server} = Communities.create_server(%{name: "Engineering Hub"}, user.id)

      # Reload server with tree
      {server, categories} = Communities.get_server_tree(server.id)

      assert server.name == "Engineering Hub"
      assert length(categories) == 3

      # Check Categories
      [cat1, cat2, cat3] = categories
      assert cat1.name == "General"
      assert cat1.emoji == "📢"
      assert cat2.name == "Engineering"
      assert cat2.emoji == "🛠️"
      assert cat3.name == "Resources"
      assert cat3.emoji == "📚"

      # Check Channels in General
      assert length(cat1.channels) == 2
      [ch1, ch2] = cat1.channels
      assert ch1.name == "announcements"
      assert ch1.topic == "Official updates and team announcements"
      assert ch2.name == "general"
      assert ch2.topic == "General team discussion and watercooler"

      # Check Channels in Engineering
      assert length(cat2.channels) == 2
      [ch3, ch4] = cat2.channels
      assert ch3.name == "projects"
      assert ch3.type == :project
      assert ch4.name == "technical-talk"
      assert ch4.type == :threads
    end

    test "enforces visibility gates, restricted approvals, invites, and moderation roles" do
      owner = AccountsFixtures.user_fixture()
      applicant = AccountsFixtures.user_fixture()
      stranger = AccountsFixtures.user_fixture()

      {:ok, private_srv} =
        Communities.create_server(%{name: "Private Guild", visibility: "private"}, owner.id)

      refute Communities.can_view_server?(private_srv, stranger.id)
      assert {:error, :private_community} = Communities.join_server(private_srv.id, stranger.id)

      assert {:error, :unauthorized} =
               Communities.create_invite_authorized(private_srv.id, stranger.id)

      {:ok, invite} = Communities.create_invite_authorized(private_srv.id, owner.id)
      assert {:ok, {:ok, joined}} = Communities.use_invite(invite.code, stranger.id)
      assert joined.id == private_srv.id
      assert Communities.can_view_server?(private_srv, stranger.id)

      {:ok, restricted} =
        Communities.create_server(
          %{name: "Restricted Lab", visibility: "restricted", rules: "Be respectful"},
          owner.id
        )

      assert Communities.can_view_server?(restricted, applicant.id)
      assert {:error, :approval_required} = Communities.join_server(restricted.id, applicant.id)

      assert {:ok, req} =
               Communities.request_membership(restricted.id, applicant.id, "Please add me")

      assert {:error, :unauthorized} =
               Communities.review_membership_request(req.id, stranger.id, "approved")

      assert {:ok, _} = Communities.review_membership_request(req.id, owner.id, "approved")
      assert Communities.get_server_member(restricted.id, applicant.id)

      assert {:ok, promoted} =
               Communities.update_member_role(restricted.id, owner.id, applicant.id, "moderator")

      assert promoted.role == "moderator"
      assert {:error, :owner_cannot_leave} = Communities.leave_server(restricted.id, owner.id)
      assert {:ok, _} = Communities.leave_server(restricted.id, applicant.id)
    end

    test "enforces DM blocks, privacy policies, group DMs, and unread counts" do
      alice = AccountsFixtures.user_fixture()

      bob =
        AccountsFixtures.user_fixture(%{
          settings: %{"privacy" => %{"dm_policy" => "followers"}}
        })

      blocked = AccountsFixtures.user_fixture()
      Red.Social.block_user(alice.id, blocked.id)

      assert {:error, :blocked} = Communities.get_or_create_dm_channel(alice.id, blocked.id)
      assert {:ok, dm} = Communities.get_or_create_dm_channel(alice.id, bob.id)
      assert dm.request_status == "pending"

      {:ok, _msg} =
        Red.Messaging.create_message(%{content: "Hi Bob", channel_id: dm.id, user_id: alice.id})

      assert Communities.unread_count_for_channel(dm.id, bob.id) == 1
      assert {:error, :not_found_or_unauthorized} = Communities.accept_dm_request(dm.id, alice.id)
      assert {:ok, accepted} = Communities.accept_dm_request(dm.id, bob.id)
      assert accepted.request_status == "accepted"

      :ok = Communities.mark_channel_read(dm.id, bob.id)
      assert Communities.unread_count_for_channel(dm.id, bob.id) == 0

      assert {:ok, group} = Communities.create_group_dm(alice.id, "Core Team", [bob.id])
      assert group.dm_kind == "group"
    end
  end
end
