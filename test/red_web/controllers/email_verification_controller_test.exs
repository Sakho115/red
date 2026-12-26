defmodule RedWeb.EmailVerificationControllerTest do
  use RedWeb.ConnCase

  alias Red.Accounts

  test "GET /auth/verify-email/:token marks email as verified", %{conn: conn} do
    user = Red.AccountsFixtures.user_fixture()
    refute user.email_verified_at
    {:ok, token} = Accounts.create_email_verification_token(user)

    conn = get(conn, ~p"/auth/verify-email/#{token}")
    assert redirected_to(conn) == ~p"/settings"

    {:ok, reloaded} = Accounts.get(user.id)
    assert reloaded.email_verified_at
  end

  test "GET /auth/verify-email/:token rejects invalid token", %{conn: conn} do
    conn = get(conn, ~p"/auth/verify-email/invalid-token")
    assert redirected_to(conn) == ~p"/settings"
    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "invalid"
  end
end
