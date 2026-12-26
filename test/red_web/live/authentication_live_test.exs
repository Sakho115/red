defmodule RedWeb.AuthenticationLiveTest do
  use RedWeb.ConnCase
  import Phoenix.LiveViewTest

  alias Red.Accounts

  describe "AuthenticationLive" do
    test "renders the email prompt initially", %{conn: conn} do
      {:ok, _view, html} = live(conn, ~p"/sign-in")

      assert html =~ "Welcome to Red"
      assert html =~ "Email Address"
      assert html =~ "Continue with Email"
    end

    test "submitting a valid email creates user and transitions to OTP step", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/sign-in")
      email = "new_user@example.com"

      render_submit(form(view, "form[phx-submit=\"submit_email\"]", %{"email" => email}))

      assert render(view) =~ "Enter 6-digit Code"
      assert {:ok, _} = Accounts.create_or_get_user(email)
    end

    test "registers a new user with email, username, and validated password", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/sign-up")

      assert has_element?(view, "#auth-register-form")

      render_submit(
        form(view, "#auth-register-form",
          user: %{
            email: "builder1@example.com",
            username: "builder_one",
            password: "Password123"
          }
        )
      )

      assert has_element?(view, "#token-form")
      assert Accounts.get_user_by_username("builder_one")
    end

    test "authenticates with email and password and rejects wrong credentials generically", %{
      conn: conn
    } do
      {:ok, user} =
        Accounts.register_with_password(%{
          email: "pw_user@example.com",
          username: "pw_user1",
          password: "Password123"
        })

      {:ok, view, _html} = live(conn, ~p"/sign-in")

      html =
        view
        |> form("#auth-password-form", user: %{email: user.email, password: "WrongPassword1"})
        |> render_submit()

      assert html =~ "Invalid email or password."
      refute has_element?(view, "#token-form")

      view
      |> form("#auth-password-form", user: %{email: user.email, password: "Password123"})
      |> render_submit()

      assert has_element?(view, "#token-form")
    end

    test "redirects if user is already logged in", %{conn: conn} do
      user = Red.AccountsFixtures.user_fixture()
      conn = log_in_user(conn, user)

      assert {:error, {:live_redirect, %{to: "/"}}} = live(conn, ~p"/sign-in")
    end
  end

  describe "PasswordResetLive" do
    test "requests reset generically and consumes valid reset token", %{conn: conn} do
      {:ok, user} =
        Accounts.register_with_password(%{
          email: "reset_user@example.com",
          username: "reset_user1",
          password: "Password123"
        })

      {:ok, request_view, _html} = live(conn, ~p"/reset-password")

      html =
        request_view
        |> form("#reset-request-form", reset: %{email: "unknown@example.com"})
        |> render_submit()

      assert html =~ "If an active account matches that email"

      {:ok, token} = Accounts.create_password_reset_token(user)
      {:ok, reset_view, _html} = live(conn, ~p"/reset-password/#{token}")

      assert has_element?(reset_view, "#reset-confirm-form")

      assert {:error, {:live_redirect, %{to: "/sign-in"}}} =
               reset_view
               |> form("#reset-confirm-form", user: %{password: "UpdatedPass456"})
               |> render_submit()

      assert {:ok, _} = Accounts.authenticate_by_email_and_password(user.email, "UpdatedPass456")
    end
  end
end
