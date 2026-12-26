defmodule RedWeb.ProfileLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest
  import Red.AccountsFixtures
  import Red.Social.TimelineFixtures

  describe "Public & Private Developer Profiles" do
    setup [:register_and_log_in_user]

    test "renders full developer profile details, pinned post, and reputation tabs", %{
      conn: conn,
      user: viewer
    } do
      dev =
        user_fixture(%{
          display_name: "Ada Lovelace",
          bio: "Systems architect",
          location: "London",
          timezone: "UTC+0",
          programming_languages: ["Elixir", "Rust"],
          skills: ["OTP", "Distributed Systems"],
          experience: [%{"role" => "Staff Engineer", "company" => "Red Labs", "period" => "2025"}],
          education: [%{"degree" => "BSc CS", "school" => "Tech Univ", "period" => "2020"}]
        })

      post = post_fixture(%{user_id: dev.id, body: "Pinned release update"})
      {:ok, _} = Red.Accounts.pin_post_for_user(dev, post.id)

      {:ok, view, html} = live(conn, ~p"/u/#{dev.username}")

      assert html =~ "Ada Lovelace"
      assert html =~ "Systems architect"
      assert html =~ "UTC+0"
      assert html =~ "Elixir"
      assert html =~ "Staff Engineer"
      assert html =~ "BSc CS"
      assert html =~ "Pinned Post"
      assert html =~ "Pinned release update"

      view
      |> element("button[phx-click='endorse_skill'][phx-value-skill='OTP']")
      |> render_click()

      assert render(view) =~ "Endorsed"

      view |> element("#profile-follow-btn") |> render_click()
      assert Red.Social.following?(viewer.id, dev.id)

      view |> element("button[role='tab'][phx-value-tab='achievements']") |> render_click()
      assert render(view) =~ "Transparent Reputation Breakdown"
    end

    test "hides profile contents when account is private or viewer is blocked", %{
      conn: conn,
      user: viewer
    } do
      private_user =
        user_fixture(%{
          display_name: "Secret Builder",
          bio: "Hidden bio detail",
          is_private: true
        })

      {:ok, _view, html} = live(conn, ~p"/u/#{private_user.username}")
      assert html =~ "This profile is private"
      refute html =~ "Hidden bio detail"

      # Owner can still view their own private profile
      owner_conn = log_in_user(build_conn(), private_user)
      {:ok, _owner_view, owner_html} = live(owner_conn, ~p"/u/#{private_user.username}")
      assert owner_html =~ "Secret Builder"
      assert owner_html =~ "Hidden bio detail"

      # Blocking also gates profile access
      blocker = user_fixture(%{bio: "Should be hidden when blocked"})
      {:ok, _} = Red.Social.block_user(blocker.id, viewer.id)

      {:ok, _blocked_view, blocked_html} = live(conn, ~p"/u/#{blocker.username}")
      assert blocked_html =~ "You cannot view this profile"
      refute blocked_html =~ "Should be hidden when blocked"
    end
  end
end
