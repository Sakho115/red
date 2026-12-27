defmodule Red.Engines.Sentinel.IntegrationTest do
  use Red.DataCase, async: false

  import Red.AccountsFixtures

  alias Red.{Accounts, Sentinel}

  describe "Sentinel.SessionVault revocation" do
    test "deletes base64-encoded session tokens from PostgreSQL and broadcasts PubSub disconnect" do
      user = user_fixture()
      raw_token = :crypto.strong_rand_bytes(32)
      encoded_token = Base.encode64(raw_token, padding: false)

      {:ok, _token} =
        Accounts.create_token(%{
          type: :session,
          value: raw_token,
          user_id: user.id,
          device_name: "Sentinel Test Browser"
        })

      assert [_session] = Accounts.list_user_sessions(user.id)

      Phoenix.PubSub.subscribe(Red.PubSub, "sentinel:revocations")

      assert {:ok, result} = Sentinel.revoke_session(encoded_token)
      assert result.revoked == true
      assert result.tokens_deleted == 1
      assert Accounts.list_user_sessions(user.id) == []

      assert_receive {:revoke, ^encoded_token}

      # Revoking an already-revoked or unknown token stays idempotent with 0 deletions
      assert {:ok, %{revoked: true, tokens_deleted: 0}} = Sentinel.revoke_session(encoded_token)
    end
  end

  describe "Sentinel.Worker" do
    test "remains responsive under Red.Engines.Supervisor" do
      pid = Process.whereis(Red.Sentinel.Worker)
      assert is_pid(pid)
      state = :sys.get_state(Red.Sentinel.Worker)
      assert is_list(state) or is_map(state)
    end
  end
end
