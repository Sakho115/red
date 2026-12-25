defmodule RedWeb.PostLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest
  import Red.Social.TimelineFixtures

  @create_attrs %{
    body: "Shipping a real-time Phoenix feed update #elixir",
    post_type: "text",
    visibility: "public",
    github_url: "https://github.com/example/red",
    code_snippet: "IO.puts(:ok)"
  }
  @invalid_attrs %{body: ""}

  defp create_post(%{user: user}) do
    post = post_fixture(%{user_id: user.id})
    %{post: post}
  end

  describe "Home Feed" do
    setup [:register_and_log_in_user, :create_post]

    test "lists published posts on the home feed", %{conn: conn, post: post} do
      {:ok, view, html} = live(conn, ~p"/")

      assert html =~ "Home Feed"
      assert html =~ post.body
      assert has_element?(view, "#post-card-#{post.id}")
    end

    test "validates and publishes a new post", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      view |> element("#toggle-composer-btn") |> render_click()
      assert has_element?(view, "#feed-post-form")

      assert view
             |> form("#feed-post-form", post: @invalid_attrs)
             |> render_change() =~ "can&#39;t be blank"

      html =
        view
        |> form("#feed-post-form", post: @create_attrs)
        |> render_submit()

      assert html =~ "Post published."
      assert html =~ "Shipping a real-time Phoenix feed update #elixir"
    end

    test "filters posts on the build logs tab", %{conn: conn, user: user} do
      build_log = post_fixture(%{user_id: user.id, post_type: "build_log", body: "Build log #1"})
      regular = post_fixture(%{user_id: user.id, post_type: "text", body: "General update"})

      {:ok, view, _html} = live(conn, ~p"/")

      view |> element("button[role='tab'][phx-value-tab='build_logs']") |> render_click()

      assert has_element?(view, "#post-card-#{build_log.id}")
      refute has_element?(view, "#post-card-#{regular.id}")
    end

    test "toggles likes, bookmarks, and reports on a post", %{conn: conn, post: post} do
      {:ok, view, _html} = live(conn, ~p"/")

      view
      |> element("#post-card-#{post.id} button[phx-click='toggle_like']")
      |> render_click()

      assert has_element?(
               view,
               "#post-card-#{post.id} button[phx-click='toggle_like'] span",
               "1"
             )

      assert view
             |> element("#post-card-#{post.id} button[phx-click='toggle_bookmark']")
             |> render_click() =~ "Saved to bookmarks."

      assert view
             |> element("#post-card-#{post.id} button[phx-click='report_post']")
             |> render_click() =~ "Report submitted for moderator review."
    end

    test "reports unconfigured IPFS honestly when pinning a post", %{conn: conn, post: post} do
      {:ok, view, _html} = live(conn, ~p"/")

      html =
        view
        |> element("#post-card-#{post.id} button[phx-click='request_ipfs_pin']")
        |> render_click()

      assert html =~ "IPFS pinning is not configured on this server yet."
    end
  end
end
