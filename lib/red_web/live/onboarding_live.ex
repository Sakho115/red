defmodule RedWeb.OnboardingLive do
  @moduledoc """
  Guided onboarding flow for new Project Red members.
  Collects username, display name, bio, skills, interests, and suggested follows.
  Wallet connection is strictly optional and never required.
  """
  use RedWeb, :live_view

  alias Red.Accounts
  alias Red.Communities
  alias Red.Social
  alias RedWeb.DesignSystem

  @suggested_interests ~w(Elixir Rust TypeScript Python Web3 Systems AI Design Hardware OpenSource Mobile DevOps)

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    form_data = %{
      "username" => user.username || "",
      "display_name" => user.display_name || "",
      "bio" => user.bio || "",
      "location" => user.location || "",
      "timezone" => user.timezone || "",
      "programming_languages" => Enum.join(user.programming_languages || [], ", "),
      "skills" => Enum.join(user.skills || [], ", "),
      "interests" => Enum.join(user.interests || [], ", ")
    }

    {:ok,
     socket
     |> assign(:page_title, "Welcome to Project Red")
     |> assign(:form, to_form(form_data, as: :profile))
     |> assign(:username_status, nil)
     |> assign(:selected_interests, user.interests || [])
     |> assign(:suggested_interests, @suggested_interests)
     |> assign(:suggested_users, Accounts.list_suggested_users(user.id, 6))
     |> assign(:suggested_communities, Communities.list_public_servers(6))}
  end

  @impl true
  def handle_event("check_username", %{"profile" => %{"username" => username}}, socket) do
    current = socket.assigns.current_user.username

    status =
      if username == current or Accounts.username_available?(username),
        do: :available,
        else: :taken

    {:noreply, assign(socket, :username_status, status)}
  end

  def handle_event("toggle_interest", %{"interest" => interest}, socket) do
    current = socket.assigns.selected_interests

    updated =
      if interest in current do
        List.delete(current, interest)
      else
        [interest | current]
      end

    {:noreply, assign(socket, :selected_interests, updated)}
  end

  def handle_event("follow_user", %{"id" => target_id}, socket) do
    user_id = socket.assigns.current_user.id
    _ = Social.follow_user(user_id, target_id)
    {:noreply, put_flash(socket, :info, "Followed user.")}
  end

  def handle_event("join_community", %{"id" => server_id}, socket) do
    user_id = socket.assigns.current_user.id
    _ = Communities.join_server(server_id, user_id)
    {:noreply, put_flash(socket, :info, "Joined community.")}
  end

  def handle_event("complete_onboarding", %{"profile" => params}, socket) do
    skills = parse_csv(params["skills"])
    languages = parse_csv(params["programming_languages"])
    interests = Enum.uniq(socket.assigns.selected_interests ++ parse_csv(params["interests"]))

    attrs = %{
      username: String.trim(params["username"] || ""),
      display_name: String.trim(params["display_name"] || ""),
      bio: String.trim(params["bio"] || ""),
      location: String.trim(params["location"] || ""),
      timezone: String.trim(params["timezone"] || ""),
      programming_languages: languages,
      skills: skills,
      interests: interests
    }

    case Accounts.complete_onboarding(socket.assigns.current_user, attrs) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> put_flash(:info, "Profile ready. Welcome to Project Red!")
         |> push_navigate(to: ~p"/")}

      {:error, changeset} ->
        {:noreply,
         socket
         |> assign(:form, to_form(changeset, as: :profile))
         |> put_flash(:error, "Please check the highlighted profile fields.")}
    end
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
      <div class="max-w-3xl mx-auto px-4 py-10 space-y-8">
        <DesignSystem.page_header
          title="Set up your Project Red profile"
          subtitle="Tell people what you build and care about. Wallet connection is optional and can be added later in Settings."
        />

        <.form
          for={@form}
          id="onboarding-form"
          phx-change="check_username"
          phx-submit="complete_onboarding"
          class="red-surface rounded-xl p-6 space-y-5"
        >
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <.input field={@form[:username]} type="text" label="Username" required />
              <%= if @username_status == :available do %>
                <p class="mt-1 text-xs text-[var(--color-success)]">Username is available</p>
              <% end %>
              <%= if @username_status == :taken do %>
                <p class="mt-1 text-xs text-[var(--color-danger)]">
                  Username is unavailable or invalid (3-20 alphanumeric/underscore)
                </p>
              <% end %>
            </div>
            <.input field={@form[:display_name]} type="text" label="Display name" />
          </div>

          <.input
            field={@form[:bio]}
            type="textarea"
            label="Short bio"
            placeholder="What are you building or interested in?"
          />

          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <.input field={@form[:location]} type="text" label="Location (optional)" />
            <.input
              field={@form[:skills]}
              type="text"
              label="Skills (comma-separated)"
              placeholder="Elixir, React, Product Design"
            />
          </div>

          <.input
            field={@form[:programming_languages]}
            type="text"
            label="Programming languages (comma-separated)"
            placeholder="Elixir, TypeScript, Python"
          />

          <div>
            <label class="block text-sm font-medium text-[var(--color-text)] mb-2">
              Pick interests
            </label>
            <div class="flex flex-wrap gap-2">
              <%= for interest <- @suggested_interests do %>
                <button
                  type="button"
                  phx-click="toggle_interest"
                  phx-value-interest={interest}
                  class={[
                    "px-3 py-1 rounded-full text-xs font-medium border transition-colors cursor-pointer",
                    if(interest in @selected_interests,
                      do:
                        "bg-[var(--color-primary-soft)] text-[var(--color-primary)] border-[var(--color-primary)]/40",
                      else:
                        "bg-[var(--color-surface-alt)] text-[var(--color-text-muted)] border-[var(--color-border)]"
                    )
                  ]}
                >
                  {interest}
                </button>
              <% end %>
            </div>
          </div>

          <.input field={@form[:interests]} type="text" label="Other interests (comma-separated)" />

          <div class="pt-3 flex items-center justify-between gap-3 border-t border-[var(--color-border)]">
            <.link navigate={~p"/"} class="text-sm text-[var(--color-text-muted)] hover:underline">
              Skip for now
            </.link>
            <button type="submit" class="red-btn-primary px-6 py-2.5 text-sm cursor-pointer">
              Save &amp; Continue
            </button>
          </div>
        </.form>

        <%= if @suggested_users != [] do %>
          <section class="space-y-3">
            <h2 class="text-base font-semibold">Suggested people to follow</h2>
            <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <%= for person <- @suggested_users do %>
                <div class="red-surface rounded-xl p-4 flex items-center justify-between gap-3">
                  <div class="flex items-center gap-3 min-w-0">
                    <DesignSystem.avatar
                      src={person.avatar_url}
                      name={person.display_name || person.username}
                      size="sm"
                    />
                    <div class="min-w-0">
                      <p class="text-sm font-medium truncate">
                        {person.display_name || person.username}
                      </p>
                      <p class="text-xs text-[var(--color-text-subtle)] truncate">
                        @{person.username}
                      </p>
                    </div>
                  </div>
                  <button
                    type="button"
                    phx-click="follow_user"
                    phx-value-id={person.id}
                    class="red-btn-secondary px-3 py-1.5 text-xs shrink-0 cursor-pointer"
                  >
                    Follow
                  </button>
                </div>
              <% end %>
            </div>
          </section>
        <% end %>

        <%= if @suggested_communities != [] do %>
          <section class="space-y-3">
            <h2 class="text-base font-semibold">Recommended communities</h2>
            <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <%= for server <- @suggested_communities do %>
                <div class="red-surface rounded-xl p-4 flex items-center justify-between gap-3">
                  <div class="min-w-0">
                    <p class="text-sm font-medium truncate">{server.name}</p>
                    <p class="text-xs text-[var(--color-text-subtle)] truncate">
                      {server.description || "Public community"}
                    </p>
                  </div>
                  <button
                    type="button"
                    phx-click="join_community"
                    phx-value-id={server.id}
                    class="red-btn-secondary px-3 py-1.5 text-xs shrink-0 cursor-pointer"
                  >
                    Join
                  </button>
                </div>
              <% end %>
            </div>
          </section>
        <% end %>
      </div>
    </Layouts.app>
    """
  end
end
