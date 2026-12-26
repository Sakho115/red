defmodule RedWeb.WalletLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest

  describe "Identity & Web3 Dashboard" do
    setup [:register_and_log_in_user]

    test "generates SIWE challenge, refuses unverified link honestly, and shows reputation breakdown",
         %{conn: conn} do
      {:ok, view, html} = live(conn, ~p"/wallet")

      assert html =~ "Identity &amp; Web3"
      assert html =~ "Verifier Unconfigured"
      assert has_element?(view, "#portable-credentials-panel")
      assert html =~ "Contribution Reputation"

      addr = "0x1234567890abcdef1234567890abcdef12345678"

      challenge_html =
        view
        |> form("#wallet-challenge-form", challenge: %{address: addr})
        |> render_submit()

      assert challenge_html =~ "Sign this exact message with your wallet"
      assert has_element?(view, "#wallet-verify-form")

      sig = "0x" <> String.duplicate("a", 130)

      verify_html =
        view
        |> form("#wallet-verify-form", verify: %{signature: sig})
        |> render_submit()

      assert verify_html =~ "No secp256k1 signature verifier is configured"
    end
  end
end
