defmodule RedWeb.CommunitiesLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest
  import Red.AccountsFixtures

  alias Red.Communities

  describe "Communities workspace, visibility, channels, invites, and approvals" do
    setup [:register_and_log_in_user]

    test "creates community, creates channel, generates invite, and lets peer accept", %{
      conn: conn,
      user: owner
    } do
      {:ok, view, _html} = live(conn, ~p"/dms?new=community")

      {:error, {:live_redirect, %{to: server_path}}} =
        view
        |> form("#create-community-form",
          server: %{
            name: "Elixir Builders",
            category: "backend",
            visibility: "private",
            description: "Private systems group",
            rules: "Share benchmarks"
          }
        )
        |> render_submit()

      {:ok, server_view, server_html} = live(conn, server_path)
      assert server_html =~ "Elixir Builders"
      assert has_element?(server_view, "#community-channel-sidebar")

      server_view |> element("#open-create-channel-btn") |> render_click()

      {:error, {:live_redirect, %{to: channel_path}}} =
        server_view
        |> form("#create-channel-form",
          channel: %{name: "releases", type: "announcement", topic: "Release notes"}
        )
        |> render_submit()

      {:ok, _ch_view, ch_html} = live(conn, channel_path)
      assert ch_html =~ "#releases"

      peer = user_fixture()
      peer_conn = log_in_user(build_conn(), peer)

      {:ok, _locked_view, locked_html} = live(peer_conn, server_path)
      assert locked_html =~ "Private Community"
      refute locked_html =~ "Share benchmarks"

      server_id = Path.basename(server_path)
      {:ok, invite} = Communities.create_invite_authorized(server_id, owner.id)

      {:ok, invite_view, invite_html} = live(peer_conn, ~p"/invite/#{invite.code}")
      assert invite_html =~ "Elixir Builders"

      assert {:error, {:live_redirect, %{to: ^server_path}}} =
               invite_view |> element("#accept-invite-btn") |> render_click()
    end

    test "restricted community supports membership request and owner approval", %{
      conn: owner_conn,
      user: owner
    } do
      {:ok, server} =
        Communities.create_server(
          %{name: "Restricted Circle", visibility: "restricted"},
          owner.id
        )

      applicant = user_fixture()
      app_conn = log_in_user(build_conn(), applicant)

      {:ok, app_view, _} = live(app_conn, ~p"/s/#{server.id}")
      app_view |> element("#request-join-community-btn") |> render_click()
      assert render(app_view) =~ "Membership request sent"

      {:ok, owner_view, owner_html} = live(owner_conn, ~p"/s/#{server.id}")
      assert owner_html =~ applicant.username

      owner_view
      |> element("#membership-requests-panel button[phx-value-decision='approved']")
      |> render_click()

      assert render(owner_view) =~ "approved"
      assert Communities.get_server_member(server.id, applicant.id)
    end
  end
end
