defmodule RedWeb.ListingLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest
  import Red.MarketplaceFixtures

  @create_attrs %{
    title: "LiveView Starter Kit",
    description: "Accessible Tailwind v4 components for Phoenix",
    price_or_exchange: "Free / MIT"
  }
  @invalid_attrs %{title: "", description: "", price_or_exchange: ""}

  defp create_listing(%{user: user}) do
    listing = listing_fixture(seller_id: user.id)
    %{listing: listing}
  end

  describe "Developer Resources" do
    setup [:register_and_log_in_user]

    test "shows empty state and payments-disabled notice", %{conn: conn} do
      {:ok, _view, html} = live(conn, ~p"/marketplace")

      assert html =~ "Developer Resources"
      assert html =~ "No resources listed yet"
      assert html =~ "Payments, escrow, and token transfers are intentionally disabled"
    end

    test "lists published developer resources", %{conn: conn, user: user} do
      %{listing: listing} = create_listing(%{user: user})
      {:ok, _view, html} = live(conn, ~p"/marketplace")

      assert html =~ listing.title
      assert html =~ listing.description
    end

    test "validates and publishes a new resource listing", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/marketplace")

      view |> element("button", "Share resource") |> render_click()
      assert has_element?(view, "#listing-form")

      assert view
             |> form("#listing-form", listing: @invalid_attrs)
             |> render_submit() =~ "can&#39;t be blank"

      html =
        view
        |> form("#listing-form", listing: @create_attrs)
        |> render_submit()

      assert html =~ "Resource listing published."
      assert html =~ "LiveView Starter Kit"
    end

    test "allows saving, applying, and reporting an opportunity listing", %{conn: conn} do
      creator = Red.AccountsFixtures.user_fixture()
      listing = listing_fixture(seller_id: creator.id, category: "open_source")

      {:ok, view, html} = live(conn, ~p"/marketplace")
      assert html =~ "does not independently verify employers"

      assert view |> element("#save-listing-#{listing.id}") |> render_click() =~ "Saved"

      view |> element("#apply-listing-#{listing.id}") |> render_click()
      assert has_element?(view, "#apply-form-#{listing.id}")

      assert view
             |> form("#apply-form-#{listing.id}",
               application: %{message: "I would love to collaborate on this repo."}
             )
             |> render_submit() =~ "Applied"
    end
  end
end
