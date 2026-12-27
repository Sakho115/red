defmodule Red.Engines.Ghost.IntegrationTest do
  use ExUnit.Case, async: false

  alias Red.Ghost
  alias Red.Zade.PolicyEnforcer

  setup do
    on_exit(fn ->
      PolicyEnforcer.reset_to_defaults("test:cleanup")
    end)

    :ok
  end

  describe "Ghost.Engine policy enforcement and PubSub events" do
    test "executes authenticated post action and broadcasts event on ghost:events" do
      Phoenix.PubSub.subscribe(Red.PubSub, "ghost:events")

      session = %{passkey_id: "pk_ghost_1", passkey_verified?: true}

      assert {:ok, post} =
               Ghost.dispatch("create_post", %{"content" => "  Ghost test post  "}, session)

      assert post.content == "Ghost test post"
      assert post.status == :optimistic_pending
      assert_receive {:ghost_event, "create_post", ^post}

      assert {:ok, %{count: 1, reaction: "rocket"}} =
               Ghost.dispatch("react", %{"reaction" => "rocket"}, session)

      assert {:ok, %{status: :processed}} = Ghost.dispatch("custom_action", %{}, session)
    end

    test "blocks execution when Zade PolicyEnforcer disables ghost_writes" do
      {:ok, _} = PolicyEnforcer.push(:ghost_writes, :disabled, "ghost_test")
      session = %{passkey_id: "pk_ghost_2", passkey_verified?: true}

      assert {:error, :platform_read_only} =
               Ghost.dispatch("create_post", %{"content" => "blocked"}, session)
    end
  end

  describe "Ghost.Worker async execution" do
    test "forwards user_session through dispatch_async/1 and runs zero-arity tasks" do
      Phoenix.PubSub.subscribe(Red.PubSub, "ghost:events")

      Ghost.dispatch_async(%{
        type: "create_post",
        payload: %{"content" => "  Async via worker  "},
        user_session: %{passkey_id: "pk_async", passkey_verified?: true}
      })

      assert_receive {:ghost_event, "create_post", %{content: "Async via worker"}}, 2_000

      parent = self()
      Ghost.dispatch_async(fn -> send(parent, :ghost_lambda_done) end)
      assert_receive :ghost_lambda_done, 2_000

      _ = :sys.get_state(Red.Ghost.Worker)
    end
  end
end
