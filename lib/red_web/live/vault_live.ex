defmodule RedWeb.VaultLive do
  @moduledoc """
  File vault displaying user files, storage quota usage, honest IPFS provider
  status, and public-only IPFS pinning controls.
  """
  use RedWeb, :live_view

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
     |> assign(:used_bytes, Vault.user_storage_used(user.id))
     |> assign(:quota_bytes, quota)
     |> assign(:ipfs_status, Red.Ghost.ipfs_status())}
  end

  @impl true
  def handle_event("pin_file", %{"id" => file_id}, socket) do
    file = Vault.get_file!(file_id)

    if file.uploader_id == socket.assigns.current_user.id do
      case Vault.enqueue_ipfs_pin(file) do
        {:ok, _job} ->
          {:noreply,
           socket
           |> assign(:files, Vault.list_files_for_user(socket.assigns.current_user.id))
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

  def handle_event("delete_file", %{"id" => file_id}, socket) do
    file = Vault.get_file!(file_id)

    if file.uploader_id == socket.assigns.current_user.id do
      {:ok, _} = Vault.delete_file(file)
      user_id = socket.assigns.current_user.id

      {:noreply,
       socket
       |> assign(:files, Vault.list_files_for_user(user_id))
       |> assign(:used_bytes, Vault.user_storage_used(user_id))
       |> put_flash(:info, "File record removed.")}
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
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
            subtitle="Manage versioned project files and optional public IPFS references."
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
                Private files are never pinned publicly. An IPFS CID identifies content bytes and does not by itself confer legal copyright.
              </p>
            </div>
          </div>

          <%= if @files == [] do %>
            <DesignSystem.empty_state
              icon="hero-archive-box"
              title="No files in your vault"
              description="Files attached to your projects will appear here with version tracking and optional public IPFS pinning."
            />
          <% else %>
            <div class="red-surface rounded-xl overflow-hidden">
              <table class="w-full text-sm text-left">
                <thead class="bg-[var(--color-surface-alt)] text-xs text-[var(--color-text-subtle)] uppercase">
                  <tr>
                    <th class="px-4 py-3">File</th>
                    <th class="px-4 py-3">Visibility</th>
                    <th class="px-4 py-3">IPFS Status</th>
                    <th class="px-4 py-3 text-right">Actions</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-[var(--color-border)]">
                  <%= for file <- @files do %>
                    <tr>
                      <td class="px-4 py-3">
                        <p class="font-medium">{file.filename}</p>
                        <p class="text-xs text-[var(--color-text-subtle)]">
                          {file.mime_type} · {file.size} bytes
                        </p>
                      </td>
                      <td class="px-4 py-3 capitalize text-xs">{file.visibility}</td>
                      <td class="px-4 py-3">
                        <DesignSystem.pill_badge tone={
                          if(file.ipfs_pin_status == "pinned", do: "success", else: "neutral")
                        }>
                          {file.ipfs_pin_status}
                        </DesignSystem.pill_badge>
                      </td>
                      <td class="px-4 py-3 text-right space-x-2">
                        <%= if file.visibility != "private" do %>
                          <button
                            type="button"
                            phx-click="pin_file"
                            phx-value-id={file.id}
                            class="text-xs font-medium text-[var(--color-accent)] hover:underline cursor-pointer"
                          >
                            Pin to IPFS
                          </button>
                        <% end %>
                        <button
                          type="button"
                          phx-click="delete_file"
                          phx-value-id={file.id}
                          class="text-xs font-medium text-[var(--color-danger)] hover:underline cursor-pointer"
                        >
                          Delete
                        </button>
                      </td>
                    </tr>
                  <% end %>
                </tbody>
              </table>
            </div>
          <% end %>
        </div>

        <DesignSystem.mobile_bottom_nav active_tab={:explore} />
      </div>
    </Layouts.app>
    """
  end
end
