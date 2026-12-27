defmodule Red.Engines.Zade.UnitTest do
  use ExUnit.Case, async: false

  alias Red.Zade
  alias Red.Zade.{AuditEvent, AuditVault, Commander, DefconController, PolicyEnforcer}

  setup do
    on_exit(fn ->
      PolicyEnforcer.reset_to_defaults("test:cleanup")
      DefconController.set_level(5)
      _ = :sys.get_state(DefconController)
    end)

    :ok
  end

  describe "PolicyEnforcer" do
    test "exposes expected default policy map and individual keys" do
      policies = Zade.policies()
      assert policies.ghost_writes == :enabled
      assert policies.keeper_finance_enabled == false
      assert policies.rate_limit_ceiling == 100
      assert Zade.get_policy(:ui_mode) == :full
      assert is_nil(Zade.get_policy(:nonexistent_policy_key))
    end

    test "push/3 updates live policy and reset_to_defaults/1 restores factory state" do
      assert {:ok, %{key: :rate_limit_ceiling, value: 42}} =
               Zade.push_policy(:rate_limit_ceiling, 42, "test_admin")

      assert PolicyEnforcer.get(:rate_limit_ceiling) == 42

      assert {:ok, :defaults_restored} = Zade.reset_policies("test_admin")
      assert PolicyEnforcer.get(:rate_limit_ceiling) == 100
    end
  end

  describe "DefconController" do
    test "transitions across levels 1..5 and maps labels accurately" do
      for {level, expected_label} <- [
            {4, :elevated},
            {3, :guarded},
            {2, :high_risk},
            {1, :lockdown},
            {5, :nominal}
          ] do
        :ok = Zade.trigger_defcon(level)
        _ = :sys.get_state(DefconController)
        assert Zade.defcon_level() == level
        assert Zade.defcon_status() == expected_label
      end
    end

    test "rejects out-of-range DEFCON levels via function clause" do
      assert_raise FunctionClauseError, fn -> DefconController.set_level(0) end
      assert_raise FunctionClauseError, fn -> DefconController.set_level(6) end
    end
  end

  describe "Commander" do
    test "lists all supported commands" do
      commands = Zade.list_commands()
      assert :flush_all_caches in commands
      assert :set_royalty_split in commands
      assert :trigger_defcon in commands
      assert length(commands) == 10
    end

    test "validates unknown commands and invalid payloads without raising" do
      assert {:error, :unknown_command} = Commander.execute(:delete_universe, %{}, "tester")

      assert {:error, :royalty_must_total_100} =
               Commander.execute(:set_royalty_split, %{creator: 70, platform: 20}, "tester")

      assert {:error, :invalid_defcon_level} =
               Commander.execute(:trigger_defcon, %{level: 9}, "tester")

      assert {:error, {:unhandled_command, :ban_wallet}} =
               Commander.execute(:ban_wallet, %{}, "tester")
    end

    test "executes valid royalty split and DEFCON commands" do
      assert {:ok, %{command: :set_royalty_split, creator: 85, platform: 15}} =
               Commander.execute(:set_royalty_split, %{creator: 85, platform: 15}, "tester")

      assert {:ok, %{command: :trigger_defcon, level: 4, status: :executed}} =
               Commander.execute(:trigger_defcon, %{level: 4}, "tester")

      _ = :sys.get_state(DefconController)
      assert DefconController.current_level() == 4
    end
  end

  describe "AuditVault and AuditEvent" do
    test "records entries newest-first, filters by action, and handles non-positive recent/1 limits" do
      unique_action = :"zade_unit_test_#{System.unique_integer([:positive])}"
      {:ok, entry} = AuditVault.record(unique_action, :zade, %{count: 1}, :success, "unit_test")

      assert String.starts_with?(entry.id, "audit_")
      assert [%{id: first_id} | _] = Zade.recent_audit(1)
      assert first_id == entry.id
      assert [%{action: ^unique_action}] = AuditVault.filter_by_action(unique_action)
      assert AuditVault.recent(0) == []
      assert AuditVault.recent(-5) == []
    end

    test "AuditEvent changeset validates required fields and allowed outcomes" do
      valid =
        AuditEvent.changeset(%AuditEvent{}, %{
          actor: "tester",
          action: "policy_push",
          target: "all",
          payload: %{"key" => "ui_mode"},
          outcome: "success"
        })

      assert valid.valid?

      invalid_outcome =
        AuditEvent.changeset(%AuditEvent{}, %{
          actor: "tester",
          action: "policy_push",
          target: "all",
          outcome: "unknown"
        })

      refute invalid_outcome.valid?
      assert %{outcome: _} = invalid_outcome.errors

      missing_required = AuditEvent.changeset(%AuditEvent{}, %{})
      refute missing_required.valid?
    end
  end

  describe "Zade.Worker" do
    test "responds to status call with online status" do
      status = GenServer.call(Red.Zade.Worker, :status)
      assert status.status == :online
      assert %DateTime{} = status.started_at
    end
  end
end
