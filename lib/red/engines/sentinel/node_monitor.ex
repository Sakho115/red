defmodule Red.Sentinel.NodeMonitor do
  @moduledoc """
  Storage node health monitoring for Sentinel.

  Performs live HTTP probes against configured IPFS endpoints using `Req`.
  Returns `:unconfigured` when no node URL is configured instead of fabricating
  latency metrics.
  """

  alias Red.Ghost.StorageBridge

  @doc """
  Audits configured IPFS storage endpoint health.
  """
  def audit_nodes do
    cfg = Application.get_env(:red, :ipfs, [])
    api_url = Keyword.get(cfg, :api_url)
    gateway_url = Keyword.get(cfg, :gateway_url)
    bridge_status = StorageBridge.status()

    primary =
      if is_binary(api_url) and api_url != "" do
        probe_endpoint("#{String.trim_trailing(api_url, "/")}/api/v0/version")
      else
        %{status: :unconfigured, latency_ms: nil, host: nil}
      end

    gateway =
      if is_binary(gateway_url) and gateway_url != "" do
        probe_endpoint(gateway_url)
      else
        %{status: :unconfigured, latency_ms: nil, host: nil}
      end

    overall =
      cond do
        not bridge_status.configured? -> :unconfigured
        primary.status == :online or gateway.status == :online -> :healthy
        true -> :degraded
      end

    %{
      status: overall,
      provider: bridge_status.provider,
      ipfs_primary: primary,
      ipfs_gateway: gateway,
      audited_at: DateTime.utc_now(:second)
    }
  end

  defp probe_endpoint(url) do
    started = System.monotonic_time(:millisecond)
    host = URI.parse(url).host

    case Req.get(url, receive_timeout: 3_000, retry: false) do
      {:ok, %Req.Response{status: status}} when status in 200..399 ->
        %{status: :online, latency_ms: System.monotonic_time(:millisecond) - started, host: host}

      {:ok, %Req.Response{status: status}} ->
        %{
          status: :degraded,
          http_status: status,
          latency_ms: System.monotonic_time(:millisecond) - started,
          host: host
        }

      {:error, _reason} ->
        %{status: :offline, latency_ms: nil, host: host}
    end
  end
end
