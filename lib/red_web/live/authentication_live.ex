defmodule RedWeb.AuthenticationLive do
  @moduledoc """
  Unified authentication and registration LiveView supporting:
  - Email + Password sign-in and account registration
  - Passwordless Email OTP
  - Passwordless Magic Link
  - Link to optional WebAuthn Passkey registration and password reset
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Accounts.{User, UserToken}

  @impl true
  def mount(_params, _session, socket) do
    if socket.assigns[:current_user] do
      {:ok, push_navigate(socket, to: ~p"/", replace: true)}
    else
      mode = if socket.assigns.live_action == :sign_up, do: :register, else: :sign_in

      {:ok,
       socket
       |> assign(:page_title, if(mode == :register, do: "Create Account", else: "Sign In"))
       |> assign(:mode, mode)
       |> assign(:step, :email)
       |> assign(:email, nil)
       |> assign(:user, nil)
       |> assign(:token_form, nil)
       |> assign(:password_form, to_form(%{"email" => "", "password" => ""}, as: :user))
       |> assign(:register_form, to_form(User.registration_changeset(%User{}, %{})))
       |> assign(:username_status, nil)}
    end
  end

  @impl true
  def handle_event("switch_mode", %{"mode" => mode_str}, socket) do
    mode = if mode_str == "register", do: :register, else: :sign_in

    {:noreply,
     socket
     |> assign(:mode, mode)
     |> assign(:step, :email)
     |> assign(:page_title, if(mode == :register, do: "Create Account", else: "Sign In"))}
  end

  def handle_event("validate", %{"email" => email}, socket) do
    {:noreply, assign(socket, :email, email)}
  end

  def handle_event("validate_registration", %{"user" => params}, socket) do
    changeset =
      %User{}
      |> User.registration_changeset(params)
      |> Map.put(:action, :validate)

    username = Map.get(params, "username", "") |> String.trim()

    username_status =
      cond do
        username == "" -> nil
        Accounts.username_available?(username) -> :available
        true -> :taken
      end

    {:noreply,
     socket
     |> assign(:register_form, to_form(changeset))
     |> assign(:username_status, username_status)}
  end

  def handle_event("register_password", %{"user" => params}, socket) do
    if registration_open?() do
      case Accounts.register_with_password(params) do
        {:ok, user} ->
          with {:ok, token} <- Accounts.create_email_verification_token(user) do
            %{to: user.email, token: token, kind: "verify_email"}
            |> Red.Workers.EmailWorker.new()
            |> Oban.insert()
          end

          establish_session_form(socket, user)

        {:error, %Ecto.Changeset{} = changeset} ->
          {:noreply,
           socket
           |> assign(:register_form, to_form(changeset))
           |> put_flash(:error, "Please review the highlighted registration fields.")}
      end
    else
      {:noreply, put_flash(socket, :error, "New registrations are currently closed.")}
    end
  end

  def handle_event("sign_in_password", %{"user" => params}, socket) do
    email = Map.get(params, "email", "")
    password = Map.get(params, "password", "")

    case Accounts.authenticate_by_email_and_password(email, password) do
      {:ok, user} ->
        establish_session_form(socket, user)

      {:error, :suspended} ->
        {:noreply, put_flash(socket, :error, "This account has been suspended.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Invalid email or password.")}
    end
  end

  def handle_event("submit_email", %{"email" => email}, socket) do
    case Accounts.create_or_get_user(email) do
      {:ok, user} ->
        case Accounts.generate_user_otp(user) do
          {:ok, code} ->
            %{to: email, code: code}
            |> Red.Workers.EmailWorker.new()
            |> Oban.insert()

            {:noreply,
             socket
             |> assign(:step, :otp)
             |> assign(:email, email)
             |> assign(:user, user)
             |> put_flash(:info, "A 6-digit code has been sent to your email.")}

          {:error, _} ->
            {:noreply, put_flash(socket, :error, "Could not generate OTP. Please try again.")}
        end

      {:error, :suspended} ->
        {:noreply, put_flash(socket, :error, "This account has been suspended.")}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Invalid email format.")}
    end
  end

  def handle_event("submit_magic_link", %{"email" => email}, socket) do
    case Accounts.create_or_get_user(email) do
      {:ok, user} ->
        case Accounts.generate_user_magic_link(user) do
          {:ok, token} ->
            %{to: email, token: token}
            |> Red.Workers.EmailWorker.new()
            |> Oban.insert()

            {:noreply,
             socket
             |> put_flash(
               :info,
               "A magic link has been sent to your email. You can close this tab."
             )}

          {:error, _} ->
            {:noreply,
             put_flash(socket, :error, "Could not generate Magic Link. Please try again.")}
        end

      {:error, :suspended} ->
        {:noreply, put_flash(socket, :error, "This account has been suspended.")}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Invalid email format.")}
    end
  end

  def handle_event("submit_otp", %{"otp" => otp}, socket) do
    %{user: user} = socket.assigns

    case Accounts.verify_user_otp(user, otp) do
      {:ok, user} ->
        establish_session_form(socket, user)

      {:error, :suspended} ->
        {:noreply, put_flash(socket, :error, "This account has been suspended.")}

      {:error, :invalid_or_expired} ->
        {:noreply, put_flash(socket, :error, "Invalid or expired OTP. Please request a new one.")}
    end
  end

  def handle_event("back_to_email", _params, socket) do
    {:noreply,
     socket
     |> assign(:step, :email)
     |> assign(:user, nil)}
  end

  defp establish_session_form(socket, user) do
    case Accounts.create_token(%{user_id: user.id, type: :session}) do
      {:ok, %UserToken{value: token_value}} ->
        encoded_token = Base.encode64(token_value, padding: false)
        token_attrs = %{"value" => encoded_token}
        {:noreply, assign(socket, :token_form, to_form(token_attrs, as: "token"))}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Failed to establish a secure session.")}
    end
  end

  defp registration_open? do
    if Process.whereis(Red.Zade.PolicyEnforcer) do
      Red.Zade.PolicyEnforcer.get(:registration_open) != false
    else
      true
    end
  end
end
