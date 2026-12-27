defmodule Red.Engines.Ghost.UnitTest do
  use ExUnit.Case, async: false

  alias Red.Ghost.{Pipeline, StorageBridge, Web3State}

  defmodule StubVerifier do
    def verify_personal_sign("0x9999999999999999999999999999999999999999", _msg, _sig) do
      false
    end

    def verify_personal_sign(_address, _message, _signature), do: true
  end

  setup do
    orig_web3 = Application.get_env(:red, :web3, [])
    orig_ipfs = Application.get_env(:red, :ipfs, [])

    on_exit(fn ->
      Application.put_env(:red, :web3, orig_web3)
      Application.put_env(:red, :ipfs, orig_ipfs)
    end)

    :ok
  end

  describe "Web3State address validation and SIWE messages" do
    test "valid_eth_address?/1 accepts valid 40-hex EVM addresses and rejects invalid forms" do
      assert Web3State.valid_eth_address?("0xAbCdEf0123456789AbCdEf0123456789AbCdEf01")
      assert Web3State.valid_eth_address?(" 0x1111111111111111111111111111111111111111 ")

      refute Web3State.valid_eth_address?("0x1234")
      refute Web3State.valid_eth_address?("1111111111111111111111111111111111111111")
      refute Web3State.valid_eth_address?("0xZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZ")
      refute Web3State.valid_eth_address?(nil)
    end

    test "build_siwe_message/3 formats EIP-4361 style challenge including nonce and domain" do
      msg =
        Web3State.build_siwe_message("0x1111111111111111111111111111111111111111", "nonce-42",
          domain: "red.example",
          uri: "https://red.example"
        )

      assert msg =~ "red.example wants you to sign in with your Ethereum account:"
      assert msg =~ "0x1111111111111111111111111111111111111111"
      assert msg =~ "URI: https://red.example"
      assert msg =~ "Nonce: nonce-42"
    end

    test "verify_session/1 rejects malformed signatures, missing fields, and unconfigured verifiers" do
      assert {:error, :invalid_signature_format} =
               Web3State.verify_session(%{
                 address: "0x1111111111111111111111111111111111111111",
                 signature: "0x1234",
                 message: "hi",
                 nonce: "n1"
               })

      assert {:error, :unauthenticated} = Web3State.verify_session(nil)
      assert {:error, :unauthenticated} = Web3State.verify_session(%{})
    end

    test "verify_session/1 delegates to configured signature verifier module" do
      web3 = Application.get_env(:red, :web3, [])
      Application.put_env(:red, :web3, Keyword.put(web3, :signature_verifier, StubVerifier))

      valid_sig = "0x" <> String.duplicate("a", 130)

      assert {:ok,
              %{
                authenticated: true,
                address: "0x1111111111111111111111111111111111111111",
                method: :siwe
              }} =
               Web3State.verify_session(%{
                 address: "0x1111111111111111111111111111111111111111",
                 signature: valid_sig,
                 message: "sign in",
                 nonce: "n1"
               })

      assert {:error, :invalid_signature} =
               Web3State.verify_session(%{
                 address: "0x9999999999999999999999999999999999999999",
                 signature: valid_sig,
                 message: "sign in",
                 nonce: "n2"
               })
    end

    test "evaluate_gate/2 checks token balances against configured threshold" do
      assert {:ok, :authorized} =
               Web3State.evaluate_gate(%{tokens: %{"BUILD" => 5}}, %{
                 "required_token" => "BUILD",
                 "min_balance" => 3
               })

      assert {:error, :gate_locked} =
               Web3State.evaluate_gate(%{tokens: %{"BUILD" => 2}}, %{
                 "required_token" => "BUILD",
                 "min_balance" => 3
               })

      assert {:error, :gate_locked} = Web3State.evaluate_gate(%{}, %{"required_token" => "BUILD"})

      assert_raise FunctionClauseError, fn ->
        Web3State.evaluate_gate(nil, %{"required_token" => "BUILD"})
      end
    end
  end

  describe "Pipeline" do
    test "sanitizes top-level binary payload values and skips pinning when not requested" do
      action = %{
        type: "create_post",
        payload: %{"content" => "  hello world  ", "count" => 2},
        user_session: %{passkey_id: "pk_1", passkey_verified?: true}
      }

      assert {:ok, result} = Pipeline.run_pipeline(action)
      assert result.payload["content"] == "hello world"
      assert result.payload["count"] == 2
      assert result.verified_session.method == :passkey
    end

    test "halts pipeline when session verification or custom hook returns error" do
      assert {:error, :unauthenticated} =
               Pipeline.run_pipeline(%{type: "create_post", payload: %{}, user_session: %{}})

      custom_err = fn _action -> {:error, :policy_blocked} end

      assert {:error, :policy_blocked} =
               Pipeline.run_pipeline(%{payload: %{}},
                 hooks: [&Pipeline.sanitize_payload/1, custom_err]
               )
    end
  end

  describe "StorageBridge" do
    test "reports unconfigured status, computes deterministic sha256 digests, and formats gateway URLs" do
      Application.put_env(:red, :ipfs, provider: "unconfigured", api_url: nil, pinning_jwt: nil)

      assert %{configured?: false, provider: :unconfigured} = StorageBridge.status()

      assert StorageBridge.compute_sha256("red") ==
               Base.encode16(:crypto.hash(:sha256, "red"), case: :lower)

      assert StorageBridge.compute_cid(%{a: 1}) ==
               "sha256:" <>
                 Base.encode16(:crypto.hash(:sha256, Jason.encode!(%{a: 1})), case: :lower)

      assert StorageBridge.gateway_url_for("QmTestCid") == "https://ipfs.io/ipfs/QmTestCid"

      assert StorageBridge.gateway_url_for("sha256:abc") ==
               "https://ipfs.io/ipfs/sha256%3Aabc"

      assert_raise FunctionClauseError, fn -> StorageBridge.gateway_url_for(nil) end
    end

    test "pins content via local Kubo HTTP endpoint and surfaces non-200 errors" do
      port = start_http_stub(200, ~s({"Hash":"QmLoopbackCid123"}))
      Application.put_env(:red, :ipfs, provider: "kubo", api_url: "http://127.0.0.1:#{port}")

      assert %{configured?: true, provider: :kubo} = StorageBridge.status()

      assert {:ok, %{cid: "QmLoopbackCid123", provider: :kubo, pinned: true, size_bytes: 5}} =
               StorageBridge.pin_content("hello", filename: "hello.txt")

      err_port = start_http_stub(500, ~s({"error":"pin_failed"}))
      Application.put_env(:red, :ipfs, provider: "kubo", api_url: "http://127.0.0.1:#{err_port}")
      assert {:error, {:ipfs_http_error, 500}} = StorageBridge.pin_content("hello")
    end

    test "returns connection error when Kubo endpoint is unreachable" do
      {:ok, sock} = :gen_tcp.listen(0, [:binary, active: false, ip: {127, 0, 0, 1}])
      {:ok, closed_port} = :inet.port(sock)
      :gen_tcp.close(sock)

      Application.put_env(:red, :ipfs,
        provider: "kubo",
        api_url: "http://127.0.0.1:#{closed_port}"
      )

      assert {:error, {:ipfs_request_failed, _}} = StorageBridge.pin_content("hello")
    end
  end

  defp start_http_stub(status, body) do
    {:ok, listen} =
      :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(listen)

    {:ok, _pid} =
      Task.start(fn ->
        case :gen_tcp.accept(listen, 5_000) do
          {:ok, client} ->
            _ = :gen_tcp.recv(client, 0, 2_000)

            response =
              "HTTP/1.1 #{status} OK\r\nContent-Type: application/json\r\nContent-Length: #{byte_size(body)}\r\nConnection: close\r\n\r\n#{body}"

            :gen_tcp.send(client, response)
            :gen_tcp.close(client)

          _ ->
            :ok
        end

        :gen_tcp.close(listen)
      end)

    port
  end
end
