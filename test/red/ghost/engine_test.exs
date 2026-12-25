defmodule Red.Ghost.EngineTest do
  use Red.DataCase, async: true
  alias Red.Ghost

  describe "verify_session/1" do
    test "rejects unverified SIWE payloads when no cryptographic verifier is configured" do
      payload = %{
        address: "0x1111111111111111111111111111111111111111",
        signature: "0x" <> String.duplicate("a", 130),
        message: "Sign in to Project Red",
        nonce: "nonce123"
      }

      assert {:error, :signature_verifier_not_configured} = Ghost.verify_session(payload)
    end

    test "rejects invalid ethereum address formats" do
      payload = %{
        address: "not-an-address",
        signature: "0x" <> String.duplicate("a", 130),
        message: "msg",
        nonce: "nonce"
      }

      assert {:error, :invalid_address} = Ghost.verify_session(payload)
    end

    test "rejects unverified passkey maps without passkey_verified?: true" do
      assert {:error, :unauthenticated} = Ghost.verify_session(%{passkey_id: "pk_999"})
    end

    test "accepts verified passkey sessions" do
      assert {:ok, %{authenticated: true, method: :passkey}} =
               Ghost.verify_session(%{passkey_id: "pk_999", passkey_verified?: true})
    end
  end

  describe "evaluate_token_gate/2" do
    test "authorizes user with sufficient balance" do
      user_state = %{tokens: %{"VIP_NFT" => 1}}
      gate_config = %{"required_token" => "VIP_NFT", "min_balance" => 1}

      assert {:ok, :authorized} = Ghost.evaluate_token_gate(user_state, gate_config)
    end

    test "locks access when user lacks tokens" do
      user_state = %{tokens: %{}}
      gate_config = %{"required_token" => "VIP_NFT", "min_balance" => 1}

      assert {:error, :gate_locked} = Ghost.evaluate_token_gate(user_state, gate_config)
    end
  end

  describe "StorageBridge" do
    test "computes deterministic sha256 digest without fabricating an IPFS CID" do
      payload = %{"test" => "data"}
      digest = Ghost.compute_cid(payload)
      assert String.starts_with?(digest, "sha256:")
      refute String.starts_with?(digest, "Qm")
    end

    test "returns :ipfs_not_configured honestly when no provider is set" do
      assert {:error, :ipfs_not_configured} = Ghost.pin_to_ipfs(%{"test" => "data"})
    end

    test "refuses to publicly pin private payloads" do
      assert {:error, :private_content_cannot_be_publicly_pinned} =
               Ghost.pin_to_ipfs(%{"secret" => true}, visibility: :private)
    end
  end

  describe "Oracle & Keeper honest defaults" do
    test "Keeper financial operations remain disabled by default" do
      assert {:error, :finance_disabled} = Red.Keeper.transfer("a", "b", 10)
      assert {:error, :finance_disabled} = Red.Keeper.tip_creator("a", "b", 5)
    end

    test "Oracle reputation returns a transparent breakdown" do
      breakdown = Red.Oracle.reputation_breakdown(%{verified_projects: 2, helpful_answers: 3})
      assert breakdown.total == 80
      assert breakdown.level == "Builder"
      assert breakdown.factors.verified_projects == 50
      assert breakdown.factors.helpful_answers == 30
    end
  end
end
