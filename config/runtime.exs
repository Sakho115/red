import Config

if System.get_env("PHX_SERVER") in ~w(true 1) do
  config :red, RedWeb.Endpoint, server: true
end

config :red, RedWeb.Endpoint, http: [port: String.to_integer(System.get_env("PORT", "4000"))]

# Optional integration config (gracefully disabled / honest :not_configured when unset)
config :red, :ipfs,
  provider: System.get_env("IPFS_PROVIDER") || "unconfigured",
  api_url: System.get_env("IPFS_API_URL"),
  pinning_jwt: System.get_env("IPFS_PINNING_JWT"),
  gateway_url: System.get_env("IPFS_GATEWAY_URL") || "https://ipfs.io/ipfs"

config :red, :github_oauth,
  client_id: System.get_env("GITHUB_CLIENT_ID"),
  client_secret: System.get_env("GITHUB_CLIENT_SECRET"),
  redirect_uri: System.get_env("GITHUB_REDIRECT_URI"),
  webhook_secret: System.get_env("GITHUB_WEBHOOK_SECRET")

config :red, :web3,
  siwe_domain: System.get_env("WEB3_SIWE_DOMAIN") || "localhost",
  siwe_uri: System.get_env("WEB3_SIWE_URI") || "http://localhost:4000",
  enable_keeper_finance: System.get_env("ENABLE_KEEPER_FINANCE") in ~w(true 1)

config :red, :mail,
  from_name: System.get_env("MAIL_FROM_NAME") || "Project Red",
  from_email: System.get_env("MAIL_FROM_EMAIL") || "noreply@example.com"

config :red, :uploads,
  max_file_size_bytes: String.to_integer(System.get_env("MAX_UPLOAD_SIZE_BYTES") || "10485760"),
  user_quota_bytes: String.to_integer(System.get_env("USER_STORAGE_QUOTA_BYTES") || "104857600")

config :red, :oracle_ai,
  provider: System.get_env("ORACLE_AI_PROVIDER") || "disabled",
  api_key: System.get_env("ORACLE_AI_API_KEY")

config :red, :vapid,
  public_key: System.get_env("VAPID_PUBLIC_KEY"),
  private_key: System.get_env("VAPID_PRIVATE_KEY"),
  subject: System.get_env("VAPID_SUBJECT") || "mailto:noreply@example.com"

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :red, Red.Repo,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    socket_options: maybe_ipv6

  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host =
    System.get_env("PHX_HOST") ||
      System.get_env("RENDER_EXTERNAL_HOSTNAME") ||
      "example.com"

  config :red, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :red, RedWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [ip: {0, 0, 0, 0, 0, 0, 0, 0}],
    secret_key_base: secret_key_base

  if mailgun_key = System.get_env("MAILGUN_API_KEY") do
    config :red, Red.Mailer,
      adapter: Swoosh.Adapters.Mailgun,
      api_key: mailgun_key,
      domain: System.get_env("MAILGUN_DOMAIN")
  end
end
