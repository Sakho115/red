defmodule Red.Governance do
  @moduledoc """
  Transparent off-chain community and platform governance context.
  Votes are persisted in PostgreSQL with one-vote-per-account constraints
  and never masquerade as on-chain transactions.
  """
  import Ecto.Query

  alias Red.Accounts.User
  alias Red.Communities.{Server, ServerMember}
  alias Red.Governance.{Proposal, Vote}
  alias Red.Repo

  def list_proposals(opts \\ []) do
    status = Keyword.get(opts, :status)
    server_id = Keyword.get(opts, :server_id)
    viewer_id = Keyword.get(opts, :viewer_id)

    from(p in Proposal,
      order_by: [desc: p.inserted_at, desc: p.id],
      preload: [:author, :server, :votes]
    )
    |> maybe_filter_visibility(viewer_id)
    |> maybe_filter_status(status)
    |> maybe_filter_server(server_id)
    |> Repo.all()
  end

  defp maybe_filter_visibility(q, nil) do
    public_server_ids = from(s in Server, where: s.visibility == "public", select: s.id)
    from(p in q, where: is_nil(p.server_id) or p.server_id in subquery(public_server_ids))
  end

  defp maybe_filter_visibility(q, viewer_id) do
    public_server_ids = from(s in Server, where: s.visibility == "public", select: s.id)

    member_server_ids =
      from(m in ServerMember, where: m.user_id == ^viewer_id, select: m.server_id)

    from(p in q,
      where:
        is_nil(p.server_id) or p.server_id in subquery(public_server_ids) or
          p.server_id in subquery(member_server_ids)
    )
  end

  defp maybe_filter_status(q, s) when s in [nil, "", "all"], do: q
  defp maybe_filter_status(q, s), do: from(p in q, where: p.status == ^s)

  defp maybe_filter_server(q, nil), do: q
  defp maybe_filter_server(q, sid), do: from(p in q, where: p.server_id == ^sid)

  def create_proposal(%User{} = author, attrs) do
    normalized =
      attrs
      |> Map.new(fn {k, v} -> {to_string(k), v} end)
      |> Map.put("author_id", author.id)
      |> normalize_blank_server_id()

    if can_propose_in_server?(author, normalized["server_id"]) do
      %Proposal{}
      |> Proposal.changeset(normalized)
      |> Repo.insert()
      |> case do
        {:ok, p} -> {:ok, Repo.preload(p, [:author, :server, :votes])}
        err -> err
      end
    else
      {:error, :unauthorized}
    end
  end

  defp normalize_blank_server_id(%{"server_id" => ""} = map), do: Map.put(map, "server_id", nil)
  defp normalize_blank_server_id(map), do: map

  defp can_propose_in_server?(_author, nil), do: true

  defp can_propose_in_server?(%User{role: role}, _sid) when role in ["admin", "moderator"],
    do: true

  defp can_propose_in_server?(%User{id: user_id}, server_id) do
    Repo.exists?(
      from m in ServerMember, where: m.server_id == ^server_id and m.user_id == ^user_id
    )
  end

  def cast_vote(proposal_id, %User{} = voter, option_index) when is_integer(option_index) do
    case Repo.get(Proposal, proposal_id) do
      nil ->
        {:error, :not_found}

      %Proposal{status: status} when status != "open" ->
        {:error, :proposal_closed}

      %Proposal{options: options} = proposal ->
        cond do
          not can_vote_on_proposal?(voter, proposal) ->
            {:error, :unauthorized}

          option_index >= 0 and option_index < length(options) ->
            %Vote{}
            |> Vote.changeset(%{
              proposal_id: proposal.id,
              voter_id: voter.id,
              option_index: option_index
            })
            |> Repo.insert()

          true ->
            {:error, :invalid_option}
        end
    end
  end

  defp can_vote_on_proposal?(_voter, %Proposal{server_id: nil}), do: true

  defp can_vote_on_proposal?(%User{id: user_id}, %Proposal{server_id: server_id}) do
    case Repo.get(Server, server_id) do
      %Server{visibility: "public"} ->
        true

      %Server{} ->
        Repo.exists?(
          from m in ServerMember, where: m.server_id == ^server_id and m.user_id == ^user_id
        )

      nil ->
        false
    end
  end

  def close_proposal_authorized(proposal_id, %User{} = actor) do
    case Repo.get(Proposal, proposal_id) do
      nil ->
        {:error, :not_found}

      %Proposal{} = proposal ->
        if proposal.author_id == actor.id or actor.role in ["admin", "moderator"] do
          proposal |> Proposal.changeset(%{status: "closed"}) |> Repo.update()
        else
          {:error, :unauthorized}
        end
    end
  end

  def tally_votes(%Proposal{options: options, votes: votes}) when is_list(votes) do
    counts = Enum.frequencies_by(votes, & &1.option_index)

    options
    |> Enum.with_index()
    |> Enum.map(fn {label, idx} -> %{label: label, index: idx, count: Map.get(counts, idx, 0)} end)
  end

  def tally_votes(%Proposal{} = proposal) do
    tally_votes(Repo.preload(proposal, :votes))
  end
end
