defmodule Red.Oracle.Reputation do
  @moduledoc """
  Transparent, contribution-based reputation engine for Oracle.

  Reputation reflects real collaboration signals (verified projects, accepted
  contributions, helpful answers, peer endorsements, and community participation)
  rather than follower counts, likes, or token balances alone. Every calculation
  returns an inspectable breakdown so users understand why their score changed.
  """

  @weights %{
    verified_projects: 25,
    accepted_contributions: 15,
    helpful_answers: 10,
    peer_endorsements: 8,
    community_participation: 3,
    verified_achievements: 20,
    passkey_security: 10
  }

  @doc """
  Computes a normalized trust score (0.0 to 1.0) from contribution metrics.
  """
  def calculate_trust_score(user_data) when is_map(user_data) do
    %{normalized: score} = calculate_breakdown(user_data)
    score
  end

  @doc """
  Computes a transparent integer score, level label, and per-factor breakdown.
  """
  def calculate_breakdown(user_data) when is_map(user_data) do
    verified_projects = count_attr(user_data, :verified_projects)
    accepted_contributions = count_attr(user_data, :accepted_contributions)
    helpful_answers = count_attr(user_data, :helpful_answers)
    peer_endorsements = count_attr(user_data, :peer_endorsements)
    community_participation = min(count_attr(user_data, :community_participation), 50)
    verified_achievements = count_attr(user_data, :verified_achievements)
    passkey_verified = if Map.get(user_data, :verified_passkey, false), do: 1, else: 0

    factors = %{
      verified_projects: verified_projects * @weights.verified_projects,
      accepted_contributions: accepted_contributions * @weights.accepted_contributions,
      helpful_answers: helpful_answers * @weights.helpful_answers,
      peer_endorsements: peer_endorsements * @weights.peer_endorsements,
      community_participation: community_participation * @weights.community_participation,
      verified_achievements: verified_achievements * @weights.verified_achievements,
      passkey_security: passkey_verified * @weights.passkey_security
    }

    total = factors |> Map.values() |> Enum.sum()
    normalized = total |> Kernel./(250.0) |> min(1.0) |> Float.round(2)

    %{
      total: total,
      normalized: normalized,
      level: level_for_score(total),
      factors: factors,
      weights: @weights
    }
  end

  @doc """
  Flags accounts showing basic automated/new-account risk signals for review.
  Never silently bans users — used only as a transparent review signal.
  """
  def is_sybil?(user_data) when is_map(user_data) do
    breakdown = calculate_breakdown(user_data)
    age_days = count_attr(user_data, :account_age_days)
    passkey? = Map.get(user_data, :verified_passkey, false)

    breakdown.total == 0 and age_days < 2 and not passkey?
  end

  def level_for_score(total) when total >= 500, do: "Architect"
  def level_for_score(total) when total >= 250, do: "Maintainer"
  def level_for_score(total) when total >= 100, do: "Contributor"
  def level_for_score(total) when total >= 25, do: "Builder"
  def level_for_score(_), do: "Beginner"

  defp count_attr(map, key) do
    case Map.get(map, key, 0) do
      n when is_integer(n) and n > 0 -> n
      _ -> 0
    end
  end
end
