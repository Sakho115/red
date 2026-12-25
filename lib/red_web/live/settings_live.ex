defmodule RedWeb.SettingsLive do
  @moduledoc """
  Unified Settings & Privacy LiveView covering Account, Profile, Privacy,
  Appearance, Sessions, Data Export, and Account Deletion.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Social
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    {:ok,
     socket
     |> assign(:page_title, "Settings")
     |> assign(:active_tab, :profile)
     |> assign(:profile_form, to_form(build_profile_params(user), as: :profile))
     |> assign(:sessions, Accounts.list_user_sessions(user.id))
     |> assign(:blocked, Social.list_blocked_users(user.id))
     |> assign(:muted, Social.list_muted_users(user.id))
     |> assign(:export_json, nil)
     |> assign(:confirm_delete, false)}
  end

  @impl true
  def handle_event("switch_tab", %{"tab" => tab}, socket) do
    active =
      case tab do
        "account" -> :account
        "privacy" -> :privacy
        "appearance" -> :appearance
        "data" -> :data
        _ -> :profile
      end

    {:noreply, assign(socket, :active_tab, active)}
  end

  def handle_event("save_profile", %{"profile" => params}, socket) do
    attrs = %{
      display_name: String.trim(params["display_name"] || ""),
      bio: String.trim(params["bio"] || ""),
      location: String.trim(params["location"] || ""),
      website: String.trim(params["website"] || ""),
      skills: parse_csv(params["skills"]),
      interests: parse_csv(params["interests"])
    }

    case Accounts.update_user_profile(socket.assigns.current_user, attrs) do
      {:ok, updated_user} ->
        {:noreply,
         socket
         |> assign(:current_user, updated_user)
         |> assign(:profile_form, to_form(build_profile_params(updated_user), as: :profile))
         |> put_flash(:info, "Profile updated.")}

      {:error, changeset} ->
        {:noreply, assign(socket, :profile_form, to_form(changeset))}
    end
  end

  def handle_event("toggle_private", _params, socket) do
    user = socket.assigns.current_user

    case Accounts.update_user_profile(user, %{is_private: !user.is_private}) do
      {:ok, updated} ->
        {:noreply,
         socket
         |> assign(:current_user, updated)
         |> put_flash(:info, "Privacy preference updated.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not update privacy setting.")}
    end
  end

  def handle_event("send_verification_email", _params, socket) do
    user = socket.assigns.current_user

    case Accounts.create_email_verification_token(user) do
      {:ok, token} ->
        %{to: user.email, token: token, kind: "verify_email"}
        |> Red.Workers.EmailWorker.new()
        |> Oban.insert()

        {:noreply, put_flash(socket, :info, "Verification email queued.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not create verification token.")}
    end
  end

  def handle_event("revoke_session", %{"id" => token_id}, socket) do
    user_id = socket.assigns.current_user.id
    _ = Accounts.revoke_user_session(user_id, token_id)

    {:noreply,
     socket
     |> assign(:sessions, Accounts.list_user_sessions(user_id))
     |> put_flash(:info, "Session revoked.")}
  end

  def handle_event("unblock", %{"id" => blocked_id}, socket) do
    user_id = socket.assigns.current_user.id
    Social.unblock_user(user_id, blocked_id)
    {:noreply, assign(socket, :blocked, Social.list_blocked_users(user_id))}
  end

  def handle_event("unmute", %{"id" => muted_id}, socket) do
    user_id = socket.assigns.current_user.id
    Social.unmute_user(user_id, muted_id)
    {:noreply, assign(socket, :muted, Social.list_muted_users(user_id))}
  end

  def handle_event("export_data", _params, socket) do
    json =
      socket.assigns.current_user
      |> Accounts.export_user_data()
      |> Jason.encode!(pretty: true)

    {:noreply, assign(socket, :export_json, json)}
  end

  def handle_event("toggle_delete_confirm", _params, socket) do
    {:noreply, assign(socket, :confirm_delete, !socket.assigns.confirm_delete)}
  end

  def handle_event("delete_account", _params, socket) do
    case Accounts.delete(socket.assigns.current_user) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Your off-chain account has been deleted.")
         |> push_navigate(to: ~p"/landing")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not delete account.")}
    end
  end

  defp build_profile_params(user) do
    %{
      "display_name" => user.display_name || "",
      "bio" => user.bio || "",
      "location" => user.location || "",
      "website" => user.website || "",
      "skills" => Enum.join(user.skills || [], ", "),
      "interests" => Enum.join(user.interests || [], ", ")
    }
  end

  defp parse_csv(nil), do: []

  defp parse_csv(text) when is_binary(text) do
    text
    |> String.split(",")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="flex min-h-screen w-full pb-16 md:pb-0">
        <RedWeb.Sidebar.render current_user={@current_user} active_tab={:settings} />

        <div class="flex-1 min-w-0 max-w-4xl mx-auto px-4 sm:px-6 py-6 space-y-6">
          <DesignSystem.page_header
            title="Settings & Privacy"
            subtitle="Manage your profile, sessions, safety lists, appearance, and personal data."
          />

          <div
            role="tablist"
            class="flex items-center gap-1 border-b border-[var(--color-border)] overflow-x-auto"
          >
            <%= for {key, label} <- [{:profile, "Profile"}, {:account, "Account"}, {:privacy, "Privacy"}, {:appearance, "Appearance"}, {:data, "Data"}] do %>
              <button
                type="button"
                role="tab"
                aria-selected={to_string(@active_tab == key)}
                phx-click="switch_tab"
                phx-value-tab={key}
                class={[
                  "px-4 py-2.5 text-sm font-medium border-b-2 transition-colors cursor-pointer whitespace-nowrap",
                  if(@active_tab == key,
                    do: "border-[var(--color-primary)] text-[var(--color-primary)]",
                    else: "border-transparent text-[var(--color-text-muted)]"
                  )
                ]}
              >
                {label}
              </button>
            <% end %>
          </div>

          <%= case @active_tab do %>
            <% :profile -> %>
              <.form
                for={@profile_form}
                id="settings-profile-form"
                phx-submit="save_profile"
                class="red-surface rounded-xl p-6 space-y-4"
              >
                <.input field={@profile_form[:display_name]} type="text" label="Display name" />
                <.input field={@profile_form[:bio]} type="textarea" label="Bio" />
                <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                  <.input field={@profile_form[:location]} type="text" label="Location" />
                  <.input field={@profile_form[:website]} type="text" label="Website (https://...)" />
                </div>
                <.input field={@profile_form[:skills]} type="text" label="Skills (comma-separated)" />
                <.input
                  field={@profile_form[:interests]}
                  type="text"
                  label="Interests (comma-separated)"
                />
                <div class="flex justify-end">
                  <button type="submit" class="red-btn-primary px-5 py-2 text-sm cursor-pointer">
                    Save profile
                  </button>
                </div>
              </.form>
            <% :account -> %>
              <div class="space-y-4">
                <section class="red-surface rounded-xl p-5 flex flex-wrap items-center justify-between gap-3">
                  <div>
                    <h2 class="text-sm font-semibold">Email Verification</h2>
                    <p class="text-xs text-[var(--color-text-muted)] mt-0.5">{@current_user.email}</p>
                  </div>
                  <%= if @current_user.email_verified_at do %>
                    <DesignSystem.pill_badge tone="success">Verified</DesignSystem.pill_badge>
                  <% else %>
                    <button
                      type="button"
                      phx-click="send_verification_email"
                      class="red-btn-secondary px-3.5 py-1.5 text-xs cursor-pointer"
                    >
                      Send verification link
                    </button>
                  <% end %>
                </section>

                <section class="red-surface rounded-xl p-5 space-y-3">
                  <h2 class="text-sm font-semibold">Active Sessions</h2>
                  <ul class="divide-y divide-[var(--color-border)] text-sm">
                    <%= for sess <- @sessions do %>
                      <li class="py-2.5 flex items-center justify-between gap-3">
                        <div>
                          <p class="font-medium">{sess.device_name || "Browser session"}</p>
                          <p class="text-xs text-[var(--color-text-subtle)]">
                            {sess.ip_address || "Unknown IP"}
                          </p>
                        </div>
                        <button
                          type="button"
                          phx-click="revoke_session"
                          phx-value-id={sess.id}
                          class="text-xs font-medium text-[var(--color-danger)] hover:underline cursor-pointer"
                        >
                          Revoke
                        </button>
                      </li>
                    <% end %>
                  </ul>
                </section>

                <div class="flex justify-end">
                  <.link
                    href={~p"/sign-out"}
                    method="delete"
                    class="red-btn-secondary px-4 py-2 text-sm text-[var(--color-danger)]"
                  >
                    Sign out of this device
                  </.link>
                </div>
              </div>
            <% :privacy -> %>
              <div class="space-y-4">
                <section class="red-surface rounded-xl p-5 flex items-center justify-between gap-4">
                  <div>
                    <h2 class="text-sm font-semibold">Private Profile</h2>
                    <p class="text-xs text-[var(--color-text-muted)] mt-0.5">
                      Hide your profile from public discovery and global search.
                    </p>
                  </div>
                  <button
                    type="button"
                    phx-click="toggle_private"
                    class="red-btn-secondary px-3.5 py-1.5 text-xs cursor-pointer"
                  >
                    {if(@current_user.is_private,
                      do: "Private (Switch to Public)",
                      else: "Public (Switch to Private)"
                    )}
                  </button>
                </section>

                <section class="red-surface rounded-xl p-5 space-y-2">
                  <h2 class="text-sm font-semibold">Blocked Users ({length(@blocked)})</h2>
                  <%= for item <- @blocked do %>
                    <div class="flex items-center justify-between text-sm py-1">
                      <span>@{item.blocked.username}</span>
                      <button
                        type="button"
                        phx-click="unblock"
                        phx-value-id={item.blocked_id}
                        class="text-xs text-[var(--color-accent)] hover:underline cursor-pointer"
                      >
                        Unblock
                      </button>
                    </div>
                  <% end %>
                </section>

                <section class="red-surface rounded-xl p-5 space-y-2">
                  <h2 class="text-sm font-semibold">Muted Users ({length(@muted)})</h2>
                  <%= for item <- @muted do %>
                    <div class="flex items-center justify-between text-sm py-1">
                      <span>@{item.muted.username}</span>
                      <button
                        type="button"
                        phx-click="unmute"
                        phx-value-id={item.muted_id}
                        class="text-xs text-[var(--color-accent)] hover:underline cursor-pointer"
                      >
                        Unmute
                      </button>
                    </div>
                  <% end %>
                </section>
              </div>
            <% :appearance -> %>
              <section class="red-surface rounded-xl p-6 flex items-center justify-between gap-4">
                <div>
                  <h2 class="text-sm font-semibold">Color Theme</h2>
                  <p class="text-xs text-[var(--color-text-muted)] mt-0.5">
                    Choose light, dark, or match your system preference.
                  </p>
                </div>
                <Layouts.theme_toggle />
              </section>
            <% :data -> %>
              <div class="space-y-4">
                <section class="red-surface rounded-xl p-5 space-y-3">
                  <h2 class="text-sm font-semibold">Export Account Data</h2>
                  <p class="text-xs text-[var(--color-text-muted)]">
                    Generate a JSON export of your off-chain profile and linked wallet metadata.
                  </p>
                  <button
                    type="button"
                    phx-click="export_data"
                    class="red-btn-secondary px-4 py-2 text-sm cursor-pointer"
                  >
                    Generate export
                  </button>
                  <%= if @export_json do %>
                    <pre class="p-3 rounded-lg bg-[var(--color-surface-alt)] border border-[var(--color-border)] text-xs font-mono overflow-x-auto max-h-72">{@export_json}</pre>
                  <% end %>
                </section>

                <section class="red-surface rounded-xl p-5 space-y-3 border border-[var(--color-danger)]/30">
                  <h2 class="text-sm font-semibold text-[var(--color-danger)]">Delete Account</h2>
                  <p class="text-xs text-[var(--color-text-muted)] leading-relaxed">
                    Deleting your account permanently removes your off-chain Project Red profile data from PostgreSQL. Any optional public on-chain attestations or external IPFS pins created outside this database cannot be retroactively erased.
                  </p>
                  <%= if @confirm_delete do %>
                    <div class="flex items-center gap-2">
                      <button
                        type="button"
                        phx-click="delete_account"
                        class="px-4 py-2 rounded-lg bg-[var(--color-danger)] text-white text-sm font-semibold cursor-pointer"
                      >
                        Confirm permanent deletion
                      </button>
                      <button
                        type="button"
                        phx-click="toggle_delete_confirm"
                        class="red-btn-secondary px-4 py-2 text-sm cursor-pointer"
                      >
                        Cancel
                      </button>
                    </div>
                  <% else %>
                    <button
                      type="button"
                      phx-click="toggle_delete_confirm"
                      class="red-btn-secondary px-4 py-2 text-sm text-[var(--color-danger)] cursor-pointer"
                    >
                      Delete my account
                    </button>
                  <% end %>
                </section>
              </div>
          <% end %>
        </div>
      </div>
    </Layouts.app>
    """
  end
end
