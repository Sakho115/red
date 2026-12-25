defmodule RedWeb.FrontmanLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest

  describe "RedWeb.FrontmanLive Virtual Engine" do
    test "renders default Red Frontman SDUI engine interface on /frontman", %{conn: conn} do
      {:ok, _view, html} = live(conn, ~p"/frontman")

      assert html =~ "Red Frontman Engine"
      assert html =~ "SDUI"
      assert html =~ "Red Passkey Identity"
      assert html =~ "Red Decentralized Feed"
      assert html =~ "Red IPFS Vault Storage"
    end

    test "renders custom slug layout view on /frontman/:slug", %{conn: conn} do
      slug = "custom-community-hub"
      {:ok, _view, html} = live(conn, ~p"/frontman/#{slug}")

      assert html =~ "Red Frontman Engine"
      assert html =~ "Widgets Loaded"
    end
  end
end
