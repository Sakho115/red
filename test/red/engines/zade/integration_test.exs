defmodule Red.Engines.Zade.IntegrationTest do
  use Red.DataCase, async: false

  alias Red.Repo
  alias Red.Zade

  alias Red.Zade.{
    AuditEvent,
    AuditVault,
    Commander,
    DefconController,
    HealingCore,
    PolicyEnforcer,
    TelemetryAggregator
  }

  setup do
    on_exit(fn ->
      PolicyEnforcer.reset_to_defaults("test:cleanup")
      DefconController.set_level(5)
      _ = :sys.get_state(DefconController)
    end)

    :ok
  end

  describe "PubSub command and telemetry integration" do
    test "PolicyEnforcer, Commander, and DefconController broadcast on zade:commands" do
      Phoenix.PubSub.subscribe(Red.PubSub, "zade:commands")

      {:ok, _} = PolicyEnforcer.push(:ui_mode, :read_only, "zade_integ")
      assert_receive {:policy_update, :ui_mode, :read_only}

      {:ok, _} = Commander.execute(:ban_wallet, %{address: "0xabc123"}, "zade_integ")
      assert_receive {:ban_wallet, "0xabc123"}

      :ok = DefconController.set_level(2)
      _ = :sys.get_state(DefconController)
      assert_receive {:defcon, 2, :high_risk}
      assert_receive {:policy_update, :gas_sponsorship, :suspended}
    end

    test "TelemetryAggregator aggregates heartbeats from zade:telemetry" do
      Phoenix.PubSub.broadcast(
        Red.PubSub,
        "zade:telemetry",
        {:engine_heartbeat, :oracle, %{status: :online, queue_length: 3}}
      )

      _ = :sys.get_state(TelemetryAggregator)
      oracle = Zade.engine_status(:oracle)
      assert oracle.status == :online
      assert oracle.queue_length == 3
      assert %DateTime{} = oracle.last_seen

      snapshot = Zade.system_status()
      assert Map.has_key?(snapshot.engines, :ghost)
      assert snapshot.defcon_level in 1..5
    end
  end

  describe "AuditVault PostgreSQL persistence" do
    test "persists struct-bearing payloads cleanly to audit_events" do
      handler_id = "zade-audit-test-#{System.unique_integer([:positive])}"
      test_pid = self()

      unique_action = :"persist_struct_#{System.unique_integer([:positive])}"
      action_str = to_string(unique_action)

      :telemetry.attach(
        handler_id,
        [:red, :repo, :query],
        fn _event, _meas, meta, _cfg ->
          params = meta[:params] || []

          if is_binary(meta[:source]) and meta[:source] == "audit_events" and
               Enum.any?(params, &(&1 == action_str)) do
            send(test_pid, :audit_inserted)
          end
        end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler_id) end)

      now = DateTime.utc_now(:second)

      {:ok, _entry} =
        AuditVault.record(
          unique_action,
          :zade,
          %{checked_at: now, details: {:ok, :verified}},
          :success,
          "integration_test"
        )

      assert_receive :audit_inserted, 2_000

      persisted =
        AuditEvent
        |> where([e], e.action == ^to_string(unique_action))
        |> Repo.one!()

      assert persisted.actor == "integration_test"
      assert persisted.target == "zade"
      assert persisted.outcome == "success"
      assert is_binary(persisted.payload["checked_at"])
      assert persisted.payload["details"] == ["ok", "verified"]
    end
  end

  describe "HealingCore and supervisor recovery" do
    test "HealingCore restarts a terminated engine worker and publishes recovery telemetry" do
      old_pid = Process.whereis(Red.Keeper.Worker)
      assert is_pid(old_pid)

      ref = Process.monitor(old_pid)
      assert :ok = Supervisor.terminate_child(Red.Engines.Supervisor, Red.Keeper.Worker)
      assert_receive {:DOWN, ^ref, :process, ^old_pid, _reason}, 1_000
      assert is_nil(Process.whereis(Red.Keeper.Worker))

      Phoenix.PubSub.subscribe(Red.PubSub, "zade:telemetry")
      Zade.heal()
      _ = :sys.get_state(HealingCore)

      assert_receive {:engine_heartbeat, :keeper, %{status: :online}}, 2_000
      new_pid = Process.whereis(Red.Keeper.Worker)
      assert is_pid(new_pid)
      assert new_pid != old_pid
    end
  end
end
