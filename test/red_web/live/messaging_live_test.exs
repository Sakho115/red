defmodule RedWeb.MessagingLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest
  import Red.AccountsFixtures

  alias Red.Communities
  alias Red.Messaging

  describe "Direct Messages, Group Chats, Channel Chat & Authz" do
    setup [:register_and_log_in_user]

    test "starts a 1:1 DM, enforces authz in ChannelLive.Chat, and supports search & pinning", %{
      conn: conn
    } do
      bob = user_fixture(%{username: "bob_dev", display_name: "Bob Dev"})

      {:ok, dms_view, _html} = live(conn, ~p"/dms")

      {:error, {:live_redirect, %{to: dm_path}}} =
        dms_view
        |> form("#start-dm-form", dm: %{username: bob.username})
        |> render_submit()

      dm_id = Path.basename(dm_path)
      {:ok, parent_view, parent_html} = live(conn, dm_path)
      assert parent_html =~ "Bob Dev"

      chat_view = find_live_child(parent_view, "chat-#{dm_id}")

      assert chat_view
             |> form("#channel-message-form", content: "Hello Bob!")
             |> render_submit() =~ "Hello Bob!"

      chat_view
      |> element("button[phx-click='toggle_pin']")
      |> render_click()

      chat_view |> element("#toggle-pinned-btn") |> render_click()
      assert render(chat_view) =~ "Pinned Messages"

      chat_view
      |> form("#channel-search-form", q: "Hello")
      |> render_change()

      assert render(chat_view) =~ "Hello Bob!"

      outsider = user_fixture()
      outsider_conn = log_in_user(build_conn(), outsider)
      {:ok, _outsider_view, denied_html} = live(outsider_conn, dm_path)
      assert denied_html =~ "Channel unavailable"
      refute denied_html =~ "Hello Bob!"
    end

    test "handles DM message request acceptance and group chats", %{conn: conn, user: alice} do
      recipient =
        user_fixture(%{
          username: "guarded_dev",
          settings: %{"privacy" => %{"dm_policy" => "followers"}}
        })

      {:ok, dm} = Communities.get_or_create_dm_channel(alice.id, recipient.id)
      {:ok, _} = Messaging.create_message_authorized(dm.id, alice, %{"content" => "Quick intro"})

      rec_conn = log_in_user(build_conn(), recipient)
      {:ok, parent_view, rec_html} = live(rec_conn, ~p"/dms/#{dm.id}")
      assert rec_html =~ "Message request"

      chat_view = find_live_child(parent_view, "chat-#{dm.id}")
      chat_view |> element("#accept-dm-request-btn") |> render_click()
      refute has_element?(chat_view, "#dm-request-banner")

      _peer = user_fixture(%{username: "group_peer"})
      {:ok, dms_view, _} = live(conn, ~p"/dms")

      assert {:error, {:live_redirect, %{to: "/dms/" <> _}}} =
               dms_view
               |> form("#create-group-dm-form",
                 group_dm: %{name: "Architecture Sync", usernames: "guarded_dev, group_peer"}
               )
               |> render_submit()
    end
  end
end
