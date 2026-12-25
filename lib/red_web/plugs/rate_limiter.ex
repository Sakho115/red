defmodule RedWeb.Plugs.RateLimiter do
  @moduledoc """
  Rate-limiting plug protecting authentication endpoints from brute-force attempts.
  Reads live ceilings from `Red.Zade.PolicyEnforcer` when running.
  """
  import Plug.Conn
  import Phoenix.Controller, only: [put_flash: 3, redirect: 2]
  alias Red.Accounts

  @auth_paths ["/sign-in", "/sign-up", "/auth/wallet/verify", "/auth/magic"]
  @default_limit 20
  @window_ms 15 * 60 * 1000

  def init(opts), do: opts

  def call(conn, _opts) do
    if rate_limited_request?(conn) do
      ip = conn.remote_ip |> Tuple.to_list() |> Enum.join(".")
      limit = current_limit()

      case Accounts.check_rate_limit("auth_ip:#{ip}", limit, @window_ms) do
        {:ok, _count} ->
          conn

        {:error, :rate_limited} ->
          Red.Sentinel.record_threat(:auth_rate_limit, %{ip: ip, path: conn.request_path})

          conn
          |> put_flash(:error, "Too many attempts. Please wait a few minutes and try again.")
          |> redirect(to: "/sign-in")
          |> halt()
      end
    else
      conn
    end
  end

  defp rate_limited_request?(conn) do
    conn.method == "POST" and
      Enum.any?(@auth_paths, &String.starts_with?(conn.request_path, &1))
  end

  defp current_limit do
    if Process.whereis(Red.Zade.PolicyEnforcer) do
      Red.Zade.PolicyEnforcer.get(:auth_rate_limit_per_15m) || @default_limit
    else
      @default_limit
    end
  end
end
