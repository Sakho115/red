defmodule RedWeb.ExploreSearchOnboardingTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest
  import Red.AccountsFixtures
  import Red.CommunitiesFixtures
  import Red.ProjectsFixtures

  describe "Onboarding, Explore, Global Search & Settings Appeals" do
    setup [:register_and_log_in_user]

    test "completes onboarding without requiring a wallet", %{conn: conn, user: user} do
      {:ok, view, html} = live(conn, ~p"/onboarding")
      assert html =~ "Welcome to Project Red"

      assert {:error, {:live_redirect, %{to: "/"}}} =
               view
               |> form("#onboarding-form",
                 profile: %{
                   username: user.username,
                   display_name: "Onboarded Builder",
                   bio: "Systems engineer",
                   skills: "Elixir, PostgreSQL",
                   programming_languages: "Elixir"
                 }
               )
               |> render_submit()

      {:ok, updated} = Red.Accounts.get(user.id)
      refute is_nil(updated.onboarding_completed_at)
      assert updated.display_name == "Onboarded Builder"
    end

    test "discovers public content and respects private items in SearchLive", %{
      conn: conn,
      user: owner
    } do
      other = user_fixture()
      pub_server = server_fixture(owner_id: other.id, name: "Elixir Guild", visibility: "public")

      priv_proj =
        project_fixture(owner_id: other.id, name: "Secret Stealth Project", visibility: "private")

      pub_proj =
        project_fixture(owner_id: owner.id, name: "Public Telemetry Kit", visibility: "public")

      {:ok, explore_view, html} = live(conn, ~p"/explore")
      assert html =~ pub_server.name
      assert html =~ pub_proj.name
      refute html =~ priv_proj.name

      assert explore_view
             |> element("button[phx-click='join_server'][phx-value-id='#{pub_server.id}']")
             |> render_click() =~ "Joined community."

      {:ok, search_view, _html} = live(conn, ~p"/search")

      results_html =
        search_view
        |> form("#global-search-form", q: "Telemetry")
        |> render_submit()

      assert results_html =~ "Public Telemetry Kit"
      refute results_html =~ "Secret Stealth Project"
    end

    test "submits a moderation appeal from Settings Data tab", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/settings")
      view |> element("button[phx-click='switch_tab'][phx-value-tab='data']") |> render_click()

      assert has_element?(view, "#moderation-appeal-form")

      html =
        view
        |> form("#moderation-appeal-form",
          appeal: %{
            subject: "Appeal false positive warning",
            message: "This was a benign technical benchmark post."
          }
        )
        |> render_submit()

      assert html =~ "Moderation appeal submitted for review."
      assert html =~ "Appeal false positive warning"
    end
  end
end
