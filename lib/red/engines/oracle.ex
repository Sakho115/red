defmodule Red.Oracle do
  @moduledoc """
  Red.Oracle Context: Public API for the Intelligence, Feed Ranking,
  Contribution-Based Reputation, Achievements, and Content Moderation Engine.
  """

  import Ecto.Query

  alias Red.Oracle.{Achievement, ContentFilter, FeedRanker, Reputation, ReputationEvent, Worker}
  alias Red.Repo

  def calculate_trust_score(user_data), do: Reputation.calculate_trust_score(user_data)
  def reputation_breakdown(user_data), do: Reputation.calculate_breakdown(user_data)
  def is_sybil?(user_data), do: Reputation.is_sybil?(user_data)
  def rank_posts(posts, user_profile \\ %{}), do: FeedRanker.rank_posts(posts, user_profile)
  def evaluate_content(text), do: ContentFilter.evaluate_content(text)
  def ai_provider_status, do: ContentFilter.ai_provider_status()
  def scan_async(text), do: Worker.scan_async(text)

  def list_user_achievements(user_id) do
    from(a in Achievement, where: a.user_id == ^user_id, order_by: [desc: a.awarded_at])
    |> Repo.all()
  end

  def award_achievement(user_id, attrs) do
    attrs =
      attrs
      |> Map.new()
      |> Map.put(:user_id, user_id)
      |> Map.put_new(:awarded_at, DateTime.utc_now(:second))

    %Achievement{}
    |> Achievement.changeset(attrs)
    |> Repo.insert(on_conflict: :nothing)
  end

  def record_reputation_event(user_id, attrs) do
    attrs = Map.new(attrs) |> Map.put(:user_id, user_id)

    %ReputationEvent{}
    |> ReputationEvent.changeset(attrs)
    |> Repo.insert()
  end

  def list_reputation_events(user_id, limit \\ 20) do
    from(e in ReputationEvent,
      where: e.user_id == ^user_id,
      order_by: [desc: e.inserted_at],
      limit: ^limit
    )
    |> Repo.all()
  end
end
