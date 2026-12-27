defmodule Red.Engines.Oracle.UnitTest do
  use ExUnit.Case, async: false

  alias Red.Oracle
  alias Red.Oracle.{ContentFilter, FeedRanker, Reputation}

  setup do
    orig_ai = Application.get_env(:red, :oracle_ai, [])

    on_exit(fn ->
      Application.put_env(:red, :oracle_ai, orig_ai)
    end)

    :ok
  end

  describe "Reputation scoring and Sybil heuristics" do
    test "computes transparent weights, 50-cap participation, and 1.0 normalization cap" do
      empty = Oracle.reputation_breakdown(%{})
      assert empty.total == 0
      assert empty.normalized == 0.0
      assert empty.level == "Beginner"

      capped =
        Oracle.reputation_breakdown(%{
          verified_projects: 10,
          accepted_contributions: 10,
          community_participation: 999,
          verified_passkey: true
        })

      assert capped.factors.community_participation == 150
      assert capped.factors.passkey_security == 10
      assert capped.total == 250 + 150 + 150 + 10
      assert capped.normalized == 1.0
      assert capped.level == "Architect"
      assert Oracle.calculate_trust_score(%{verified_projects: 10}) == 1.0
    end

    test "maps all reputation level thresholds accurately" do
      assert Reputation.level_for_score(0) == "Beginner"
      assert Reputation.level_for_score(24) == "Beginner"
      assert Reputation.level_for_score(25) == "Builder"
      assert Reputation.level_for_score(100) == "Contributor"
      assert Reputation.level_for_score(250) == "Maintainer"
      assert Reputation.level_for_score(500) == "Architect"
    end

    test "flags only brand-new zero-contribution unverified accounts in is_sybil?/1" do
      assert Oracle.is_sybil?(%{account_age_days: 0, verified_passkey: false})
      assert Oracle.is_sybil?(%{account_age_days: 1})

      refute Oracle.is_sybil?(%{account_age_days: 1, verified_passkey: true})
      refute Oracle.is_sybil?(%{account_age_days: 2, verified_passkey: false})
      refute Oracle.is_sybil?(%{account_age_days: 0, helpful_answers: 1})
    end
  end

  describe "FeedRanker" do
    test "handles empty list and nil metadata fields safely" do
      assert FeedRanker.rank_posts([]) == []

      ranked =
        FeedRanker.rank_posts(
          [
            %{
              id: 1,
              likes_count: nil,
              comments_count: nil,
              reposts_count: nil,
              author_trust_score: nil,
              age_hours: nil,
              hashtags: nil
            }
          ],
          %{interests: nil}
        )

      assert [%{id: 1, rank_score: score, rank_reasons: reasons}] = ranked
      assert is_float(score)
      assert "Recent" in reasons
    end

    test "ranks matching interests and active recent posts ahead of stale zero-engagement posts" do
      posts = [
        %{
          id: :stale,
          likes_count: 0,
          comments_count: 0,
          age_hours: 120,
          hashtags: ["random"]
        },
        %{
          id: :relevant,
          likes_count: 5,
          comments_count: 4,
          reposts_count: 2,
          author_trust_score: 0.8,
          age_hours: 1,
          hashtags: ["Elixir", "Phoenix"]
        }
      ]

      ranked = Oracle.rank_posts(posts, %{interests: ["elixir"]})
      assert [%{id: :relevant} = top, %{id: :stale}] = ranked
      assert "Matches your interests" in top.rank_reasons
      assert "Active discussion" in top.rank_reasons
      assert "Trusted contributor" in top.rank_reasons
      assert "Recent" in top.rank_reasons
    end
  end

  describe "ContentFilter" do
    test "detects phishing domains, secret solicitation, and excessive uppercase spam" do
      assert {:ok, :clean} = Oracle.evaluate_content("Deploying Phoenix LiveView on Elixir 1.17")
      assert {:ok, :clean} = Oracle.evaluate_content(nil)

      assert {:flagged, :phishing_detected} =
               Oracle.evaluate_content("Claim rewards at https://phish-wallet.xyz now")

      assert {:flagged, :credential_solicitation} =
               Oracle.evaluate_content("Please enter your 12 words seed phrase to verify")

      assert {:flagged, :caps_spam} =
               Oracle.evaluate_content("URGENT BUY THIS TOKEN RIGHT NOW GUARANTEED")

      assert {:ok, :clean} = Oracle.evaluate_content("SHORT CAPS")
    end

    test "reports honest AI provider configuration status" do
      Application.put_env(:red, :oracle_ai, provider: "disabled", api_key: nil)

      assert %{configured?: false, provider: :rule_based_only} =
               ContentFilter.ai_provider_status()

      Application.put_env(:red, :oracle_ai, provider: "openai", api_key: "sk-configured")
      assert %{configured?: true, provider: "openai"} = Oracle.ai_provider_status()
    end
  end
end
