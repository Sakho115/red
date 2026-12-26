defmodule Red.Governance do
  @moduledoc """
  Transparent off-chain community and platform governance context.
  Votes are persisted in PostgreSQL with one-vote-per-account constraints
  and never masquerade as on-chain transactions.
  """
  import Ecto.Query

  alias Red.Accounts.User
  alias Red.Governance.{Proposal, Vote}
  alias Red.Repo

  def list_proposals(opts \\ []) do
    status = Keyword.get(opts, :status)
    server_id = Keyword.get(opts, :server_id)

    from(p in Proposal,
      order_by: [desc: p.inserted_at, desc: p.id],
      preload: [:author, :server, :votes]
    )
    |> maybe_filter_status(status)
    |> maybe_filter_server(server_id)
    |> Repo.all()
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

    %Proposal{}
    |> Proposal.changeset(normalized)
    |> Repo.insert()
    |> case do
      {:ok, p} -> {:ok, Repo.preload(p, [:author, :server, :votes])}
      err -> err
    end
  end

  def cast_vote(proposal_id, %User{} = voter, option_index) when is_integer(option_index) do
    case Repo.get(Proposal, proposal_id) do
      nil ->
        {:error, :not_found}

      %Proposal{status: status} when status != "open" ->
        {:error, :proposal_closed}

      %Proposal{options: options} = proposal ->
        if option_index >= 0 and option_index < length(options) do
          %Vote{}
          |> Vote.changeset(%{
            proposal_id: proposal.id,
            voter_id: voter.id,
            option_index: option_index
          })
          |> Repo.insert()
        else
          {:error, :invalid_option}
        end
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
