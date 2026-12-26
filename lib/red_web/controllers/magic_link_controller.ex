defmodule RedWeb.MagicLinkController do
  use RedWeb, :controller
  alias Red.Accounts

  def show(conn, %{"token" => token}) do
    case Accounts.verify_user_magic_link(token) do
      {:ok, user} ->
        conn
        |> put_flash(:info, "Welcome back, #{user.username}!")
        |> RedWeb.UserAuth.log_in_user(user)

      {:error, :suspended} ->
        conn
        |> put_flash(:error, "This account has been suspended.")
        |> redirect(to: ~p"/sign-in")

      {:error, _reason} ->
        conn
        |> put_flash(:error, "Invalid or expired magic link.")
        |> redirect(to: ~p"/sign-in")
    end
  end
end
