defmodule RedWeb.AdminLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest
  import Red.AccountsFixtures
  import Red.Social.TimelineFixtures

  alias Red.Moderation
  alias Red.Social.Timeline

  describe "Zade Admin Control Plane" do
    test "blocks non-admin access cleanly" do
      member = user_fixture(%{role: "member"})
      conn = log_in_user(build_conn(), member)
      assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/admin")
    end

    test "manages announcements, users, reported content removal, appeals, and Oban monitor" do
      admin =
        user_fixture()
        |> Red.Accounts.User.system_changeset(%{role: "admin"})
        |> Red.Repo.update!()

      member = user_fixture(%{username: "flagged_member"})
      post = post_fixture(%{user_id: member.id, body: "Suspicious airdrop spam link"})

      {:ok, report} =
        Timeline.create_report(%{
          reporter_id: admin.id,
          target_type: "post",
          target_id: post.id,
          reason: "Spam link"
        })

      {:ok, appeal} =
        Moderation.submit_appeal(member, %{
          subject: "Review post warning",
          message: "I deleted the broken mirror link."
        })

      conn = log_in_user(build_conn(), admin)
      {:ok, view, html} = live(conn, ~p"/admin")

      assert html =~ "Zade Control Plane"
      assert html =~ "Oban Background Jobs Monitor"

      ann_html =
        view
        |> form("#admin-announcement-form",
          announcement: %{
            title: "Planned Maintenance",
            body: "Database upgrade at 02:00 UTC.",
            severity: "info"
          }
        )
        |> render_submit()

      assert ann_html =~ "System announcement published."

      assert {:ok, _explore_view, explore_html} = live(conn, ~p"/explore")
      assert explore_html =~ "Planned Maintenance"

      assert view |> element("#remove-report-content-#{report.id}") |> render_click() =~
               "Content removed and report resolved."

      assert_raise Ecto.NoResultsError, fn -> Timeline.get_post!(post.id) end

      assert view
             |> element(
               "button[phx-click='review_appeal'][phx-value-id='#{appeal.id}'][phx-value-status='approved']"
             )
             |> render_click() =~ "Appeal approved."

      suspend_html =
        view
        |> element("#admin-user-#{member.id} button[phx-click='toggle_suspend']")
        |> render_click()

      assert suspend_html =~ "Account suspended."
      {:ok, reloaded_member} = Red.Accounts.get(member.id)
      refute is_nil(reloaded_member.suspended_at)

      assert render_click(view, "set_user_role", %{"id" => admin.id, "role" => "member"}) =~
               "You cannot remove your own administrator role."

      assert render_click(view, "resolve_report", %{
               "id" => Ecto.ULID.generate(),
               "status" => "dismissed"
             }) =~ "Could not update report status."
    end
  end
end
