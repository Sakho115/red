defmodule RedWeb.EmailVerificationController do
  use RedWeb, :controller

  alias Red.Accounts

  def show(conn, %{"token" => token}) do
    case Accounts.verify_email_token(token) do
      {:ok, _user} ->
        conn
        |> put_flash(:info, "Your email address has been verified.")
        |> redirect(to: ~p"/settings")

      {:error, _reason} ->
        conn
        |> put_flash(:error, "This verification link is invalid or has expired.")
        |> redirect(to: ~p"/settings")
    end
  end
end
