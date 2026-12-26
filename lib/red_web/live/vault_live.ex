defmodule RedWeb.VaultLive do
  @moduledoc """
  File vault supporting real uploads with quota/extension validation, SHA-256
  integrity verification, file version history, file reporting, and optional
  public-only IPFS pinning / retries.
  """
  use RedWeb, :live_view

  alias Red.Projects
  alias Red.Vault
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user
    cfg = Application.get_env(:red, :uploads, [])
    quota = Keyword.get(cfg, :user_quota_bytes, 104_857_600)

    {:ok,
     socket
     |> assign(:page_title, "File Vault")
     |> assign(:files, Vault.list_files_for_user(user.id))
     |> assign(:user_projects, Projects.list_user_projects(user.id))
     |> assign(:used_bytes, Vault.user_storage_used(user.id))
     |> assign(:quota_bytes, quota)
     |> assign(:ipfs_status, Red.Ghost.ipfs_status())
     |> assign(:upload_visibility, "private")
     |> assign(:upload_project_id, "")
     |> assign(:selected_version_file_id, nil)
     |> assign(:integrity_results, %{})
     |> assign(:reporting_file_id, nil)
     |> assign(:report_form, to_form(%{"reason" => ""}, as: :report))
     |> allow_upload(:vault_file, accept: :any, max_entries: 1, max_file_size: 10_485_760)}
  end

  @impl true
  def handle_event("validate_upload", params, socket) do
    vis = Map.get(params, "visibility", socket.assigns.upload_visibility)
    pid = Map.get(params, "project_id", socket.assigns.upload_project_id)
    {:noreply, socket |> assign(:upload_visibility, vis) |> assign(:upload_project_id, pid)}
  end

  def handle_event("cancel_upload", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :vault_file, ref)}
  end

  def handle_event("upload_file", params, socket) do
    user = socket.assigns.current_user
    visibility = Map.get(params, "visibility", socket.assigns.upload_visibility)
    project_id = Map.get(params, "project_id", socket.assigns.upload_project_id)

    results =
      consume_uploaded_entries(socket, :vault_file, fn %{path: tmp_path}, entry ->
        result =
          Vault.store_uploaded_file(user.id, %{
            filename: entry.client_name,
            tmp_path: tmp_path,
            mime_type: entry.client_type,
            size: entry.client_size,
            visibility: visibility,
            project_id: project_id
          })

        {:ok, result}
      end)

    case results do
      [{:ok, _file}] ->
        {:noreply,
         socket
         |> reload_vault(user.id)
         |> put_flash(:info, "File uploaded and SHA-256 checksum recorded.")}

      [{:error, :unsupported_extension}] ->
        {:noreply, put_flash(socket, :error, "File extension is not permitted in Vault.")}

      [{:error, :quota_exceeded}] ->
        {:noreply, put_flash(socket, :error, "Storage quota exceeded.")}

      [{:error, reason}] ->
        {:noreply, put_flash(socket, :error, "Upload rejected: #{inspect(reason)}")}

      [] ->
        {:noreply, put_flash(socket, :error, "Select a file to upload first.")}
    end
  end

  def handle_event("select_version_target", %{"id" => file_id}, socket) do
    next = if socket.assigns.selected_version_file_id == file_id, do: nil, else: file_id
    {:noreply, assign(socket, :selected_version_file_id, next)}
  end

  def handle_event("upload_version", %{"_file_id" => file_id}, socket) do
    user = socket.assigns.current_user

    results =
      consume_uploaded_entries(socket, :vault_file, fn %{path: tmp_path}, entry ->
        result =
          Vault.upload_new_version(file_id, user.id, %{
            filename: entry.client_name,
            tmp_path: tmp_path,
            size: entry.client_size
          })

        {:ok, result}
      end)

    case results do
      [{:ok, {_file, version}}] ->
        {:noreply,
         socket
         |> reload_vault(user.id)
         |> assign(:selected_version_file_id, nil)
         |> put_flash(:info, "Uploaded version v#{version.version_number}.")}

      [{:error, reason}] ->
        {:noreply, put_flash(socket, :error, "Version upload failed: #{inspect(reason)}")}

      [] ->
        {:noreply,
         put_flash(socket, :error, "Select the replacement file in the upload box above first.")}
    end
  end

  def handle_event("verify_integrity", %{"id" => file_id}, socket) do
    result =
      case Vault.verify_file_integrity_authorized(file_id, socket.assigns.current_user.id) do
        {:ok, digest} -> {:verified, digest}
        {:error, reason} -> {:failed, reason}
      end

    {:noreply,
     assign(
       socket,
       :integrity_results,
       Map.put(socket.assigns.integrity_results, file_id, result)
     )}
  end

  def handle_event("pin_file", %{"id" => file_id}, socket) do
    case Vault.get_file(file_id) do
      nil ->
        {:noreply, put_flash(socket, :error, "File not found.")}

      file ->
        if file.uploader_id == socket.assigns.current_user.id do
          case Vault.enqueue_ipfs_pin(file) do
            {:ok, _job} ->
              {:noreply,
               socket
               |> reload_vault(socket.assigns.current_user.id)
               |> put_flash(:info, "Public file queued for IPFS pinning.")}

            {:error, :private_file_cannot_be_pinned} ->
              {:noreply,
               put_flash(socket, :error, "Private files cannot be pinned to public IPFS storage.")}

            {:error, :ipfs_not_configured} ->
              {:noreply,
               put_flash(socket, :error, "IPFS provider is not configured on this instance.")}

            {:error, _reason} ->
              {:noreply, put_flash(socket, :error, "Could not enqueue IPFS pin job.")}
          end
        else
          {:noreply, put_flash(socket, :error, "You can only pin files you uploaded.")}
        end
    end
  end

  def handle_event("delete_file", %{"id" => file_id}, socket) do
    case Vault.get_file(file_id) do
      nil ->
        {:noreply, put_flash(socket, :error, "File not found.")}

      file ->
        if file.uploader_id == socket.assigns.current_user.id do
          {:ok, _} = Vault.delete_file(file)
          user_id = socket.assigns.current_user.id

          {:noreply,
           socket
           |> reload_vault(user_id)
           |> put_flash(:info, "File record removed.")}
        else
          {:noreply, put_flash(socket, :error, "Unauthorized.")}
        end
    end
  end

  def handle_event("open_report", %{"id" => file_id}, socket) do
    next = if socket.assigns.reporting_file_id == file_id, do: nil, else: file_id
    {:noreply, assign(socket, :reporting_file_id, next)}
  end

  def handle_event(
        "report_file",
        %{"_file_id" => file_id, "report" => %{"reason" => reason}},
        socket
      ) do
    case Vault.report_file(file_id, socket.assigns.current_user.id, reason) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:reporting_file_id, nil)
         |> assign(:report_form, to_form(%{"reason" => ""}, as: :report))
         |> put_flash(:info, "File reported for moderator review.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Enter a reason for reporting.")}
    end
  end

  defp reload_vault(socket, user_id) do
    socket
    |> assign(:files, Vault.list_files_for_user(user_id))
    |> assign(:used_bytes, Vault.user_storage_used(user_id))
  end

  @impl true
  def render(assigns) do
    pct =
      if assigns.quota_bytes > 0,
        do: min(round(assigns.used_bytes / assigns.quota_bytes * 100), 100),
        else: 0

    assigns = assign(assigns, :quota_pct, pct)

    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render current_user={@current_user} active_tab={:vault} />

        <div class="flex-1 min-w-0 max-w-5xl mx-auto px-4 sm:px-6 py-6 space-y-6">
          <DesignSystem.page_header
            title="File Vault"
            subtitle="Manage versioned project files, SHA-256 digests, and optional public IPFS references."
          />

          <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
            <div class="red-surface rounded-xl p-5 space-y-2">
              <div class="flex items-center justify-between text-xs text-[var(--color-text-muted)]">
                <span>Storage Used</span>
                <span>{@quota_pct}%</span>
              </div>
              <div class="w-full h-2 rounded-full bg-[var(--color-surface-alt)] overflow-hidden">
                <div class="h-full bg-[var(--color-primary)]" style={"width: #{@quota_pct}%"}></div>
              </div>
              <p class="text-xs text-[var(--color-text-subtle)]">
                {Float.round(@used_bytes / 1_048_576, 2)} MB of {Float.round(
                  @quota_bytes / 1_048_576,
                  0
                )} MB quota
              </p>
            </div>

            <div class="red-surface rounded-xl p-5 space-y-1.5">
              <div class="flex items-center justify-between">
                <span class="text-sm font-semibold">IPFS Pinning Status</span>
                <DesignSystem.pill_badge tone={
                  if(@ipfs_status.configured?, do: "success", else: "warning")
                }>
                  {if(@ipfs_status.configured?,
                    do: Atom.to_string(@ipfs_status.provider),
                    else: "Not configured"
                  )}
                </DesignSystem.pill_badge>
              </div>
              <p class="text-xs text-[var(--color-text-muted)]">
                Private files are never pinned publicly. An IPFS CID identifies content bytes and
                does not by itself confer legal copyright.
              </p>
            </div>
          </div>

          <section class="red-surface rounded-xl p-5 space-y-3">
            <h2 class="text-sm font-semibold">Upload File</h2>
            <form
              id="vault-upload-form"
              phx-change="validate_upload"
              phx-submit="upload_file"
              class="space-y-3"
            >
              <div class="grid grid-cols-1 sm:grid-cols-3 gap-3 items-center">
                <.live_file_input
                  upload={@uploads.vault_file}
                  class="text-xs text-[var(--color-text-muted)]"
                />
                <select name="visibility" class="red-input text-xs py-1.5 px-2.5">
                  <option value="private" selected={@upload_visibility == "private"}>
                    Private (local storage only)
                  </option>
                  <option value="project" selected={@upload_visibility == "project"}>
                    Project team
                  </option>
                  <option value="public" selected={@upload_visibility == "public"}>
                    Public (eligible for IPFS)
                  </option>
                </select>
                <select name="project_id" class="red-input text-xs py-1.5 px-2.5">
                  <option value="">Personal file (no project)</option>
                  <%= for proj <- @user_projects do %>
                    <option value={proj.id} selected={@upload_project_id == proj.id}>
                      {proj.name}
                    </option>
                  <% end %>
                </select>
              </div>

              <%= for entry <- @uploads.vault_file.entries do %>
                <div class="flex items-center justify-between text-xs bg-[var(--color-surface-alt)] px-3 py-1.5 rounded-lg">
                  <span>{entry.client_name} ({entry.client_size} bytes · {entry.progress}%)</span>
                  <button
                    type="button"
                    phx-click="cancel_upload"
                    phx-value-ref={entry.ref}
                    class="text-[var(--color-danger)] hover:underline cursor-pointer"
                  >
                    Remove
                  </button>
                </div>
              <% end %>

              <div class="flex justify-end">
                <button type="submit" class="red-btn-primary px-4 py-1.5 text-xs cursor-pointer">
                  Upload to Vault
                </button>
              </div>
            </form>
          </section>

          <%= if @files == [] do %>
            <DesignSystem.empty_state
              icon="hero-archive-box"
              title="No files in your vault"
              description="Upload a file above or attach files to projects for SHA-256 verification and version tracking."
            />
          <% else %>
            <div class="space-y-3">
              <%= for file <- @files do %>
                <div
                  id={"vault-file-#{file.id}"}
                  class="red-surface rounded-xl p-4 space-y-3"
                >
                  <div class="flex flex-wrap items-start justify-between gap-3">
                    <div class="min-w-0 space-y-1">
                      <div class="flex flex-wrap items-center gap-2">
                        <span class="font-medium text-sm">{file.filename}</span>
                        <DesignSystem.pill_badge>{file.visibility}</DesignSystem.pill_badge>
                        <DesignSystem.pill_badge tone={
                          if(file.ipfs_pin_status == "pinned", do: "success", else: "neutral")
                        }>
                          {file.ipfs_pin_status}
                        </DesignSystem.pill_badge>
                      </div>
                      <p class="text-xs text-[var(--color-text-subtle)]">
                        {file.mime_type} · {file.size} bytes · {max(length(file.versions || []), 1)} version(s)
                      </p>
                      <%= if file.sha256 do %>
                        <p class="text-[11px] font-mono text-[var(--color-text-subtle)] truncate max-w-xl">
                          SHA-256: {file.sha256}
                        </p>
                      <% end %>
                      <%= if file.cid do %>
                        <a
                          href={Red.Ghost.StorageBridge.gateway_url_for(file.cid)}
                          target="_blank"
                          rel="noopener noreferrer"
                          class="text-xs font-mono text-[var(--color-primary)] hover:underline block"
                        >
                          IPFS CID: {file.cid}
                        </a>
                      <% end %>
                    </div>

                    <div class="flex flex-wrap items-center gap-2 text-xs">
                      <button
                        type="button"
                        id={"verify-file-#{file.id}"}
                        phx-click="verify_integrity"
                        phx-value-id={file.id}
                        class="red-btn-secondary px-2.5 py-1 text-xs cursor-pointer"
                      >
                        Verify SHA-256
                      </button>

                      <%= if file.uploader_id == @current_user.id do %>
                        <button
                          type="button"
                          phx-click="select_version_target"
                          phx-value-id={file.id}
                          class="red-btn-secondary px-2.5 py-1 text-xs cursor-pointer"
                        >
                          Versions
                        </button>
                      <% end %>

                      <%= if file.visibility != "private" do %>
                        <button
                          type="button"
                          phx-click="pin_file"
                          phx-value-id={file.id}
                          class="text-xs font-medium text-[var(--color-accent)] hover:underline cursor-pointer"
                        >
                          {if file.ipfs_pin_status in ["failed", "unconfigured"],
                            do: "Retry Pin",
                            else: "Pin to IPFS"}
                        </button>
                      <% end %>

                      <button
                        type="button"
                        phx-click="open_report"
                        phx-value-id={file.id}
                        class="text-xs text-[var(--color-text-subtle)] hover:text-[var(--color-danger)] cursor-pointer"
                      >
                        Report
                      </button>

                      <button
                        type="button"
                        phx-click="delete_file"
                        phx-value-id={file.id}
                        class="text-xs font-medium text-[var(--color-danger)] hover:underline cursor-pointer"
                      >
                        Delete
                      </button>
                    </div>
                  </div>

                  <%= case Map.get(@integrity_results, file.id) do %>
                    <% {:verified, digest} -> %>
                      <p class="text-xs text-[var(--color-success)] font-mono">
                        Integrity verified cleanly ({String.slice(digest, 0, 16)}...)
                      </p>
                    <% {:failed, reason} -> %>
                      <p class="text-xs text-[var(--color-danger)]">
                        Integrity check failed: {inspect(reason)}
                      </p>
                    <% _ -> %>
                  <% end %>

                  <%= if @selected_version_file_id == file.id do %>
                    <div class="bg-[var(--color-surface-alt)] rounded-lg p-3 space-y-2 border border-[var(--color-border)] text-xs">
                      <p class="font-semibold">Version History</p>
                      <%= if (file.versions || []) == [] do %>
                        <p class="text-[var(--color-text-subtle)]">v1 (initial upload)</p>
                      <% else %>
                        <ul class="space-y-1">
                          <%= for ver <- Enum.sort_by(file.versions, & &1.version_number, :desc) do %>
                            <li class="flex justify-between">
                              <span>v{ver.version_number}</span>
                              <span class="font-mono text-[var(--color-text-subtle)] truncate max-w-xs">
                                {Path.basename(ver.storage_path)}
                              </span>
                            </li>
                          <% end %>
                        </ul>
                      <% end %>
                      <form phx-submit="upload_version" class="pt-1 flex items-center gap-2">
                        <input type="hidden" name="_file_id" value={file.id} />
                        <span class="text-[var(--color-text-subtle)]">
                          Select a file in the upload picker above, then click:
                        </span>
                        <button
                          type="submit"
                          class="red-btn-primary px-2.5 py-1 text-xs cursor-pointer"
                        >
                          Save New Version
                        </button>
                      </form>
                    </div>
                  <% end %>

                  <%= if @reporting_file_id == file.id do %>
                    <.form
                      for={@report_form}
                      id={"report-file-form-#{file.id}"}
                      phx-submit="report_file"
                      class="flex gap-2 bg-[var(--color-surface-alt)] p-2.5 rounded-lg border border-[var(--color-border)]"
                    >
                      <input type="hidden" name="_file_id" value={file.id} />
                      <input
                        type="text"
                        name="report[reason]"
                        placeholder="Reason for reporting this file..."
                        class="red-input text-xs py-1 px-2.5 flex-1"
                      />
                      <button type="submit" class="red-btn-primary px-2.5 py-1 text-xs cursor-pointer">
                        Send
                      </button>
                    </.form>
                  <% end %>
                </div>
              <% end %>
            </div>
          <% end %>
        </div>

        <DesignSystem.mobile_bottom_nav active_tab={:explore} />
      </div>
    </Layouts.app>
    """
  end
end
