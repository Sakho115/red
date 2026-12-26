defmodule RedWeb.SettingsLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest

  describe "SettingsLive" do
    setup [:register_and_log_in_user]

    test "updates developer profile, experience, and education entries", %{
      conn: conn,
      user: user
    } do
      {:ok, view, _html} = live(conn, ~p"/settings")

      assert has_element?(view, "#settings-profile-form")

      html =
        view
        |> form("#settings-profile-form",
          profile: %{
            username: user.username,
            display_name: "Updated Builder",
            bio: "Distributed Elixir engineer",
            location: "Berlin",
            timezone: "UTC+1",
            programming_languages: "Elixir, Gleam",
            skills: "Phoenix, PostgreSQL",
            interests: "OSS, Systems"
          }
        )
        |> render_submit()

      assert html =~ "Profile updated."

      view
      |> form("#add-experience-form",
        exp: %{role: "Backend Lead", company: "Red", period: "2025"}
      )
      |> render_submit()

      {:ok, reloaded} = Red.Accounts.get(user.id)
      assert reloaded.display_name == "Updated Builder"
      assert reloaded.timezone == "UTC+1"
      assert reloaded.programming_languages == ["Elixir", "Gleam"]
      assert [%{"role" => "Backend Lead", "company" => "Red"}] = reloaded.experience
    end

    test "updates password, privacy toggle, notification prefs, and exports/deletes account", %{
      conn: conn,
      user: user
    } do
      {:ok, view, _html} = live(conn, ~p"/settings")

      # Account tab: password update
      view |> element("button[role='tab'][phx-value-tab='account']") |> render_click()

      assert view
             |> form("#settings-password-form", user: %{password: "SecurePass99"})
             |> render_submit() =~ "Password updated."

      assert {:ok, _} =
               Red.Accounts.authenticate_by_email_and_password(user.email, "SecurePass99")

      # Privacy tab
      view |> element("button[role='tab'][phx-value-tab='privacy']") |> render_click()
      view |> element("#toggle-private-profile-btn") |> render_click()

      {:ok, private_reloaded} = Red.Accounts.get(user.id)
      assert private_reloaded.is_private

      # Notifications tab
      view |> element("button[role='tab'][phx-value-tab='notifications']") |> render_click()

      view
      |> form("#notification-prefs-form",
        notifications: %{followers: "true", email_digest: "true"}
      )
      |> render_submit()

      {:ok, prefs_reloaded} = Red.Accounts.get(user.id)
      assert get_in(prefs_reloaded.settings, ["notifications", "email_digest"]) == true

      # Data tab: export & delete
      view |> element("button[role='tab'][phx-value-tab='data']") |> render_click()
      view |> element("#export-data-btn") |> render_click()
      assert has_element?(view, "#exported-account-json")
      assert render(view) =~ user.email

      view |> element("#delete-account-btn") |> render_click()

      assert {:error, {:live_redirect, %{to: "/landing"}}} =
               view |> element("#confirm-delete-account-btn") |> render_click()

      assert {:error, :not_found} = Red.Accounts.get(user.id)
    end
  end
end
