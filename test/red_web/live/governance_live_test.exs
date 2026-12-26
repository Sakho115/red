defmodule RedWeb.GovernanceLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest

  describe "Community Governance" do
    setup [:register_and_log_in_user]

    test "creates a proposal and casts a ballot cleanly", %{conn: conn} do
      {:ok, view, html} = live(conn, ~p"/governance")
      assert html =~ "Community Proposals"

      view |> element("button", "New Proposal") |> render_click()
      assert has_element?(view, "#proposal-form")

      html =
        view
        |> form("#proposal-form",
          proposal: %{
            title: "Enable Dark Mode By Default",
            description: "Allow users to switch smoothly while keeping contrast high.",
            category: "product",
            options: "Support, Oppose"
          }
        )
        |> render_submit()

      assert html =~ "Governance proposal published."
      assert html =~ "Enable Dark Mode By Default"

      [proposal] = Red.Governance.list_proposals()

      vote_html =
        view
        |> element("#vote-#{proposal.id}-0")
        |> render_click()

      assert vote_html =~ "Vote recorded."
      refute has_element?(view, "#vote-#{proposal.id}-0")
    end
  end
end
