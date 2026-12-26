defmodule RedWeb.FileLiveTest do
  use RedWeb.ConnCase

  import Phoenix.LiveViewTest
  import Red.VaultFixtures

  defp create_file(user, attrs \\ %{}) do
    file = file_fixture(Map.put(attrs, :uploader_id, user.id))
    {:ok, _} = Red.Projects.upsert_member(file.project_id, user.id, "editor")
    file
  end

  describe "Vault" do
    setup [:register_and_log_in_user]

    test "shows empty state and honest IPFS status when no files exist", %{conn: conn} do
      {:ok, _view, html} = live(conn, ~p"/vault")

      assert html =~ "File Vault"
      assert html =~ "No files in your vault"
      assert html =~ "Not configured"
    end

    test "lists accessible files and refuses public pinning of private files", %{
      conn: conn,
      user: user
    } do
      file = create_file(user, %{visibility: "private"})
      {:ok, view, html} = live(conn, ~p"/vault")

      assert html =~ file.filename
      refute has_element?(view, "button[phx-click='pin_file'][phx-value-id='#{file.id}']")

      assert render_click(view, "pin_file", %{"id" => file.id}) =~
               "Private files cannot be pinned to public IPFS storage."
    end

    test "reports unconfigured IPFS honestly for public files", %{conn: conn, user: user} do
      file = create_file(user, %{visibility: "public"})
      {:ok, view, _html} = live(conn, ~p"/vault")

      html =
        view
        |> element("button[phx-click='pin_file'][phx-value-id='#{file.id}']")
        |> render_click()

      assert html =~ "IPFS provider is not configured on this instance."
    end

    test "deletes a file uploaded by the current user", %{conn: conn, user: user} do
      file = create_file(user)
      {:ok, view, _html} = live(conn, ~p"/vault")

      html =
        view
        |> element("button[phx-click='delete_file'][phx-value-id='#{file.id}']")
        |> render_click()

      assert html =~ "File record removed."
      refute html =~ file.filename
    end

    test "prevents deleting or pinning another user's file", %{conn: conn, user: user} do
      other_user = Red.AccountsFixtures.user_fixture()
      file = create_file(other_user, %{visibility: "public"})
      {:ok, _} = Red.Projects.upsert_member(file.project_id, user.id, "viewer")

      {:ok, view, _html} = live(conn, ~p"/vault")

      assert render_click(view, "pin_file", %{"id" => file.id}) =~
               "You can only pin files you uploaded."

      assert render_click(view, "delete_file", %{"id" => file.id}) =~ "Unauthorized."
    end

    test "uploads a file, verifies SHA-256 digest, and submits a file report", %{
      conn: conn,
      user: user
    } do
      {:ok, view, _html} = live(conn, ~p"/vault")

      upload =
        file_input(view, "#vault-upload-form", :vault_file, [
          %{
            name: "architecture.md",
            content: "# Architecture notes",
            type: "text/markdown"
          }
        ])

      assert render_upload(upload, "architecture.md") =~ "100%"

      html =
        view
        |> form("#vault-upload-form")
        |> render_submit(%{visibility: "private", project_id: ""})

      assert html =~ "File uploaded and SHA-256 checksum recorded."
      assert html =~ "architecture.md"

      [uploaded] = Red.Vault.list_files_for_user(user.id)
      refute String.contains?(uploaded.storage_path, "/static/uploads/")

      assert view |> element("#verify-file-#{uploaded.id}") |> render_click() =~
               "Integrity verified cleanly"

      outsider = Red.AccountsFixtures.user_fixture()

      assert {:error, :unauthorized} =
               Red.Vault.verify_file_integrity_authorized(uploaded.id, outsider.id)

      assert {:error, :unsupported_extension} =
               Red.Vault.validate_upload(user.id, "evil.svg", 128)

      view
      |> element("button[phx-click='open_report'][phx-value-id='#{uploaded.id}']")
      |> render_click()

      report_html =
        view
        |> form("#report-file-form-#{uploaded.id}", report: %{reason: "Suspicious payload"})
        |> render_submit()

      assert report_html =~ "File reported for moderator review."
    end
  end
end
