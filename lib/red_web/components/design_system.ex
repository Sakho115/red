defmodule RedWeb.DesignSystem do
  @moduledoc """
  Unified, accessible, light/dark-aware UI component library for Project Red.
  Inspired by Discord navigation, Instagram social clarity, LinkedIn credibility,
  Linear precision, and GitHub developer workflows.
  """
  use Phoenix.Component
  use RedWeb, :verified_routes

  import RedWeb.CoreComponents, only: [icon: 1]

  @doc """
  Renders a user avatar using an image URL or local initials fallback
  (no external avatar API requests).
  """
  attr :src, :string, default: nil
  attr :name, :string, required: true
  attr :size, :string, default: "md", values: ~w(xs sm md lg xl)
  attr :online, :boolean, default: false

  def avatar(assigns) do
    size_class =
      case assigns.size do
        "xs" -> "w-6 h-6 text-[10px]"
        "sm" -> "w-8 h-8 text-xs"
        "md" -> "w-10 h-10 text-sm"
        "lg" -> "w-14 h-14 text-lg"
        "xl" -> "w-24 h-24 text-2xl"
      end

    initial =
      assigns.name
      |> to_string()
      |> String.trim()
      |> String.first()
      |> case do
        nil -> "?"
        ch -> String.upcase(ch)
      end

    assigns = assign(assigns, size_class: size_class, initial: initial)

    ~H"""
    <div class={[
      "relative inline-flex shrink-0 items-center justify-center rounded-full bg-[var(--color-surface-alt)] border border-[var(--color-border)] font-semibold text-[var(--color-text)] overflow-hidden",
      @size_class
    ]}>
      <%= if @src && @src != "" do %>
        <img src={@src} alt={@name} class="w-full h-full object-cover" loading="lazy" />
      <% else %>
        <span aria-hidden="true">{@initial}</span>
      <% end %>
      <%= if @online do %>
        <span
          class="absolute bottom-0 right-0 w-2.5 h-2.5 rounded-full bg-[var(--color-success)] ring-2 ring-[var(--color-surface)]"
          aria-label="Online"
        >
        </span>
      <% end %>
    </div>
    """
  end

  @doc """
  Renders a neutral or semantic pill badge.
  """
  attr :tone, :string,
    default: "neutral",
    values: ~w(neutral primary accent success warning danger)

  attr :class, :string, default: ""
  slot :inner_block, required: true

  def pill_badge(assigns) do
    tone_class =
      case assigns.tone do
        "primary" ->
          "bg-[var(--color-primary-soft)] text-[var(--color-primary)] border-[var(--color-primary)]/20"

        "accent" ->
          "bg-[var(--color-accent-soft)] text-[var(--color-accent)] border-[var(--color-accent)]/20"

        "success" ->
          "bg-[var(--color-success-soft)] text-[var(--color-success)] border-[var(--color-success)]/20"

        "warning" ->
          "bg-[var(--color-warning-soft)] text-[var(--color-warning)] border-[var(--color-warning)]/20"

        "danger" ->
          "bg-[var(--color-danger-soft)] text-[var(--color-danger)] border-[var(--color-danger)]/20"

        _ ->
          "bg-[var(--color-surface-alt)] text-[var(--color-text-muted)] border-[var(--color-border)]"
      end

    assigns = assign(assigns, :tone_class, tone_class)

    ~H"""
    <span class={[
      "inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-xs font-medium border",
      @tone_class,
      @class
    ]}>
      {render_slot(@inner_block)}
    </span>
    """
  end

  @doc """
  Renders a clean page header with optional subtitle and actions slot.
  """
  attr :title, :string, required: true
  attr :subtitle, :string, default: nil
  slot :actions

  def page_header(assigns) do
    ~H"""
    <header class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-3 pb-5 border-b border-[var(--color-border)]">
      <div>
        <h1 class="text-2xl font-bold tracking-tight text-[var(--color-text)]">{@title}</h1>
        <%= if @subtitle do %>
          <p class="mt-1 text-sm text-[var(--color-text-muted)]">{@subtitle}</p>
        <% end %>
      </div>
      <%= if @actions != [] do %>
        <div class="flex flex-wrap items-center gap-2">
          {render_slot(@actions)}
        </div>
      <% end %>
    </header>
    """
  end

  @doc """
  Renders a clean KPI/stat card.
  """
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :hint, :string, default: nil
  attr :icon, :string, default: nil

  def stat_card(assigns) do
    ~H"""
    <div class="red-surface rounded-xl p-4">
      <div class="flex items-center justify-between">
        <span class="text-xs font-medium text-[var(--color-text-subtle)]">{@label}</span>
        <%= if @icon do %>
          <.icon name={@icon} class="w-4 h-4 text-[var(--color-text-subtle)]" />
        <% end %>
      </div>
      <div class="mt-2 text-2xl font-bold tracking-tight text-[var(--color-text)]">{@value}</div>
      <%= if @hint do %>
        <p class="mt-1 text-xs text-[var(--color-text-muted)]">{@hint}</p>
      <% end %>
    </div>
    """
  end

  @doc """
  Renders an accessible empty state card.
  """
  attr :icon, :string, default: "hero-inbox"
  attr :title, :string, required: true
  attr :description, :string, required: true
  slot :action

  def empty_state(assigns) do
    ~H"""
    <div class="red-surface rounded-xl p-10 text-center">
      <div class="mx-auto mb-3 inline-flex h-12 w-12 items-center justify-center rounded-full bg-[var(--color-surface-alt)] text-[var(--color-text-subtle)]">
        <.icon name={@icon} class="w-6 h-6" />
      </div>
      <h3 class="text-base font-semibold text-[var(--color-text)]">{@title}</h3>
      <p class="mt-1 max-w-md mx-auto text-sm text-[var(--color-text-muted)]">{@description}</p>
      <%= if @action != [] do %>
        <div class="mt-5 flex justify-center gap-2">
          {render_slot(@action)}
        </div>
      <% end %>
    </div>
    """
  end

  @doc """
  Renders a subtle accessible loading skeleton.
  """
  attr :rows, :integer, default: 3

  def loading_skeleton(assigns) do
    ~H"""
    <div class="space-y-3" aria-busy="true" aria-label="Loading content">
      <%= for _i <- 1..@rows do %>
        <div class="red-surface rounded-xl p-4 space-y-3">
          <div class="flex items-center gap-3">
            <div class="w-10 h-10 rounded-full shimmer"></div>
            <div class="space-y-2 flex-1">
              <div class="h-3.5 w-32 rounded shimmer"></div>
              <div class="h-2.5 w-20 rounded shimmer"></div>
            </div>
          </div>
          <div class="h-3 w-full rounded shimmer"></div>
          <div class="h-3 w-4/5 rounded shimmer"></div>
        </div>
      <% end %>
    </div>
    """
  end

  @doc """
  Renders a mainstream social post card supporting post types, hashtags,
  optional IPFS pinning badge, reactions, bookmarks, and ranking explanations.
  """
  attr :post, :map, required: true
  attr :id, :string, default: nil
  attr :current_user, :map, default: nil
  attr :show_actions, :boolean, default: true

  def social_post_card(assigns) do
    post = assigns.post
    repost_origin = loaded_assoc(Map.get(post, :repost_of))
    quote_origin = loaded_assoc(Map.get(post, :quote_of))
    display_post = repost_origin || post

    author = loaded_assoc(Map.get(display_post, :user)) || loaded_assoc(Map.get(post, :user))
    reposter = if repost_origin, do: loaded_assoc(Map.get(post, :user)), else: nil

    author_name = (author && (author.display_name || author.username)) || "Member"
    author_handle = (author && author.username) || "member"
    author_avatar = author && author.avatar_url
    rank_reasons = Map.get(post, :rank_reasons, [])
    hashtags = Map.get(display_post, :hashtags, []) || []
    media_urls = Map.get(display_post, :media_urls, []) || []
    alt_texts = Map.get(display_post, :alt_texts, []) || []
    viewer_id = assigns.current_user && assigns.current_user.id
    poll_info = build_poll_info(display_post, viewer_id)
    is_author? = not is_nil(viewer_id) and post.user_id == viewer_id
    card_uid = assigns.id || post.id

    assigns =
      assign(assigns,
        display_post: display_post,
        quote_origin: quote_origin,
        reposter: reposter,
        author_name: author_name,
        author_handle: author_handle,
        author_avatar: author_avatar,
        rank_reasons: rank_reasons,
        hashtags: hashtags,
        media_urls: media_urls,
        alt_texts: alt_texts,
        poll_info: poll_info,
        is_author?: is_author?,
        card_uid: card_uid
      )

    ~H"""
    <article
      id={@id}
      class="red-surface rounded-xl p-4 sm:p-5 transition-colors hover:border-[var(--color-border-strong)]"
    >
      <%= if @reposter do %>
        <div class="mb-2 flex items-center gap-1.5 text-xs text-[var(--color-text-subtle)]">
          <.icon name="hero-arrow-path-rounded-square" class="w-3.5 h-3.5" />
          <span>Reposted by @{@reposter.username}</span>
        </div>
      <% end %>

      <div class="flex items-start gap-3">
        <.link navigate={~p"/u/#{@author_handle}"} class="shrink-0">
          <.avatar src={@author_avatar} name={@author_name} size="md" />
        </.link>

        <div class="flex-1 min-w-0">
          <div class="flex flex-wrap items-center justify-between gap-2">
            <div class="flex flex-wrap items-center gap-x-2 gap-y-0.5 min-w-0">
              <.link
                navigate={~p"/u/#{@author_handle}"}
                class="text-sm font-semibold text-[var(--color-text)] hover:underline truncate"
              >
                {@author_name}
              </.link>
              <span class="text-xs text-[var(--color-text-subtle)] truncate">@{@author_handle}</span>
              <%= if Map.get(@post, :inserted_at) do %>
                <.link
                  navigate={~p"/posts/#{@post.id}"}
                  class="text-xs text-[var(--color-text-subtle)] hover:underline"
                >
                  · {Calendar.strftime(@post.inserted_at, "%b %d")}
                </.link>
              <% end %>
            </div>

            <div class="flex items-center gap-1.5">
              <%= if Map.get(@display_post, :post_type) && @display_post.post_type != "text" do %>
                <.pill_badge tone="accent">
                  {String.replace(@display_post.post_type, "_", " ")}
                </.pill_badge>
              <% end %>
              <%= if Map.get(@post, :ipfs_pin_status) == "pinned" && Map.get(@post, :ipfs_cid) do %>
                <.pill_badge tone="success">IPFS pinned</.pill_badge>
              <% end %>
            </div>
          </div>

          <%= if Map.get(@display_post, :content_warning) && @display_post.content_warning != "" do %>
            <div class="mt-2 px-3 py-1.5 rounded-lg bg-[var(--color-warning-soft)] text-[var(--color-warning)] text-xs font-medium">
              Content notice: {@display_post.content_warning}
            </div>
          <% end %>

          <p class="mt-2 text-sm leading-relaxed text-[var(--color-text)] whitespace-pre-wrap break-words">
            {@display_post.body}
          </p>

          <%= if @media_urls != [] do %>
            <div class={[
              "mt-3 grid gap-2",
              if(length(@media_urls) == 1, do: "grid-cols-1", else: "grid-cols-2")
            ]}>
              <%= for {url, idx} <- Enum.with_index(@media_urls) do %>
                <img
                  src={url}
                  alt={Enum.at(@alt_texts, idx) || "Post attachment #{idx + 1}"}
                  loading="lazy"
                  class="w-full max-h-80 object-cover rounded-lg border border-[var(--color-border)] bg-[var(--color-surface-alt)]"
                />
              <% end %>
            </div>
          <% end %>

          <%= if Map.get(@display_post, :code_snippet) && @display_post.code_snippet != "" do %>
            <div class="mt-3 rounded-lg border border-[var(--color-border)] overflow-hidden bg-[var(--color-surface-alt)]">
              <div class="px-3 py-1.5 border-b border-[var(--color-border)] flex items-center justify-between text-[11px] text-[var(--color-text-subtle)]">
                <span class="font-mono uppercase tracking-wide">
                  {Map.get(@display_post, :code_language) || "code"}
                </span>
                <button
                  type="button"
                  id={"copy-code-#{@card_uid}"}
                  phx-hook="CopyText"
                  data-copy={@display_post.code_snippet}
                  class="hover:text-[var(--color-text)] font-medium cursor-pointer"
                >
                  Copy
                </button>
              </div>
              <pre class="p-3 overflow-x-auto text-xs font-mono text-[var(--color-text)] leading-relaxed"><code>{@display_post.code_snippet}</code></pre>
            </div>
          <% end %>

          <%= if @poll_info.options != [] do %>
            <div class="mt-3 space-y-2 rounded-xl border border-[var(--color-border)] p-3 bg-[var(--color-surface-alt)]">
              <%= for opt <- @poll_info.options do %>
                <button
                  type="button"
                  phx-click="vote_poll"
                  phx-value-id={@display_post.id}
                  phx-value-option={opt.index}
                  class={[
                    "w-full text-left px-3 py-2 rounded-lg border text-xs transition-colors relative overflow-hidden cursor-pointer",
                    if(@poll_info.viewer_vote == opt.index,
                      do: "border-[var(--color-primary)] font-semibold",
                      else: "border-[var(--color-border)] hover:border-[var(--color-border-strong)]"
                    )
                  ]}
                >
                  <div
                    class="absolute inset-y-0 left-0 bg-[var(--color-primary-soft)] transition-all"
                    style={"width: #{opt.percent}%"}
                  />
                  <div class="relative flex items-center justify-between gap-2">
                    <span>{opt.label}</span>
                    <span class="text-[var(--color-text-subtle)]">
                      {opt.percent}% ({opt.count})
                    </span>
                  </div>
                </button>
              <% end %>
              <p class="text-[11px] text-[var(--color-text-subtle)]">
                {@poll_info.total} {if(@poll_info.total == 1, do: "vote", else: "votes")}
                {if(@poll_info.expired?, do: "· Poll closed", else: "")}
              </p>
            </div>
          <% end %>

          <%= if @quote_origin do %>
            <% q_author = loaded_assoc(Map.get(@quote_origin, :user)) %>
            <.link
              navigate={~p"/posts/#{@quote_origin.id}"}
              class="mt-3 block rounded-xl border border-[var(--color-border)] bg-[var(--color-surface-alt)] p-3 hover:border-[var(--color-border-strong)]"
            >
              <p class="text-xs font-semibold text-[var(--color-text)]">
                {(q_author && (q_author.display_name || q_author.username)) || "Developer"}
                <span class="font-normal text-[var(--color-text-subtle)]">
                  @{(q_author && q_author.username) || "member"}
                </span>
              </p>
              <p class="mt-1 text-xs text-[var(--color-text-muted)] line-clamp-3">
                {@quote_origin.body}
              </p>
            </.link>
          <% end %>

          <%= if Map.get(@display_post, :github_url) && @display_post.github_url != "" do %>
            <a
              href={@display_post.github_url}
              target="_blank"
              rel="noopener noreferrer"
              class="mt-2 inline-flex items-center gap-1.5 text-xs font-medium text-[var(--color-accent)] hover:underline"
            >
              <.icon name="hero-link" class="w-3.5 h-3.5" />
              {@display_post.github_url}
            </a>
          <% end %>

          <%= if @hashtags != [] do %>
            <div class="mt-2.5 flex flex-wrap gap-1.5">
              <%= for tag <- @hashtags do %>
                <.link
                  navigate={~p"/search?q=%23#{tag}"}
                  class="text-xs font-medium text-[var(--color-primary)] hover:underline"
                >
                  #{tag}
                </.link>
              <% end %>
            </div>
          <% end %>

          <%= if @rank_reasons != [] do %>
            <p class="mt-2 text-[11px] text-[var(--color-text-subtle)]">
              Why you're seeing this: {Enum.join(@rank_reasons, " · ")}
            </p>
          <% end %>

          <%= if @show_actions && @current_user do %>
            <div class="mt-3 pt-3 border-t border-[var(--color-border)] flex flex-wrap items-center gap-3.5 text-xs text-[var(--color-text-muted)]">
              <button
                type="button"
                phx-click="toggle_like"
                phx-value-id={@post.id}
                class="inline-flex items-center gap-1.5 hover:text-[var(--color-primary)] transition-colors cursor-pointer"
                aria-label="Like post"
              >
                <.icon name="hero-heart" class="w-4 h-4" />
                <span>{Map.get(@post, :likes_count, 0)}</span>
              </button>

              <.link
                navigate={~p"/posts/#{@post.id}"}
                class="inline-flex items-center gap-1.5 hover:text-[var(--color-text)] transition-colors"
                aria-label="View comments and replies"
              >
                <.icon name="hero-chat-bubble-left" class="w-4 h-4" />
                <span>{Map.get(@post, :comments_count, 0)}</span>
              </.link>

              <button
                type="button"
                phx-click="repost"
                phx-value-id={@display_post.id}
                class="inline-flex items-center gap-1.5 hover:text-[var(--color-success)] transition-colors cursor-pointer"
                aria-label="Repost"
              >
                <.icon name="hero-arrow-path-rounded-square" class="w-4 h-4" />
                <span>{Map.get(@display_post, :reposts_count, 0)}</span>
              </button>

              <.link
                navigate={~p"/posts/#{@display_post.id}?quote=1"}
                class="inline-flex items-center gap-1 hover:text-[var(--color-accent)] transition-colors"
              >
                Quote
              </.link>

              <button
                type="button"
                phx-click="toggle_bookmark"
                phx-value-id={@post.id}
                class="inline-flex items-center gap-1.5 hover:text-[var(--color-accent)] transition-colors cursor-pointer"
                aria-label="Bookmark post"
              >
                <.icon name="hero-bookmark" class="w-4 h-4" />
                <span>Save</span>
              </button>

              <button
                type="button"
                phx-click="request_ipfs_pin"
                phx-value-id={@post.id}
                class="inline-flex items-center gap-1.5 hover:text-[var(--color-success)] transition-colors cursor-pointer"
                aria-label="Pin post to IPFS"
              >
                <.icon name="hero-cloud-arrow-up" class="w-4 h-4" />
                <span>IPFS</span>
              </button>

              <div class="ml-auto flex items-center gap-2.5">
                <%= if @is_author? do %>
                  <.link
                    navigate={~p"/posts/#{@post.id}?edit=1"}
                    class="text-[var(--color-text-subtle)] hover:text-[var(--color-text)]"
                  >
                    Edit
                  </.link>
                  <button
                    type="button"
                    phx-click="pin_post"
                    phx-value-id={@post.id}
                    class="text-[var(--color-text-subtle)] hover:text-[var(--color-primary)] cursor-pointer"
                  >
                    Pin
                  </button>
                  <button
                    type="button"
                    phx-click="delete_post"
                    phx-value-id={@post.id}
                    data-confirm="Delete this post?"
                    class="text-[var(--color-danger)] hover:underline cursor-pointer"
                  >
                    Delete
                  </button>
                <% else %>
                  <button
                    type="button"
                    phx-click="hide_post"
                    phx-value-id={@post.id}
                    class="text-[var(--color-text-subtle)] hover:text-[var(--color-text)] cursor-pointer"
                  >
                    Hide
                  </button>
                <% end %>

                <button
                  type="button"
                  phx-click="report_post"
                  phx-value-id={@post.id}
                  class="inline-flex items-center gap-1 text-[var(--color-text-subtle)] hover:text-[var(--color-danger)] transition-colors cursor-pointer"
                  aria-label="Report post"
                >
                  <.icon name="hero-flag" class="w-3.5 h-3.5" />
                  <span>Report</span>
                </button>
              </div>
            </div>
          <% end %>
        </div>
      </div>
    </article>
    """
  end

  defp loaded_assoc(%Ecto.Association.NotLoaded{}), do: nil
  defp loaded_assoc(value), do: value

  defp build_poll_info(%{post_type: "poll", poll_options: options} = post, viewer_id)
       when is_list(options) and options != [] do
    votes =
      case Map.get(post, :poll_votes) do
        list when is_list(list) -> list
        _ -> []
      end

    total = length(votes)
    counts = Enum.frequencies_by(votes, & &1.option_index)

    viewer_vote =
      case Enum.find(votes, &(&1.user_id == viewer_id)) do
        %{option_index: idx} -> idx
        _ -> nil
      end

    expired? =
      is_struct(Map.get(post, :poll_expires_at), DateTime) and
        DateTime.compare(post.poll_expires_at, DateTime.utc_now()) != :gt

    rendered =
      options
      |> Enum.with_index()
      |> Enum.map(fn {label, idx} ->
        count = Map.get(counts, idx, 0)
        percent = if total > 0, do: round(count * 100 / total), else: 0
        %{index: idx, label: label, count: count, percent: percent}
      end)

    %{options: rendered, total: total, viewer_vote: viewer_vote, expired?: expired?}
  end

  defp build_poll_info(_, _), do: %{options: [], total: 0, viewer_vote: nil, expired?: false}

  @doc """
  Renders a developer project card.
  """
  attr :project, :map, required: true

  def project_card(assigns) do
    ~H"""
    <div class="red-surface rounded-xl p-5 flex flex-col gap-3 hover:border-[var(--color-border-strong)] transition-colors">
      <div class="flex items-start justify-between gap-2">
        <div class="min-w-0">
          <.link
            navigate={~p"/projects/#{@project.id}"}
            class="text-base font-semibold text-[var(--color-text)] hover:underline truncate block"
          >
            {@project.name}
          </.link>
          <span class="text-xs text-[var(--color-text-subtle)] capitalize">
            {Map.get(@project, :category, "software")}
          </span>
        </div>
        <.pill_badge tone={status_tone(Map.get(@project, :status, "building"))}>
          {Map.get(@project, :status, "building")}
        </.pill_badge>
      </div>

      <p class="text-sm text-[var(--color-text-muted)] line-clamp-2">{@project.description}</p>

      <div class="flex flex-wrap gap-1.5 mt-auto">
        <%= if Map.get(@project, :looking_for_developers) do %>
          <.pill_badge tone="primary">Open to collaborators</.pill_badge>
        <% end %>
        <%= for tech <- Enum.take(Map.get(@project, :tech_stack, []) || [], 4) do %>
          <.pill_badge>{tech}</.pill_badge>
        <% end %>
      </div>
    </div>
    """
  end

  defp status_tone("released"), do: "success"
  defp status_tone("testing"), do: "accent"
  defp status_tone("building"), do: "primary"
  defp status_tone("archived"), do: "neutral"
  defp status_tone(_), do: "neutral"

  @doc """
  Renders a community discovery card.
  """
  attr :server, :map, required: true
  attr :joined, :boolean, default: false

  def community_card(assigns) do
    ~H"""
    <div class="red-surface rounded-xl p-5 flex flex-col gap-3 hover:border-[var(--color-border-strong)] transition-colors">
      <div class="flex items-center gap-3">
        <.avatar src={Map.get(@server, :avatar_url)} name={@server.name} size="md" />
        <div class="min-w-0 flex-1">
          <.link
            navigate={~p"/s/#{@server.id}"}
            class="text-base font-semibold text-[var(--color-text)] hover:underline truncate block"
          >
            {@server.name}
          </.link>
          <span class="text-xs text-[var(--color-text-subtle)] capitalize">
            {@server.visibility} · {Map.get(@server, :category, "engineering")}
          </span>
        </div>
      </div>

      <p class="text-sm text-[var(--color-text-muted)] line-clamp-2">
        {@server.description || "A collaborative community on Project Red."}
      </p>

      <div class="mt-auto pt-2 flex items-center justify-between gap-2">
        <%= cond do %>
          <% @joined -> %>
            <.link navigate={~p"/s/#{@server.id}"} class="red-btn-secondary px-3 py-1.5 text-xs">
              Open community
            </.link>
          <% @server.visibility == "restricted" -> %>
            <button
              type="button"
              phx-click="request_membership"
              phx-value-id={@server.id}
              class="red-btn-secondary px-3 py-1.5 text-xs cursor-pointer"
            >
              Request to join
            </button>
          <% true -> %>
            <button
              type="button"
              phx-click="join_server"
              phx-value-id={@server.id}
              class="red-btn-primary px-3 py-1.5 text-xs cursor-pointer"
            >
              Join community
            </button>
        <% end %>
      </div>
    </div>
    """
  end

  @doc """
  Renders a responsive mobile bottom navigation bar.
  """
  attr :active_tab, :atom, default: :home

  def mobile_bottom_nav(assigns) do
    ~H"""
    <nav
      aria-label="Mobile navigation"
      class="md:hidden fixed bottom-0 inset-x-0 z-40 h-16 bg-[var(--color-surface)] border-t border-[var(--color-border)] flex items-center justify-around px-2"
    >
      <.mobile_nav_item href={~p"/"} icon="hero-home" label="Home" active={@active_tab == :home} />
      <.mobile_nav_item
        href={~p"/explore"}
        icon="hero-compass"
        label="Explore"
        active={@active_tab == :explore}
      />
      <.mobile_nav_item
        href={~p"/projects"}
        icon="hero-folder"
        label="Projects"
        active={@active_tab == :projects}
      />
      <.mobile_nav_item
        href={~p"/dms"}
        icon="hero-chat-bubble-left-right"
        label="Chat"
        active={@active_tab == :messages}
      />
      <.mobile_nav_item
        href={~p"/notifications"}
        icon="hero-bell"
        label="Alerts"
        active={@active_tab == :notifications}
      />
    </nav>
    """
  end

  attr :href, :string, required: true
  attr :icon, :string, required: true
  attr :label, :string, required: true
  attr :active, :boolean, default: false

  defp mobile_nav_item(assigns) do
    ~H"""
    <.link
      navigate={@href}
      class={[
        "flex flex-col items-center justify-center gap-0.5 px-3 py-1.5 rounded-lg text-[11px] font-medium transition-colors",
        if(@active, do: "text-[var(--color-primary)]", else: "text-[var(--color-text-subtle)]")
      ]}
    >
      <.icon name={@icon} class="w-5 h-5" />
      <span>{@label}</span>
    </.link>
    """
  end

  @doc """
  Renders a transparent, non-custodial wallet connection status panel.
  """
  attr :wallets, :list, default: []
  attr :verifier_configured, :boolean, default: false

  def wallet_panel(assigns) do
    ~H"""
    <section class="red-surface rounded-xl p-5 space-y-4">
      <div class="flex items-start justify-between gap-3">
        <div>
          <h3 class="text-base font-semibold text-[var(--color-text)]">Connected Wallets</h3>
          <p class="text-xs text-[var(--color-text-muted)] mt-0.5">
            Optional decentralized identity. Project Red never asks for seed phrases or private keys.
          </p>
        </div>
        <.pill_badge tone={if(@verifier_configured, do: "success", else: "warning")}>
          {if(@verifier_configured, do: "SIWE Ready", else: "Verifier Unconfigured")}
        </.pill_badge>
      </div>

      <%= if @wallets == [] do %>
        <p class="text-sm text-[var(--color-text-subtle)]">
          No wallets linked yet. All social and collaboration features work without a wallet.
        </p>
      <% else %>
        <ul class="divide-y divide-[var(--color-border)]">
          <%= for wallet <- @wallets do %>
            <li class="py-3 flex flex-wrap items-center justify-between gap-2">
              <div class="min-w-0">
                <p class="text-sm font-mono text-[var(--color-text)] truncate">{wallet.address}</p>
                <p class="text-xs text-[var(--color-text-subtle)]">
                  Chain {wallet.chain_id}
                  <%= if wallet.is_primary do %>
                    · Primary
                  <% end %>
                </p>
              </div>
              <div class="flex items-center gap-2">
                <%= unless wallet.is_primary do %>
                  <button
                    type="button"
                    phx-click="set_primary_wallet"
                    phx-value-id={wallet.id}
                    class="red-btn-secondary px-2.5 py-1 text-xs cursor-pointer"
                  >
                    Set primary
                  </button>
                <% end %>
                <button
                  type="button"
                  phx-click="unlink_wallet"
                  phx-value-id={wallet.id}
                  class="text-xs font-medium text-[var(--color-danger)] hover:underline cursor-pointer"
                >
                  Unlink
                </button>
              </div>
            </li>
          <% end %>
        </ul>
      <% end %>
    </section>
    """
  end
end
