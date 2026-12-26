import Config

# Configure your database using environment variables with sensible local defaults.
config :red, Red.Repo,
  username: System.get_env("PGUSER") || "postgres",
  password: System.get_env("PGPASSWORD") || "postgres",
  hostname: System.get_env("PGHOST") || "localhost",
  port: String.to_integer(System.get_env("PGPORT") || "5432"),
  database: System.get_env("PGDATABASE") || "red_dev",
  stacktrace: true,
  show_sensitive_data_on_connection_error: true,
  pool_size: 10

bind_ip =
  case System.get_env("PHX_BIND_IP") do
    "0.0.0.0" -> {0, 0, 0, 0}
    _ -> {127, 0, 0, 1}
  end

config :red, RedWeb.Endpoint,
  http: [ip: bind_ip, port: String.to_integer(System.get_env("PORT") || "4000")],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base:
    System.get_env("DEV_SECRET_KEY_BASE") ||
      "PlDZuUO+lwZt6d5yYJOF5xGTcBYlX+LayakKJG+VN/404au6OS/B281IW9XZ779Z",
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:red, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:red, ~w(--watch)]}
  ],
  live_reload: [
    web_console_logger: true,
    patterns: [
      ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg|webmanifest)$",
      ~r"priv/gettext/.*\.po$",
      ~r"lib/red_web/router\.ex$",
      ~r"lib/red_web/(controllers|live|components)/.*\.(ex|heex)$"
    ]
  ]

config :red, dev_routes: true

config :logger, :default_formatter, format: "[$level] $message\n"

config :phoenix, :stacktrace_depth, 20
config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  debug_heex_annotations: true,
  debug_attributes: true,
  enable_expensive_runtime_checks: true

config :swoosh, :api_client, false
