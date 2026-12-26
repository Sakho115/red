defmodule RedWeb.HackathonLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest
  import Red.EventsFixtures

  @create_attrs %{
    title: "Red Community Hackathon",
    event_type: "hackathon",
    description: "Collaborative open-source sprint",
    start_date: "2026-06-01T10:00:00Z",
    end_date: "2026-06-02T18:00:00Z",
    location: "Online"
  }
  @invalid_attrs %{title: "", start_date: "", end_date: ""}

  defp create_hackathon(_) do
    hackathon = hackathon_fixture()
    %{hackathon: hackathon}
  end

  describe "Events" do
    setup [:register_and_log_in_user]

    test "shows empty state when no events exist", %{conn: conn} do
      {:ok, _view, html} = live(conn, ~p"/events")

      assert html =~ "Events"
      assert html =~ "No events scheduled"
    end

    test "lists events and handles registration", %{conn: conn} do
      %{hackathon: hackathon} = create_hackathon(%{})
      {:ok, view, html} = live(conn, ~p"/events")

      assert html =~ hackathon.title

      register_selector = "button[phx-click='register'][phx-value-id='#{hackathon.id}']"
      assert view |> element(register_selector) |> render_click() =~ "Registered for event."

      assert view
             |> element(register_selector)
             |> render_click() =~ "You are already registered."
    end

    test "validates and creates a new event", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/events")

      view |> element("button", "New event") |> render_click()
      assert has_element?(view, "#event-form")

      assert view
             |> form("#event-form", hackathon: @invalid_attrs)
             |> render_submit() =~ "can&#39;t be blank"

      html =
        view
        |> form("#event-form", hackathon: @create_attrs)
        |> render_submit()

      assert html =~ "Event created."
      assert html =~ "Red Community Hackathon"
    end

    test "supports canceling registration and rendering .ics export links", %{conn: conn} do
      %{hackathon: hackathon} = create_hackathon(%{})
      {:ok, view, html} = live(conn, ~p"/events")

      assert html =~ "Download .ics"

      view
      |> element("button[phx-click='register'][phx-value-id='#{hackathon.id}']")
      |> render_click()

      assert view
             |> element("button[phx-click='unregister'][phx-value-id='#{hackathon.id}']")
             |> render_click() =~ "Registration cancelled."
    end
  end
end
