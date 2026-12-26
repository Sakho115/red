defmodule RedWeb.UserAuth do
  @moduledoc """
  Session authentication plugs and LiveView `on_mount` hooks for Project Red.
  """
  use RedWeb, :verified_routes

  import Plug.Conn
  import Phoenix.Controller

  alias Red.Accounts

  def fetch_current_user(conn, _opts) do
    {user_token, conn} = ensure_user_token(conn)
    user = user_token && get_user_by_session_token(user_token)

    if user && not is_nil(user.suspended_at) do
      conn
      |> renew_session()
      |> assign(:current_user, nil)
    else
      assign(conn, :current_user, user)
    end
  end

  def log_in_user(conn, user, _params \\ %{}) do
    if not is_nil(Map.get(user, :suspended_at)) do
      conn
      |> renew_session()
      |> put_flash(:error, "This account has been suspended.")
      |> redirect(to: ~p"/sign-in")
    else
      user_agent = get_req_header(conn, "user-agent") |> List.first()
      ip_address = conn.remote_ip |> Tuple.to_list() |> Enum.join(".")

      token_attrs = %{
        user_id: user.id,
        type: :session,
        user_agent: user_agent,
        ip_address: ip_address,
        device_name: parse_device_name(user_agent)
      }

      {:ok, token} = Accounts.create_token(token_attrs)
      encoded_token = Base.encode64(token.value, padding: false)
      user_return_to = get_session(conn, :user_return_to)

      conn
      |> renew_session()
      |> put_session(:user_token, encoded_token)
      |> put_session(:live_socket_id, "users_sessions:#{encoded_token}")
      |> redirect(to: user_return_to || signed_in_path(user))
    end
  end

  defp parse_device_name(nil), do: "Unknown Device"

  defp parse_device_name(ua) do
    cond do
      String.contains?(ua, "iPhone") -> "iPhone"
      String.contains?(ua, "Android") -> "Android"
      String.contains?(ua, "Windows") -> "Windows PC"
      String.contains?(ua, "Macintosh") -> "Mac"
      String.contains?(ua, "Linux") -> "Linux PC"
      true -> "Other Device"
    end
  end

  defp signed_in_path(%{onboarding_completed_at: nil}), do: ~p"/onboarding"
  defp signed_in_path(_user), do: ~p"/"

  @doc """
  Logs out only the current browser session (without wiping all other devices
  and without crashing if `current_user` is nil).
  """
  def log_out_user(conn) do
    if user_token = get_session(conn, :user_token) do
      case Base.decode64(user_token, padding: false) do
        {:ok, raw_token} -> Accounts.delete_session_token_value(raw_token)
        :error -> :ok
      end
    end

    if live_socket_id = get_session(conn, :live_socket_id) do
      RedWeb.Endpoint.broadcast(live_socket_id, "disconnect", %{})
    end

    conn
    |> renew_session()
    |> redirect(to: ~p"/landing")
  end

  defp renew_session(conn) do
    delete_csrf_token()

    conn
    |> configure_session(renew: true)
    |> clear_session()
  end

  defp ensure_user_token(conn) do
    if token = get_session(conn, :user_token) do
      {token, conn}
    else
      {nil, conn}
    end
  end

  def get_user_by_session_token(token_value) when is_binary(token_value) do
    case Base.decode64(token_value, padding: false) do
      {:ok, decoded} ->
        case Accounts.get_by_token(decoded) do
          {:ok, user} -> user
          _ -> nil
        end

      _ ->
        nil
    end
  end

  def get_user_by_session_token(_), do: nil

  def require_authenticated_user(conn, _opts) do
    if conn.assigns[:current_user] do
      conn
    else
      conn
      |> Phoenix.Controller.put_flash(:error, "You must log in to access this page.")
      |> Phoenix.Controller.redirect(to: ~p"/sign-in")
      |> halt()
    end
  end

  def require_admin_user(conn, _opts) do
    case conn.assigns[:current_user] do
      %{role: "admin"} ->
        conn

      nil ->
        conn
        |> Phoenix.Controller.put_flash(:error, "You must log in to access this page.")
        |> Phoenix.Controller.redirect(to: ~p"/sign-in")
        |> halt()

      _user ->
        conn
        |> Phoenix.Controller.put_flash(:error, "Administrator privileges are required.")
        |> Phoenix.Controller.redirect(to: ~p"/")
        |> halt()
    end
  end

  def on_mount(:mount_current_user, _params, session, socket) do
    {:cont, mount_current_user(socket, session)}
  end

  def on_mount(:ensure_authenticated, _params, session, socket) do
    socket = mount_current_user(socket, session)

    if socket.assigns.current_user && is_nil(socket.assigns.current_user.suspended_at) do
      socket =
        Phoenix.Component.assign_new(socket, :system_announcements, fn ->
          Red.Moderation.list_active_announcements()
        end)

      {:cont, socket}
    else
      msg =
        if socket.assigns.current_user,
          do: "This account has been suspended.",
          else: "You must log in to access this page."

      socket =
        socket
        |> Phoenix.LiveView.put_flash(:error, msg)
        |> Phoenix.LiveView.redirect(to: ~p"/sign-in")

      {:halt, socket}
    end
  end

  def on_mount(:ensure_admin, _params, session, socket) do
    socket = mount_current_user(socket, session)

    case socket.assigns.current_user do
      %{role: "admin", suspended_at: nil} ->
        {:cont, socket}

      nil ->
        {:halt,
         socket
         |> Phoenix.LiveView.put_flash(:error, "You must log in to access this page.")
         |> Phoenix.LiveView.redirect(to: ~p"/sign-in")}

      %{suspended_at: suspended_at} when not is_nil(suspended_at) ->
        {:halt,
         socket
         |> Phoenix.LiveView.put_flash(:error, "This account has been suspended.")
         |> Phoenix.LiveView.redirect(to: ~p"/sign-in")}

      _ ->
        {:halt,
         socket
         |> Phoenix.LiveView.put_flash(:error, "Administrator privileges are required.")
         |> Phoenix.LiveView.redirect(to: ~p"/")}
    end
  end

  defp mount_current_user(socket, session) do
    socket =
      Phoenix.Component.assign_new(socket, :current_user, fn ->
        if user_token = session["user_token"] do
          get_user_by_session_token(user_token)
        end
      end)

    socket
    |> Phoenix.Component.assign_new(:muted, fn -> false end)
    |> Phoenix.Component.assign_new(:deafened, fn -> false end)
  end
end
