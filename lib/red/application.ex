defmodule Red.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    :ets.new(:red_rate_limit, [
      :set,
      :public,
      :named_table,
      read_concurrency: true,
      write_concurrency: true
    ])

    children = [
      # --- Infrastructure Layer ---
      RedWeb.Telemetry,
      Red.Repo,
      {Red.Accounts.UserTokenCleaner, interval_minutes: 10},
      {DNSCluster, query: Application.get_env(:red, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Red.PubSub},
      RedWeb.Presence,
      Red.Cache,

      # --- Virtual Engine Fleet (Data Plane) ---
      Red.Engines.Supervisor,

      # --- Zade Control Plane ---
      Red.Zade.AuditVault,
      Red.Zade.PolicyEnforcer,
      Red.Zade.DefconController,
      Red.Zade.TelemetryAggregator,
      Red.Zade.HealingCore,
      Red.Zade.Worker,

      # --- Application Layer ---
      {Oban, Application.fetch_env!(:red, Oban)},
      RedWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: Red.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    RedWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
