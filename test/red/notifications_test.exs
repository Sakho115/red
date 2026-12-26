defmodule Red.NotificationsTest do
  use Red.DataCase

  alias Red.Accounts
  alias Red.AccountsFixtures
  alias Red.Notifications
  alias Red.Social

  describe "unified notifications" do
    test "dispatches preference-aware, deduplicated notifications and enforces ownership" do
      recipient = AccountsFixtures.user_fixture()
      actor = AccountsFixtures.user_fixture()
      stranger = AccountsFixtures.user_fixture()

      assert {:ok, :self_skipped} =
               Notifications.notify_for_event(recipient.id, :like, %{
                 actor_id: recipient.id,
                 title: "Self like"
               })

      assert {:ok, note} =
               Notifications.notify_for_event(recipient.id, :comment, %{
                 actor_id: actor.id,
                 title: "New comment",
                 body: "Looks solid!",
                 link: "/posts/123",
                 dedup_key: "comment:123:#{actor.id}"
               })

      assert note.link == "/posts/123"
      assert Notifications.get_unread_count(recipient.id) == 1

      assert {:ok, :skipped_or_deduplicated} =
               Notifications.notify_for_event(recipient.id, :comment, %{
                 actor_id: actor.id,
                 title: "New comment",
                 dedup_key: "comment:123:#{actor.id}"
               })

      assert Notifications.get_unread_count(recipient.id) == 1

      assert {:error, :not_found} = Notifications.mark_as_read(note.id, stranger.id)
      assert {:ok, _} = Notifications.mark_as_read(note.id, recipient.id)
      assert Notifications.get_unread_count(recipient.id) == 0

      {:ok, recipient} =
        Accounts.update_user_profile(recipient, %{
          settings: %{"notifications" => %{"interactions" => false}}
        })

      assert {:ok, :skipped_or_deduplicated} =
               Notifications.notify_for_event(recipient.id, :like, %{
                 actor_id: actor.id,
                 title: "Muted interaction"
               })

      Social.block_user(recipient.id, actor.id)

      assert {:ok, :blocked_skipped} =
               Notifications.notify_for_event(recipient.id, :follow, %{
                 actor_id: actor.id,
                 title: "Blocked actor"
               })
    end
  end
end
