defmodule Red.Oracle.FeedRanker do
  @moduledoc """
  Explainable feed ranking engine for Oracle.
  Scores posts using recency decay, community engagement, contribution trust,
  and optional user-selected topic preferences. Attaches `:rank_reason` tags
  so users can see why an item appears higher.
  """

  alias Red.Oracle.Reputation

  @doc """
  Ranks a list of post maps/structs according to recency, engagement, trust,
  and optional topic interests (`user_profile[:interests]`).
  """
  def rank_posts(posts, user_profile \\ %{}) when is_list(posts) do
    user_trust = Reputation.calculate_trust_score(user_profile)

    interests =
      user_profile
      |> Map.get(:interests, [])
      |> normalize_tags()

    posts
    |> Enum.map(fn post ->
      {score, reasons} = compute_post_score(post, user_trust, interests)

      post
      |> Map.put(:rank_score, score)
      |> Map.put(:rank_reasons, reasons)
    end)
    |> Enum.sort_by(& &1.rank_score, :desc)
  end

  defp compute_post_score(post, user_trust, interests) do
    likes = numeric_attr(post, :likes_count, 0)
    comments = numeric_attr(post, :comments_count, 0)
    reposts = numeric_attr(post, :reposts_count, 0)
    author_score = numeric_attr(post, :author_trust_score, 0.3)
    age_hours = numeric_attr(post, :age_hours, 0)
    tags = post |> Map.get(:hashtags, []) |> normalize_tags()

    matched_interests = Enum.filter(tags, &(&1 in interests))
    interest_boost = length(matched_interests) * 4.0
    engagement = likes * 1.0 + comments * 2.0 + reposts * 1.5
    recency_factor = 1.0 / (1.0 + max(age_hours, 0) / 24.0)
    trust_weight = 0.5 + user_trust * 0.25 + author_score * 0.25

    score = Float.round((engagement + interest_boost + 1.0) * trust_weight * recency_factor, 2)

    reasons =
      []
      |> maybe_add(matched_interests != [], "Matches your interests")
      |> maybe_add(comments >= 3, "Active discussion")
      |> maybe_add(age_hours <= 6, "Recent")
      |> maybe_add(author_score >= 0.6, "Trusted contributor")

    {score, if(reasons == [], do: ["Chronological"], else: reasons)}
  end

  defp maybe_add(list, true, item), do: [item | list]
  defp maybe_add(list, false, _item), do: list

  defp normalize_tags(tags) when is_list(tags) do
    tags
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.downcase/1)
  end

  defp normalize_tags(_), do: []

  defp numeric_attr(map, key, default) do
    case Map.get(map, key) do
      val when is_number(val) -> val
      _ -> default
    end
  end
end
