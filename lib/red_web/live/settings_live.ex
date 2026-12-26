defmodule RedWeb.SettingsLive do
  @moduledoc """
  Unified Settings & Privacy LiveView covering Profile (including username,
  timezone, languages, experience, education, portfolio links, preview), Account
  (password, email verification, WebAuthn passkeys, sessions), Privacy,
  Appearance, Notifications, Data Export, and Account Deletion.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Accounts.User
  alias Red.Moderation
  alias Red.Social
  alias RedWeb.DesignSystem

  @tabs [
    {:profile, "Profile"},
    {:account, "Account"},
    {:privacy, "Privacy"},
    {:appearance, "Appearance"},
    {:notifications, "Notifications"},
    {:data, "Data"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    {:ok,
     socket
     |> assign(:page_title, "Settings")
     |> assign(:tabs, @tabs)
     |> assign(:active_tab, :profile)
     |> assign(:profile_form, to_form(build_profile_params(user), as: :profile))
     |> assign(:password_form, to_form(User.password_changeset(%User{}, %{})))
     |> assign(:username_status, nil)
     |> assign(
       :experience_form,
       to_form(%{"role" => "", "company" => "", "period" => ""}, as: :exp)
     )
     |> assign(
       :education_form,
       to_form(%{"degree" => "", "school" => "", "period" => ""}, as: :edu)
     )
     |> assign(:link_form, to_form(%{"title" => "", "url" => ""}, as: :link))
     |> assign(:sessions, Accounts.list_user_sessions(user.id))
     |> assign(:passkeys, Accounts.list_user_keys(user.id))
     |> assign(:blocked, Social.list_blocked_users(user.id))
     |> assign(:muted, Social.list_muted_users(user.id))
     |> assign(:export_json, nil)
     |> assign(:confirm_delete, false)
     |> assign(:appeal_form, to_form(%{"subject" => "", "message" => ""}, as: :appeal))
     |> assign(:user_appeals, Moderation.list_user_appeals(user.id))}
  end

  @impl true
  def handle_event("switch_tab", %{"tab" => tab}, socket) do
    active =
      case tab do
        "account" -> :account
        "privacy" -> :privacy
        "appearance" -> :appearance
        "notifications" -> :notifications
        "data" -> :data
        _ -> :profile
      end

    {:noreply, assign(socket, :active_tab, active)}
  end

  def handle_event("validate_profile", %{"profile" => params}, socket) do
    current = socket.assigns.current_user.username
    candidate = String.trim(params["username"] || "")

    username_status =
      cond do
        candidate == "" or candidate == current -> nil
        Accounts.username_available?(candidate) -> :available
        true -> :taken
      end

    {:noreply,
     socket
     |> assign(:username_status, username_status)
     |> assign(:profile_form, to_form(params, as: :profile))}
  end

  def handle_event("save_profile", %{"profile" => params}, socket) do
    user = socket.assigns.current_user

    attrs = %{
      username: String.trim(params["username"] || user.username),
      display_name: String.trim(params["display_name"] || ""),
      bio: String.trim(params["bio"] || ""),
      location: String.trim(params["location"] || ""),
      timezone: String.trim(params["timezone"] || ""),
      show_timezone: params["show_timezone"] == "true",
      website: String.trim(params["website"] || ""),
      github_username: String.trim(params["github_username"] || ""),
      github_url: String.trim(params["github_url"] || ""),
      avatar_url: String.trim(params["avatar_url"] || ""),
      banner_url: String.trim(params["banner_url"] || ""),
      programming_languages: parse_csv(params["programming_languages"]),
      skills: parse_csv(params["skills"]),
      interests: parse_csv(params["interests"])
    }

    case Accounts.update_user_profile(user, attrs) do
      {:ok, updated_user} ->
        {:noreply,
         socket
         |> assign(:current_user, updated_user)
         |> assign(:username_status, nil)
         |> assign(:profile_form, to_form(build_profile_params(updated_user), as: :profile))
         |> put_flash(:info, "Profile updated.")}

      {:error, changeset} ->
        {:noreply,
         socket
         |> assign(:profile_form, to_form(changeset, as: :profile))
         |> put_flash(:error, "Please check the highlighted profile fields.")}
    end
  end

  def handle_event("add_experience", %{"exp" => params}, socket) do
    role = String.trim(params["role"] || "")
    company = String.trim(params["company"] || "")
    period = String.trim(params["period"] || "")

    if role == "" or company == "" do
      {:noreply, put_flash(socket, :error, "Role and company are required.")}
    else
      user = socket.assigns.current_user

      updated_list =
        (user.experience || []) ++ [%{"role" => role, "company" => company, "period" => period}]

      persist_list_field(socket, :experience, updated_list, "Experience added.")
    end
  end

  def handle_event("remove_experience", %{"index" => idx_str}, socket) do
    remove_list_item(socket, :experience, idx_str, "Experience removed.")
  end

  def handle_event("add_education", %{"edu" => params}, socket) do
    degree = String.trim(params["degree"] || "")
    school = String.trim(params["school"] || "")
    period = String.trim(params["period"] || "")

    if degree == "" or school == "" do
      {:noreply, put_flash(socket, :error, "Degree and school are required.")}
    else
      user = socket.assigns.current_user

      updated_list =
        (user.education || []) ++ [%{"degree" => degree, "school" => school, "period" => period}]

      persist_list_field(socket, :education, updated_list, "Education added.")
    end
  end

  def handle_event("remove_education", %{"index" => idx_str}, socket) do
    remove_list_item(socket, :education, idx_str, "Education removed.")
  end

  def handle_event("add_portfolio_link", %{"link" => params}, socket) do
    title = String.trim(params["title"] || "")
    url = String.trim(params["url"] || "")

    if title == "" or
         not (String.starts_with?(url, "https://") or String.starts_with?(url, "http://")) do
      {:noreply, put_flash(socket, :error, "Provide a link title and an http(s) URL.")}
    else
      user = socket.assigns.current_user
      updated_list = (user.portfolio_links || []) ++ [%{"title" => title, "url" => url}]
      persist_list_field(socket, :portfolio_links, updated_list, "Portfolio link added.")
    end
  end

  def handle_event("remove_portfolio_link", %{"index" => idx_str}, socket) do
    remove_list_item(socket, :portfolio_links, idx_str, "Portfolio link removed.")
  end

  def handle_event("save_password", %{"user" => params}, socket) do
    case Accounts.set_user_password(socket.assigns.current_user, params) do
      {:ok, updated_user} ->
        {:noreply,
         socket
         |> assign(:current_user, updated_user)
         |> assign(:password_form, to_form(User.password_changeset(%User{}, %{})))
         |> put_flash(:info, "Password updated.")}

      {:error, changeset} ->
        {:noreply, assign(socket, :password_form, to_form(changeset))}
    end
  end

  def handle_event("delete_passkey", %{"id" => key_id}, socket) do
    user = socket.assigns.current_user

    case Accounts.delete_user_key(user.id, key_id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:passkeys, Accounts.list_user_keys(user.id))
         |> put_flash(:info, "Passkey removed.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not remove passkey.")}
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

  def handle_event("save_privacy_prefs", %{"privacy" => params}, socket) do
    user = socket.assigns.current_user
    settings = user.settings || %{}

    updated_privacy = %{
      "dm_policy" => Map.get(params, "dm_policy", "everyone"),
      "show_activity" => Map.get(params, "show_activity") == "true"
    }

    case Accounts.update_user_profile(user, %{
           settings: Map.put(settings, "privacy", updated_privacy)
         }) do
      {:ok, updated_user} ->
        {:noreply,
         socket
         |> assign(:current_user, updated_user)
         |> put_flash(:info, "Privacy preferences saved.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not save preferences.")}
    end
  end

  def handle_event("save_notification_prefs", %{"notifications" => params}, socket) do
    user = socket.assigns.current_user
    settings = user.settings || %{}

    prefs = %{
      "followers" => Map.get(params, "followers") == "true",
      "interactions" => Map.get(params, "interactions") == "true",
      "messages" => Map.get(params, "messages") == "true",
      "projects" => Map.get(params, "projects") == "true",
      "email_digest" => Map.get(params, "email_digest") == "true"
    }

    case Accounts.update_user_profile(user, %{settings: Map.put(settings, "notifications", prefs)}) do
      {:ok, updated_user} ->
        {:noreply,
         socket
         |> assign(:current_user, updated_user)
         |> put_flash(:info, "Notification preferences updated.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not update notification preferences.")}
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
    user = socket.assigns.current_user
    Accounts.delete_all_user_sessions(user.id)

    case Accounts.delete(user) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Your off-chain account has been deleted.")
         |> push_navigate(to: ~p"/landing")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not delete account.")}
    end
  end

  def handle_event("submit_appeal", %{"appeal" => attrs}, socket) do
    user = socket.assigns.current_user

    case Moderation.submit_appeal(user, attrs) do
      {:ok, _appeal} ->
        {:noreply,
         socket
         |> assign(:appeal_form, to_form(%{"subject" => "", "message" => ""}, as: :appeal))
         |> assign(:user_appeals, Moderation.list_user_appeals(user.id))
         |> put_flash(:info, "Moderation appeal submitted for review.")}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Please enter both a subject and explanation.")}
    end
  end

  defp persist_list_field(socket, field, updated_list, flash_msg) do
    case Accounts.update_user_profile(socket.assigns.current_user, %{field => updated_list}) do
      {:ok, updated_user} ->
        {:noreply,
         socket
         |> assign(:current_user, updated_user)
         |> put_flash(:info, flash_msg)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not save profile changes.")}
    end
  end

  defp remove_list_item(socket, field, idx_str, flash_msg) do
    case Integer.parse(idx_str) do
      {idx, ""} ->
        list = Map.get(socket.assigns.current_user, field) || []
        persist_list_field(socket, field, List.delete_at(list, idx), flash_msg)

      _ ->
        {:noreply, socket}
    end
  end

  defp build_profile_params(user) do
    %{
      "username" => user.username || "",
      "display_name" => user.display_name || "",
      "bio" => user.bio || "",
      "location" => user.location || "",
      "timezone" => user.timezone || "",
      "show_timezone" => to_string(user.show_timezone != false),
      "website" => user.website || "",
      "github_username" => user.github_username || "",
      "github_url" => user.github_url || "",
      "avatar_url" => user.avatar_url || "",
      "banner_url" => user.banner_url || "",
      "programming_languages" => Enum.join(user.programming_languages || [], ", "),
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

  defp notif_pref(user, key, default \\ true) do
    case get_in(user.settings || %{}, ["notifications", key]) do
      nil -> default
      val -> val
    end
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
            subtitle="Manage your developer profile, security credentials, privacy, notifications, and personal data."
          >
            <:actions>
              <.link
                navigate={~p"/u/#{@current_user.username}"}
                class="red-btn-secondary px-3.5 py-2 text-xs"
              >
                Preview public profile
              </.link>
            </:actions>
          </DesignSystem.page_header>

          <div
            role="tablist"
            class="flex items-center gap-1 border-b border-[var(--color-border)] overflow-x-auto"
          >
            <%= for {key, label} <- @tabs do %>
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
              <div class="space-y-6">
                <.form
                  for={@profile_form}
                  id="settings-profile-form"
                  phx-change="validate_profile"
                  phx-submit="save_profile"
                  class="red-surface rounded-xl p-6 space-y-4"
                >
                  <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                    <div>
                      <.input field={@profile_form[:username]} type="text" label="Username" required />
                      <%= if @username_status == :available do %>
                        <p class="mt-1 text-xs text-[var(--color-success)]">Username is available</p>
                      <% end %>
                      <%= if @username_status == :taken do %>
                        <p class="mt-1 text-xs text-[var(--color-danger)]">
                          Username unavailable or invalid
                        </p>
                      <% end %>
                    </div>
                    <.input field={@profile_form[:display_name]} type="text" label="Display name" />
                  </div>

                  <.input field={@profile_form[:bio]} type="textarea" label="Bio" />

                  <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                    <.input field={@profile_form[:location]} type="text" label="Location" />
                    <.input
                      field={@profile_form[:timezone]}
                      type="text"
                      label="Timezone (e.g. UTC+5:30 / America/New_York)"
                    />
                  </div>

                  <label class="inline-flex items-center gap-2 text-xs text-[var(--color-text-muted)] cursor-pointer">
                    <input
                      type="checkbox"
                      name="profile[show_timezone]"
                      value="true"
                      checked={@current_user.show_timezone != false}
                    />
                    <span>Display my timezone on my public profile</span>
                  </label>

                  <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                    <.input field={@profile_form[:website]} type="text" label="Website (https://...)" />
                    <.input field={@profile_form[:github_url]} type="text" label="GitHub Profile URL" />
                  </div>

                  <div class="grid grid-cols-1 sm:grid-cols-3 gap-4">
                    <.input field={@profile_form[:github_username]} type="text" label="GitHub Handle" />
                    <.input field={@profile_form[:avatar_url]} type="text" label="Avatar URL" />
                    <.input field={@profile_form[:banner_url]} type="text" label="Banner URL" />
                  </div>

                  <.input
                    field={@profile_form[:programming_languages]}
                    type="text"
                    label="Programming Languages (comma-separated)"
                  />
                  <.input
                    field={@profile_form[:skills]}
                    type="text"
                    label="Technical Skills (comma-separated)"
                  />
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

                <section class="red-surface rounded-xl p-6 space-y-4">
                  <h2 class="text-sm font-semibold">Portfolio Links</h2>
                  <%= for {link, idx} <- Enum.with_index(@current_user.portfolio_links || []) do %>
                    <div class="flex items-center justify-between text-sm py-1.5 border-b border-[var(--color-border)]">
                      <span>
                        {link["title"]} —
                        <span class="text-[var(--color-accent)]">{link["url"]}</span>
                      </span>
                      <button
                        type="button"
                        phx-click="remove_portfolio_link"
                        phx-value-index={idx}
                        class="text-xs text-[var(--color-danger)] hover:underline cursor-pointer"
                      >
                        Remove
                      </button>
                    </div>
                  <% end %>
                  <.form
                    for={@link_form}
                    id="add-portfolio-link-form"
                    phx-submit="add_portfolio_link"
                    class="grid grid-cols-1 sm:grid-cols-3 gap-2"
                  >
                    <input
                      type="text"
                      name="link[title]"
                      placeholder="Label (e.g. Portfolio)"
                      class="red-input"
                      required
                    />
                    <input
                      type="url"
                      name="link[url]"
                      placeholder="https://..."
                      class="red-input"
                      required
                    />
                    <button type="submit" class="red-btn-secondary px-4 py-2 text-xs cursor-pointer">
                      Add link
                    </button>
                  </.form>
                </section>

                <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
                  <section class="red-surface rounded-xl p-5 space-y-3">
                    <h2 class="text-sm font-semibold">Experience</h2>
                    <%= for {exp, idx} <- Enum.with_index(@current_user.experience || []) do %>
                      <div class="flex items-center justify-between text-xs py-1.5 border-b border-[var(--color-border)]">
                        <div>
                          <p class="font-semibold">{exp["role"]}</p>
                          <p class="text-[var(--color-text-muted)]">
                            {exp["company"]} {exp["period"]}
                          </p>
                        </div>
                        <button
                          type="button"
                          phx-click="remove_experience"
                          phx-value-index={idx}
                          class="text-[var(--color-danger)] hover:underline cursor-pointer"
                        >
                          Remove
                        </button>
                      </div>
                    <% end %>
                    <.form
                      for={@experience_form}
                      id="add-experience-form"
                      phx-submit="add_experience"
                      class="space-y-2"
                    >
                      <input
                        type="text"
                        name="exp[role]"
                        placeholder="Role"
                        class="red-input"
                        required
                      />
                      <input
                        type="text"
                        name="exp[company]"
                        placeholder="Company"
                        class="red-input"
                        required
                      />
                      <input
                        type="text"
                        name="exp[period]"
                        placeholder="Period (e.g. 2023–Present)"
                        class="red-input"
                      />
                      <button
                        type="submit"
                        class="red-btn-secondary px-3 py-1.5 text-xs cursor-pointer"
                      >
                        Add experience
                      </button>
                    </.form>
                  </section>

                  <section class="red-surface rounded-xl p-5 space-y-3">
                    <h2 class="text-sm font-semibold">Education</h2>
                    <%= for {edu, idx} <- Enum.with_index(@current_user.education || []) do %>
                      <div class="flex items-center justify-between text-xs py-1.5 border-b border-[var(--color-border)]">
                        <div>
                          <p class="font-semibold">{edu["degree"]}</p>
                          <p class="text-[var(--color-text-muted)]">
                            {edu["school"]} {edu["period"]}
                          </p>
                        </div>
                        <button
                          type="button"
                          phx-click="remove_education"
                          phx-value-index={idx}
                          class="text-[var(--color-danger)] hover:underline cursor-pointer"
                        >
                          Remove
                        </button>
                      </div>
                    <% end %>
                    <.form
                      for={@education_form}
                      id="add-education-form"
                      phx-submit="add_education"
                      class="space-y-2"
                    >
                      <input
                        type="text"
                        name="edu[degree]"
                        placeholder="Degree / Program"
                        class="red-input"
                        required
                      />
                      <input
                        type="text"
                        name="edu[school]"
                        placeholder="Institution"
                        class="red-input"
                        required
                      />
                      <input
                        type="text"
                        name="edu[period]"
                        placeholder="Period (e.g. 2019–2023)"
                        class="red-input"
                      />
                      <button
                        type="submit"
                        class="red-btn-secondary px-3 py-1.5 text-xs cursor-pointer"
                      >
                        Add education
                      </button>
                    </.form>
                  </section>
                </div>
              </div>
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
                  <h2 class="text-sm font-semibold">Password Security</h2>
                  <p class="text-xs text-[var(--color-text-muted)]">
                    {if(@current_user.password_hash,
                      do: "Update your account password.",
                      else: "Set an optional password in addition to passwordless OTP and passkeys."
                    )}
                  </p>
                  <.form
                    for={@password_form}
                    id="settings-password-form"
                    phx-submit="save_password"
                    class="space-y-3"
                  >
                    <.input
                      field={@password_form[:password]}
                      type="password"
                      label="New Password (8+ chars, letters & numbers)"
                      required
                    />
                    <button type="submit" class="red-btn-primary px-4 py-2 text-xs cursor-pointer">
                      Update password
                    </button>
                  </.form>
                </section>

                <section class="red-surface rounded-xl p-5 space-y-3">
                  <div class="flex items-center justify-between">
                    <h2 class="text-sm font-semibold">Registered Passkeys ({length(@passkeys)})</h2>
                    <.link
                      navigate={~p"/passkey/register"}
                      class="text-xs text-[var(--color-primary)] hover:underline"
                    >
                      Passkey portal
                    </.link>
                  </div>
                  <%= if @passkeys == [] do %>
                    <p class="text-xs text-[var(--color-text-subtle)]">
                      No WebAuthn passkeys registered.
                    </p>
                  <% else %>
                    <ul class="divide-y divide-[var(--color-border)] text-sm">
                      <%= for key <- @passkeys do %>
                        <li class="py-2 flex items-center justify-between">
                          <span>{key.label}</span>
                          <button
                            type="button"
                            phx-click="delete_passkey"
                            phx-value-id={key.id}
                            class="text-xs text-[var(--color-danger)] hover:underline cursor-pointer"
                          >
                            Remove
                          </button>
                        </li>
                      <% end %>
                    </ul>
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
                      Hide your profile details, posts, and projects from other visitors and global search.
                    </p>
                  </div>
                  <button
                    type="button"
                    id="toggle-private-profile-btn"
                    phx-click="toggle_private"
                    class="red-btn-secondary px-3.5 py-1.5 text-xs cursor-pointer"
                  >
                    {if(@current_user.is_private,
                      do: "Private (Switch to Public)",
                      else: "Public (Switch to Private)"
                    )}
                  </button>
                </section>

                <form
                  id="privacy-prefs-form"
                  phx-submit="save_privacy_prefs"
                  class="red-surface rounded-xl p-5 space-y-3"
                >
                  <h2 class="text-sm font-semibold">Messaging &amp; Activity Controls</h2>
                  <div>
                    <label for="dm-policy" class="block text-xs font-medium mb-1">
                      Who can start a direct message
                    </label>
                    <select id="dm-policy" name="privacy[dm_policy]" class="red-input">
                      <option
                        value="everyone"
                        selected={
                          get_in(@current_user.settings || %{}, ["privacy", "dm_policy"]) in [
                            nil,
                            "everyone"
                          ]
                        }
                      >
                        Everyone
                      </option>
                      <option
                        value="followers"
                        selected={
                          get_in(@current_user.settings || %{}, ["privacy", "dm_policy"]) ==
                            "followers"
                        }
                      >
                        Followers &amp; Connections only (others become requests)
                      </option>
                    </select>
                  </div>
                  <label class="inline-flex items-center gap-2 text-xs text-[var(--color-text-muted)] cursor-pointer">
                    <input
                      type="checkbox"
                      name="privacy[show_activity]"
                      value="true"
                      checked={
                        get_in(@current_user.settings || %{}, ["privacy", "show_activity"]) != false
                      }
                    />
                    <span>Show my activity stats on my public profile</span>
                  </label>
                  <div>
                    <button type="submit" class="red-btn-secondary px-4 py-1.5 text-xs cursor-pointer">
                      Save privacy preferences
                    </button>
                  </div>
                </form>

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
              <div class="space-y-4">
                <section class="red-surface rounded-xl p-6 flex items-center justify-between gap-4">
                  <div>
                    <h2 class="text-sm font-semibold">Color Theme</h2>
                    <p class="text-xs text-[var(--color-text-muted)] mt-0.5">
                      Choose light, dark, or match your system preference.
                    </p>
                  </div>
                  <Layouts.theme_toggle />
                </section>

                <section class="red-surface rounded-xl p-6 flex items-center justify-between gap-4">
                  <div>
                    <h2 class="text-sm font-semibold">Install Project Red (PWA)</h2>
                    <p class="text-xs text-[var(--color-text-muted)] mt-0.5">
                      Install as a standalone app on desktop or mobile when supported by your browser.
                    </p>
                  </div>
                  <button
                    type="button"
                    id="pwa-install-btn"
                    phx-click={JS.dispatch("red:install-pwa")}
                    class="red-btn-secondary px-4 py-2 text-xs cursor-pointer shrink-0"
                  >
                    Install App
                  </button>
                </section>
              </div>
            <% :notifications -> %>
              <div class="space-y-4">
                <form
                  id="notification-prefs-form"
                  phx-submit="save_notification_prefs"
                  class="red-surface rounded-xl p-6 space-y-3"
                >
                  <h2 class="text-sm font-semibold">Notification Preferences</h2>
                  <label class="flex items-center gap-2 text-sm cursor-pointer">
                    <input
                      type="checkbox"
                      name="notifications[followers]"
                      value="true"
                      checked={notif_pref(@current_user, "followers")}
                    />
                    <span>New followers</span>
                  </label>
                  <label class="flex items-center gap-2 text-sm cursor-pointer">
                    <input
                      type="checkbox"
                      name="notifications[interactions]"
                      value="true"
                      checked={notif_pref(@current_user, "interactions")}
                    />
                    <span>Likes, comments, replies, mentions &amp; reposts</span>
                  </label>
                  <label class="flex items-center gap-2 text-sm cursor-pointer">
                    <input
                      type="checkbox"
                      name="notifications[messages]"
                      value="true"
                      checked={notif_pref(@current_user, "messages")}
                    />
                    <span>Direct messages &amp; invitations</span>
                  </label>
                  <label class="flex items-center gap-2 text-sm cursor-pointer">
                    <input
                      type="checkbox"
                      name="notifications[projects]"
                      value="true"
                      checked={notif_pref(@current_user, "projects")}
                    />
                    <span>Project updates &amp; moderation decisions</span>
                  </label>
                  <label class="flex items-center gap-2 text-sm cursor-pointer">
                    <input
                      type="checkbox"
                      name="notifications[email_digest]"
                      value="true"
                      checked={notif_pref(@current_user, "email_digest", false)}
                    />
                    <span>Email notification delivery when offline</span>
                  </label>
                  <div class="pt-2 flex flex-wrap items-center gap-2">
                    <button type="submit" class="red-btn-primary px-4 py-2 text-xs cursor-pointer">
                      Save notification settings
                    </button>
                    <button
                      type="button"
                      id="push-permission-btn"
                      phx-click={JS.dispatch("red:request-notifications")}
                      class="red-btn-secondary px-4 py-2 text-xs cursor-pointer"
                    >
                      Enable Browser Alerts
                    </button>
                  </div>
                </form>
              </div>
            <% :data -> %>
              <div class="space-y-4">
                <section class="red-surface rounded-xl p-5 space-y-3">
                  <h2 class="text-sm font-semibold">Moderation Appeals</h2>
                  <p class="text-xs text-[var(--color-text-muted)]">
                    Request human review of a content removal or account warning.
                  </p>
                  <.form
                    for={@appeal_form}
                    id="moderation-appeal-form"
                    phx-submit="submit_appeal"
                    class="space-y-2.5"
                  >
                    <.input field={@appeal_form[:subject]} type="text" label="Subject" />
                    <.input field={@appeal_form[:message]} type="textarea" label="Explanation" />
                    <button type="submit" class="red-btn-secondary px-4 py-1.5 text-xs cursor-pointer">
                      Submit Appeal
                    </button>
                  </.form>
                  <%= if @user_appeals != [] do %>
                    <div class="pt-2 border-t border-[var(--color-border)] space-y-1.5 text-xs">
                      <%= for appeal <- @user_appeals do %>
                        <div class="flex justify-between">
                          <span class="font-medium">{appeal.subject}</span>
                          <DesignSystem.pill_badge>{appeal.status}</DesignSystem.pill_badge>
                        </div>
                      <% end %>
                    </div>
                  <% end %>
                </section>

                <section class="red-surface rounded-xl p-5 space-y-3">
                  <h2 class="text-sm font-semibold">Export Account Data</h2>
                  <p class="text-xs text-[var(--color-text-muted)]">
                    Generate a JSON export of your off-chain profile, experience, and linked wallet metadata.
                  </p>
                  <button
                    type="button"
                    id="export-data-btn"
                    phx-click="export_data"
                    class="red-btn-secondary px-4 py-2 text-sm cursor-pointer"
                  >
                    Generate export
                  </button>
                  <%= if @export_json do %>
                    <pre
                      id="exported-account-json"
                      class="p-3 rounded-lg bg-[var(--color-surface-alt)] border border-[var(--color-border)] text-xs font-mono overflow-x-auto max-h-72"
                    >{@export_json}</pre>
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
                        id="confirm-delete-account-btn"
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
                      id="delete-account-btn"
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
