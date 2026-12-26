defmodule Red.Search do
  @moduledoc """
  Global, permission-aware PostgreSQL full-text and ILIKE search across
  Project Red entities.
  """
  import Ecto.Query

  alias Red.Accounts.User
  alias Red.Communities.{Channel, Server}
  alias Red.Events.Hackathon
  alias Red.Messaging.Message
  alias Red.Projects.Project
  alias Red.Repo
  alias Red.Social.{Post, Thread}
  alias Red.Vault.File, as: VaultFile

  @doc """
  Searches across public users, posts, projects, communities, discussions,
  and events in a single structured map.
  """
  def global_search(query, opts \\ [])

  def global_search(query, opts) when is_binary(query) do
    trimmed = String.trim(query)
    limit = Keyword.get(opts, :limit, 10)

    if trimmed == "" do
      %{users: [], posts: [], projects: [], communities: [], threads: [], events: [], files: []}
    else
      pattern = "%#{trimmed}%"

      %{
        users: search_users(pattern, limit),
        posts: search_public_posts(trimmed, limit),
        projects: search_projects(pattern, limit),
        communities: search_communities(pattern, limit),
        threads: search_public_threads(pattern, limit),
        events: search_events(pattern, limit),
        files: search_public_files(pattern, limit)
      }
    end
  end

  def global_search(_, _opts) do
    %{users: [], posts: [], projects: [], communities: [], threads: [], events: [], files: []}
  end

  def search_users(pattern, limit \\ 10) do
    from(u in User,
      where:
        u.is_private == false and
          (ilike(u.username, ^pattern) or ilike(u.display_name, ^pattern) or
             ilike(u.bio, ^pattern)),
      order_by: [desc: u.reputation_score],
      limit: ^limit
    )
    |> Repo.all()
  end

  def search_public_posts(trimmed, limit \\ 10) do
    from(p in Post,
      where:
        is_nil(p.deleted_at) and p.status == "published" and p.visibility == "public" and
          fragment(
            "to_tsvector('english', coalesce(?, '')) @@ websearch_to_tsquery('english', ?)",
            p.body,
            ^trimmed
          ),
      preload: [:user],
      limit: ^limit
    )
    |> Repo.all()
  end

  def search_projects(pattern, limit \\ 10) do
    from(pr in Project,
      where:
        pr.visibility == "public" and
          (ilike(pr.name, ^pattern) or ilike(pr.description, ^pattern) or
             ilike(pr.category, ^pattern)),
      order_by: [desc: pr.inserted_at],
      limit: ^limit
    )
    |> Repo.all()
  end

  def search_communities(pattern, limit \\ 10) do
    from(s in Server,
      where:
        is_nil(s.deleted_at) and s.visibility == "public" and
          (ilike(s.name, ^pattern) or ilike(s.description, ^pattern)),
      order_by: [desc: s.inserted_at],
      limit: ^limit
    )
    |> Repo.all()
  end

  def search_public_threads(pattern, limit \\ 10) do
    private_proj_ids = from(pr in Project, where: pr.visibility != "public", select: pr.id)
    private_srv_ids = from(s in Server, where: s.visibility != "public", select: s.id)

    from(t in Thread,
      where:
        (is_nil(t.project_id) or t.project_id not in subquery(private_proj_ids)) and
          (is_nil(t.server_id) or t.server_id not in subquery(private_srv_ids)) and
          (ilike(t.title, ^pattern) or ilike(t.content, ^pattern)),
      order_by: [desc: t.inserted_at],
      limit: ^limit
    )
    |> Repo.all()
  end

  def search_events(pattern, limit \\ 10) do
    from(e in Hackathon,
      where: ilike(e.title, ^pattern) or ilike(e.description, ^pattern),
      order_by: [asc: e.start_date],
      limit: ^limit
    )
    |> Repo.all()
  end

  def search_public_files(pattern, limit \\ 10) do
    from(f in VaultFile,
      where: f.visibility == "public" and ilike(f.filename, ^pattern),
      order_by: [desc: f.inserted_at],
      limit: ^limit
    )
    |> Repo.all()
  end

  @doc """
  Searches messages strictly scoped to a given server (respects community boundary).
  """
  def search_messages(search_query, server_id) do
    pattern = "%#{String.trim(search_query)}%"

    from(m in Message,
      join: c in Channel,
      on: m.channel_id == c.id,
      where: c.server_id == ^server_id and ilike(m.content, ^pattern),
      order_by: [desc: m.inserted_at],
      preload: [:user, :channel],
      limit: 50
    )
    |> Repo.all()
  end

  @doc """
  Searches posts strictly scoped to a given server.
  """
  def search_posts(search_query, server_id) do
    pattern = "%#{String.trim(search_query)}%"

    from(p in Post,
      where:
        p.server_id == ^server_id and is_nil(p.deleted_at) and
          (ilike(p.body, ^pattern) or ilike(p.code_snippet, ^pattern)),
      order_by: [desc: p.inserted_at],
      preload: [:user, :channel],
      limit: 50
    )
    |> Repo.all()
  end

  @doc """
  Searches discussion threads strictly scoped to a given server.
  """
  def search_threads(search_query, server_id) do
    pattern = "%#{String.trim(search_query)}%"

    from(t in Thread,
      where:
        t.server_id == ^server_id and (ilike(t.title, ^pattern) or ilike(t.content, ^pattern)),
      order_by: [desc: t.inserted_at],
      preload: [:author, :channel],
      limit: 50
    )
    |> Repo.all()
  end
end
