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

    test "creates and votes on a poll post in the feed", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      view |> element("#toggle-composer-btn") |> render_click()

      view
      |> form("#feed-post-form", post: %{post_type: "poll", body: "Best runtime?"})
      |> render_change()

      view
      |> form("#feed-post-form",
        post: %{
          body: "Best runtime?",
          post_type: "poll",
          poll_option_1: "BEAM",
          poll_option_2: "JVM"
        }
      )
      |> render_submit()

      assert render(view) =~ "Best runtime?"
      assert render(view) =~ "BEAM"

      view
      |> element("button[phx-click='vote_poll'][phx-value-option='0']")
      |> render_click()

      assert render(view) =~ "100% (1)"
    end

    test "supports drafts tab and publishing drafts", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      view |> element("#toggle-composer-btn") |> render_click()

      assert view
             |> form("#feed-post-form",
               post: %{body: "Drafted build update", status: "draft"}
             )
             |> render_submit() =~ "Draft saved."

      view |> element("button[role='tab'][phx-value-tab='drafts']") |> render_click()
      assert render(view) =~ "Drafted build update"

      view |> element("button[phx-click='publish_draft']") |> render_click()
      assert render(view) =~ "Draft published."
    end

    test "navigates to /posts/:id for nested comments, author edits, and isolation", %{
      conn: conn,
      user: author
    } do
      post = post_fixture(%{user_id: author.id, body: "Initial release notes"})
      {:ok, view, html} = live(conn, ~p"/posts/#{post.id}")

      assert html =~ "Initial release notes"

      view
      |> form("#post-comment-form", comment: %{body: "First comment"})
      |> render_submit()

      assert render(view) =~ "First comment"

      view |> element("button[phx-click='start_reply']") |> render_click()

      view
      |> form("#reply-comment-form", reply: %{body: "Nested reply"})
      |> render_submit()

      assert render(view) =~ "Nested reply"

      {:ok, quote_view, _} = live(conn, ~p"/posts/#{post.id}?quote=1")

      assert {:error, {:live_redirect, %{to: "/posts/" <> _}}} =
               quote_view
               |> form("#quote-post-form", quote: %{body: "Quoting myself"})
               |> render_submit()

      {:ok, edit_view, _} = live(conn, ~p"/posts/#{post.id}?edit=1")

      assert edit_view
             |> form("#edit-post-form", post: %{body: "Edited release notes"})
             |> render_submit() =~ "Edited release notes"

      stranger = Red.AccountsFixtures.user_fixture()
      stranger_conn = log_in_user(build_conn(), stranger)

      private_post =
        post_fixture(%{user_id: author.id, body: "Secret draft", visibility: "private"})

      {:ok, _view, restricted_html} = live(stranger_conn, ~p"/posts/#{private_post.id}")
      assert restricted_html =~ "Post unavailable"
      refute restricted_html =~ "Secret draft"
    end
  end
end
