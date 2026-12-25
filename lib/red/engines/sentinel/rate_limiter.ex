defmodule Red.Sentinel.RateLimiter do
  @moduledoc """
  Adaptive rate limiting engine for Sentinel using ETS fixed-window counters.
  Reads live ceilings from `Red.Zade.PolicyEnforcer` when not explicitly passed.
  Logs and fails closed on unexpected ETS errors.
  """
  require Logger

  @table :red_rate_limit

  @doc """
  Checks rate limit for a key (user, wallet, or IP) within a window (default 60s).
  """
  def check_rate(key, max_requests \\ nil, window_seconds \\ 60) when is_binary(key) do
    limit = max_requests || default_limit()
    now = System.system_time(:second)

    case :ets.lookup(@table, key) do
      [{^key, count, expires_at}] when now <= expires_at ->
        if count >= limit do
          {:error, :rate_limited}
        else
          :ets.insert(@table, {key, count + 1, expires_at})
          {:ok, :allowed}
        end

      _ ->
        :ets.insert(@table, {key, 1, now + window_seconds})
        {:ok, :allowed}
    end
  rescue
    error ->
      Logger.error("[Sentinel.RateLimiter] ETS error for #{key}: #{Exception.message(error)}")
      {:error, :rate_limiter_unavailable}
  end

  defp default_limit do
    if Process.whereis(Red.Zade.PolicyEnforcer) do
      Red.Zade.PolicyEnforcer.get(:rate_limit_ceiling) || 100
    else
      100
    end
  end
end
