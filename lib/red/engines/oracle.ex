defmodule Red.Oracle do
  @moduledoc """
  Red.Oracle Context: Public API for the Intelligence, Feed Ranking,
  Contribution-Based Reputation, and Content Moderation Engine.
  """

  alias Red.Oracle.{Reputation, FeedRanker, ContentFilter, Worker}

  def calculate_trust_score(user_data), do: Reputation.calculate_trust_score(user_data)
  def reputation_breakdown(user_data), do: Reputation.calculate_breakdown(user_data)
  def is_sybil?(user_data), do: Reputation.is_sybil?(user_data)
  def rank_posts(posts, user_profile \\ %{}), do: FeedRanker.rank_posts(posts, user_profile)
  def evaluate_content(text), do: ContentFilter.evaluate_content(text)
  def ai_provider_status, do: ContentFilter.ai_provider_status()
  def scan_async(text), do: Worker.scan_async(text)
end
