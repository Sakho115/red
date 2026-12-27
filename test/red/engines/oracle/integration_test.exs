defmodule Red.Engines.Oracle.IntegrationTest do
  use Red.DataCase, async: false

  import Red.AccountsFixtures

  alias Red.Oracle
  alias Red.Oracle.{Achievement, ReputationEvent}

  describe "Oracle database persistence" do
    test "awards, deduplicates by [user_id, slug], and lists user achievements" do
      user = user_fixture()

      assert {:ok, badge} =
               Oracle.award_achievement(user.id, %{
                 slug: "first-commit",
                 title: "First Commit",
                 description: "Merged first contribution"
               })

      assert badge.slug == "first-commit"

      # Conflict on [user_id, slug] should succeed idempotently via on_conflict: :nothing
      assert {:ok, _duplicate} =
               Oracle.award_achievement(user.id, %{
                 slug: "first-commit",
                 title: "First Commit Duplicate"
               })

      assert [%{slug: "first-commit", title: "First Commit"}] =
               Oracle.list_user_achievements(user.id)
    end

    test "Achievement and ReputationEvent changesets enforce required fields" do
      bad_achievement = Achievement.changeset(%Achievement{}, %{title: "No User"})
      refute bad_achievement.valid?

      bad_event = ReputationEvent.changeset(%ReputationEvent{}, %{delta: 10})
      refute bad_event.valid?
    end

    test "records and lists reputation events respecting limit" do
      user = user_fixture()

      {:ok, _e1} =
        Oracle.record_reputation_event(user.id, %{
          factor: "verified_projects",
          delta: 25,
          reason: "Published open source repo",
          source_type: "project",
          source_id: "proj_1"
        })

      {:ok, _e2} =
        Oracle.record_reputation_event(user.id, %{
          factor: "helpful_answers",
          delta: 10,
          reason: "Accepted answer in Q&A"
        })

      all_events = Oracle.list_reputation_events(user.id)
      assert length(all_events) == 2

      limited = Oracle.list_reputation_events(user.id, 1)
      assert length(limited) == 1
    end
  end

  describe "Oracle.Worker" do
    test "processes async scan casts without crashing" do
      pid = Process.whereis(Red.Oracle.Worker)
      assert is_pid(pid)

      :ok = Oracle.scan_async("Normal Elixir question")
      :ok = Oracle.scan_async("Send your private key")
      GenServer.cast(Red.Oracle.Worker, :unknown_cast)

      _ = :sys.get_state(Red.Oracle.Worker)
      assert Process.whereis(Red.Oracle.Worker) == pid
    end
  end
end
