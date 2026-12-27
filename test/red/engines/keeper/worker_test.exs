defmodule Red.Engines.Keeper.WorkerTest do
  use ExUnit.Case, async: false

  alias Red.Keeper

  test "process_tip_async/3 handles casts safely without crashing Keeper.Worker" do
    pid_before = Process.whereis(Red.Keeper.Worker)
    assert is_pid(pid_before)

    :ok = Keeper.tip_async("0x1", "0x2", 10)
    :ok = Keeper.tip_async("0x1", "0x2", -5)
    GenServer.cast(Red.Keeper.Worker, :unknown_cast_message)

    state = :sys.get_state(Red.Keeper.Worker)
    assert is_list(state) or is_map(state)
    assert Process.whereis(Red.Keeper.Worker) == pid_before
  end
end
