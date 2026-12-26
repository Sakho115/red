defmodule RedWeb.MagicLinkControllerTest do
  use RedWeb.ConnCase
  alias Red.Accounts
  import Red.AccountsFixtures

  describe "GET /auth/magic/:token" do
    test "logs in user with valid token", %{conn: conn} do
      user = user_fixture()
      {:ok, token} = Accounts.generate_user_magic_link(user)

      conn = get(conn, ~p"/auth/magic/#{token}")
      assert redirected_to(conn) == ~p"/onboarding"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Welcome back"
      assert get_session(conn, :user_token)

      # Consumed single-use magic link cannot be replayed
      reused_conn = get(build_conn(), ~p"/auth/magic/#{token}")
      assert redirected_to(reused_conn) == ~p"/sign-in"
      assert Phoenix.Flash.get(reused_conn.assigns.flash, :error) =~ "Invalid or expired"
    end

    test "fails with invalid token", %{conn: conn} do
      conn = get(conn, ~p"/auth/magic/invalid")
      assert redirected_to(conn) == ~p"/sign-in"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Invalid or expired"
    end
  end
end
