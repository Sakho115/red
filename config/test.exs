import Config

# Configure test database via DATABASE_URL (used in GitHub Actions CI) or PG* env vars.
repo_opts = [
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2
]

repo_config =
  if database_url = System.get_env("DATABASE_URL") do
    Keyword.put(repo_opts, :url, database_url)
  else
    repo_opts
    |> Keyword.put(:username, System.get_env("PGUSER") || "postgres")
    |> Keyword.put(:password, System.get_env("PGPASSWORD") || "postgres")
    |> Keyword.put(:hostname, System.get_env("PGHOST") || "localhost")
    |> Keyword.put(:port, String.to_integer(System.get_env("PGPORT") || "5432"))
    |> Keyword.put(:database, "red_test#{System.get_env("MIX_TEST_PARTITION")}")
  end

config :red, Red.Repo, repo_config

config :red, RedWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "L0lWfRiCDqcoFvHVMs8CzdP5nBbcnSB/SK+/byuAxyV5P7iQ8BUIIPjyIGy3fW4J",
  server: false

config :red, Red.Mailer, adapter: Swoosh.Adapters.Test
config :swoosh, :api_client, false

config :logger, level: :warning

config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  enable_expensive_runtime_checks: true

config :phoenix,
  sort_verified_routes_query_params: true

config :red, Oban, testing: :inline
config :red, Red.Accounts.Password, iterations: 1_000
