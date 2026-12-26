defmodule RedWeb.SessionController do
  use RedWeb, :controller
  alias RedWeb.UserAuth

  def create(conn, %{"value" => encoded_token}) do
    case UserAuth.get_user_by_session_token(encoded_token) do
      %{suspended_at: suspended_at} when not is_nil(suspended_at) ->
        delete_handoff_token(encoded_token)

        conn
        |> put_flash(:error, "This account has been suspended.")
        |> redirect(to: ~p"/sign-in")

      %{} = user ->
        delete_handoff_token(encoded_token)

        conn
        |> put_flash(:info, "Signed in successfully!")
        |> UserAuth.log_in_user(user)

      nil ->
        conn
        |> put_flash(:error, "Invalid or expired session token.")
        |> redirect(to: ~p"/sign-in")
    end
  end

  defp delete_handoff_token(encoded_token) do
    case Base.decode64(encoded_token, padding: false) do
      {:ok, raw_token} -> Red.Accounts.delete_session_token_value(raw_token)
      :error -> :ok
    end
  end

  def delete(conn, _params) do
    conn
    |> put_flash(:info, "Logged out successfully.")
    |> UserAuth.log_out_user()
  end
end
