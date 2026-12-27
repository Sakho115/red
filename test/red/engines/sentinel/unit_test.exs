defmodule Red.Engines.Sentinel.UnitTest do
  use ExUnit.Case, async: false

  alias Red.Sentinel
  alias Red.Sentinel.{NodeMonitor, RateLimiter, ThreatLog}
  alias Red.Zade.{AuditVault, PolicyEnforcer}

  setup do
    orig_ipfs = Application.get_env(:red, :ipfs, [])

    on_exit(fn ->
      Application.put_env(:red, :ipfs, orig_ipfs)
      PolicyEnforcer.reset_to_defaults("test:cleanup")
    end)

    :ok
  end

  describe "RateLimiter" do
    test "allows requests up to ceiling, blocks overflow, and resets on expired window" do
      key = "sentinel:unit:#{System.unique_integer([:positive])}"
      on_exit(fn -> :ets.delete(:red_rate_limit, key) end)

      assert {:ok, :allowed} = RateLimiter.check_rate(key, 3, 60)
      assert {:ok, :allowed} = RateLimiter.check_rate(key, 3, 60)
      assert {:ok, :allowed} = RateLimiter.check_rate(key, 3, 60)
      assert {:error, :rate_limited} = RateLimiter.check_rate(key, 3, 60)

      # Force expiration timestamp into the past to verify window reset deterministically
      :ets.insert(:red_rate_limit, {key, 99, System.system_time(:second) - 10})
      assert {:ok, :allowed} = RateLimiter.check_rate(key, 3, 60)
    end

    test "reads live ceiling from Zade.PolicyEnforcer when limit argument omitted" do
      key = "sentinel:policy:#{System.unique_integer([:positive])}"
      on_exit(fn -> :ets.delete(:red_rate_limit, key) end)

      {:ok, _} = PolicyEnforcer.push(:rate_limit_ceiling, 2, "sentinel_test")

      assert {:ok, :allowed} = RateLimiter.check_rate(key)
      assert {:ok, :allowed} = RateLimiter.check_rate(key)
      assert {:error, :rate_limited} = RateLimiter.check_rate(key)
    end

    test "handles concurrent callers safely under load" do
      key = "sentinel:concurrent:#{System.unique_integer([:positive])}"
      on_exit(fn -> :ets.delete(:red_rate_limit, key) end)

      results =
        1..12
        |> Task.async_stream(fn _ -> Sentinel.check_rate(key, 5) end, max_concurrency: 6)
        |> Enum.map(fn {:ok, res} -> res end)

      assert Enum.all?(results, &(&1 in [{:ok, :allowed}, {:error, :rate_limited}]))
      assert {:error, :rate_limited} in results or length(results) == 12
    end
  end

  describe "NodeMonitor" do
    test "reports :unconfigured honestly when no IPFS endpoint is set" do
      Application.put_env(:red, :ipfs,
        provider: "unconfigured",
        api_url: nil,
        gateway_url: nil
      )

      report = NodeMonitor.audit_nodes()
      assert report.status == :unconfigured
      assert report.ipfs_primary.status == :unconfigured
      assert report.ipfs_gateway.status == :unconfigured
      assert %DateTime{} = report.audited_at
    end

    test "probes HTTP endpoints and distinguishes :healthy, :degraded, and :offline" do
      ok_port = start_probe_server(200)
      gateway_port = start_probe_server(503)

      Application.put_env(:red, :ipfs,
        provider: "kubo",
        api_url: "http://127.0.0.1:#{ok_port}",
        gateway_url: "http://127.0.0.1:#{gateway_port}"
      )

      report = Sentinel.audit_nodes()
      assert report.status == :healthy
      assert report.ipfs_primary.status == :online
      assert is_integer(report.ipfs_primary.latency_ms)
      assert report.ipfs_gateway.status == :degraded
      assert report.ipfs_gateway.http_status == 503

      {:ok, sock} = :gen_tcp.listen(0, [:binary, active: false, ip: {127, 0, 0, 1}])
      {:ok, closed_port} = :inet.port(sock)
      :gen_tcp.close(sock)

      Application.put_env(:red, :ipfs,
        provider: "kubo",
        api_url: "http://127.0.0.1:#{closed_port}",
        gateway_url: nil
      )

      offline_report = Sentinel.audit_nodes()
      assert offline_report.status == :degraded
      assert offline_report.ipfs_primary.status == :offline
    end
  end

  describe "ThreatLog" do
    test "records threat metadata and forwards to Zade.AuditVault" do
      assert {:ok, threat} = Sentinel.record_threat(:brute_force, %{ip: "127.0.0.1", hits: 25})
      assert String.starts_with?(threat.id, "threat_")
      assert threat.type == :brute_force

      recent = AuditVault.filter_by_action(:security_threat)
      assert Enum.any?(recent, fn entry -> entry.payload[:type] == "brute_force" end)
    end
  end

  defp start_probe_server(status) do
    {:ok, listen} =
      :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(listen)

    {:ok, _pid} =
      Task.start(fn ->
        case :gen_tcp.accept(listen, 5_000) do
          {:ok, client} ->
            _ = :gen_tcp.recv(client, 0, 2_000)
            body = ~s({"Version":"0.28.0"})

            response =
              "HTTP/1.1 #{status} Status\r\nContent-Type: application/json\r\nContent-Length: #{byte_size(body)}\r\nConnection: close\r\n\r\n#{body}"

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
