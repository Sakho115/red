defmodule RedWeb.PageControllerTest do
  use RedWeb.ConnCase

  test "GET / redirects unauthenticated visitors to sign-in", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert redirected_to(conn) == ~p"/sign-in"
  end

  test "GET /landing renders the public Project Red landing page", %{conn: conn} do
    conn = get(conn, ~p"/landing")
    html = html_response(conn, 200)
    assert html =~ "Project Red"
    assert html =~ "Frequently Asked Questions"
  end

  test "GET /health returns ok status", %{conn: conn} do
    conn = get(conn, ~p"/health")
    assert %{"status" => "ok", "app" => "red"} = json_response(conn, 200)
  end
end
