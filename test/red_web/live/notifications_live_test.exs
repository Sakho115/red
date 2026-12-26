defmodule RedWeb.NotificationsLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest
  import Red.AccountsFixtures

  alias Red.Notifications

  describe "Notifications Center" do
    setup [:register_and_log_in_user]

    test "renders notifications with deep links and marks items read", %{conn: conn, user: user} do
      actor = user_fixture()

      {:ok, n1} =
        Notifications.notify_for_event(user.id, :follow, %{
          actor_id: actor.id,
          title: "@#{actor.username} followed you",
          body: "Check out their profile",
          link: "/u/#{actor.username}"
        })

      {:ok, n2} =
        Notifications.notify_for_event(user.id, :mention, %{
          actor_id: actor.id,
          title: "@#{actor.username} mentioned you",
          body: "Hello there",
          link: "/notifications"
        })

      {:ok, view, html} = live(conn, ~p"/notifications")

      assert html =~ "@#{actor.username} followed you"
      assert has_element?(view, "#notification-#{n1.id} a[href='/u/#{actor.username}']")

      view
      |> element("#notification-#{n1.id} button[phx-click='mark_read']")
      |> render_click()

      assert Notifications.get_unread_count(user.id) == 1
      refute has_element?(view, "#notification-#{n1.id} button[phx-click='mark_read']")

      view |> element("#mark-all-read-btn") |> render_click()
      assert Notifications.get_unread_count(user.id) == 0
      refute has_element?(view, "#notification-#{n2.id} button[phx-click='mark_read']")
    end
  end
end
