defmodule RedWeb.PasswordResetLive do
  @moduledoc """
  Password reset request (`/reset-password`) and single-use token confirmation
  (`/reset-password/:token`).
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Accounts.User

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Reset Password")
     |> assign(:request_form, to_form(%{"email" => ""}, as: :reset))
     |> assign(:reset_form, to_form(User.password_changeset(%User{}, %{})))
     |> assign(:token, nil)
     |> assign(:token_valid?, false)
     |> assign(:submitted?, false)}
  end

  @impl true
  def handle_params(%{"token" => token}, _uri, socket) do
    case Accounts.verify_password_reset_token(token) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> assign(:token, token)
         |> assign(:token_valid?, true)}

      {:error, _reason} ->
        {:noreply,
         socket
         |> assign(:token, token)
         |> assign(:token_valid?, false)
         |> put_flash(:error, "This password reset link is invalid or has expired.")}
    end
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  @impl true
  def handle_event("request_reset", %{"reset" => %{"email" => email}}, socket) do
    {:ok, :dispatched} = Accounts.dispatch_password_reset(email)

    {:noreply,
     socket
     |> assign(:submitted?, true)
     |> put_flash(
       :info,
       "If an active account matches that email, password reset instructions have been sent."
     )}
  end

  def handle_event("confirm_reset", %{"user" => params}, socket) do
    case Accounts.reset_user_password(socket.assigns.token, params) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> put_flash(:info, "Password updated. You can now sign in with your new password.")
         |> push_navigate(to: ~p"/sign-in")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :reset_form, to_form(changeset))}

      {:error, _reason} ->
        {:noreply,
         socket
         |> assign(:token_valid?, false)
         |> put_flash(:error, "This password reset link is invalid or has expired.")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <section class="min-h-screen flex items-center justify-center px-4 py-12 bg-[var(--color-bg)]">
        <div class="w-full max-w-md red-surface rounded-2xl p-6 sm:p-8 space-y-5">
          <div>
            <h1 class="text-xl font-bold tracking-tight">Reset your password</h1>
            <p class="text-xs text-[var(--color-text-muted)] mt-1">
              Single-use reset links expire after 1 hour.
            </p>
          </div>

          <%= if @live_action == :edit do %>
            <%= if @token_valid? do %>
              <.form
                for={@reset_form}
                id="reset-confirm-form"
                phx-submit="confirm_reset"
                class="space-y-4"
              >
                <.input
                  field={@reset_form[:password]}
                  type="password"
                  label="New password (8+ chars, letters & numbers)"
                  required
                />
                <button type="submit" class="w-full red-btn-primary py-2.5 text-sm cursor-pointer">
                  Update password
                </button>
              </.form>
            <% else %>
              <p class="text-sm text-[var(--color-danger)]">
                This reset link is invalid or has expired. Request a new link below.
              </p>
              <.link
                navigate={~p"/reset-password"}
                class="inline-block text-sm text-[var(--color-primary)] hover:underline"
              >
                Request another reset link
              </.link>
            <% end %>
          <% else %>
            <.form
              for={@request_form}
              id="reset-request-form"
              phx-submit="request_reset"
              class="space-y-4"
            >
              <.input
                field={@request_form[:email]}
                type="email"
                label="Email Address"
                placeholder="you@example.com"
                required
              />
              <button type="submit" class="w-full red-btn-primary py-2.5 text-sm cursor-pointer">
                Send reset instructions
              </button>
            </.form>
          <% end %>

          <div class="pt-2 border-t border-[var(--color-border)] text-center">
            <.link
              navigate={~p"/sign-in"}
              class="text-xs text-[var(--color-text-muted)] hover:underline"
            >
              Back to Sign In
            </.link>
          </div>
        </div>
      </section>
    </Layouts.app>
    """
  end
end
