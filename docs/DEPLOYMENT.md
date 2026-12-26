# Project Red — Production Deployment Guide

## Recommended Hosting Architecture

Project Red is a **stateful Elixir/Phoenix 1.8 & LiveView 1.1 BEAM application** with:

- Persistent WebSocket connections (`/live` via `Bandit.PhoenixAdapter`)
- In-memory ETS rate limiting and DEFCON state (`Red.Application`, `Red.Zade.*`)
- Distributed pub/sub (`Phoenix.PubSub`) and online tracking (`RedWeb.Presence`)
- Persistent database-backed background job queues (`Oban` queues: `default: 10`, `mailers: 20`, `events: 50`)

> [!IMPORTANT]
> **Why Vercel cannot host the Project Red backend:** Vercel Functions are stateless serverless request handlers that terminate after HTTP responses and cannot maintain long-lived LiveView WebSocket sockets, persistent BEAM supervision trees, `Phoenix.Presence` ETS tables, or `Oban` queue workers. If Vercel is ever placed in front, it can only act as an optional static edge/reverse proxy—never as the runtime for Phoenix itself.

### Compatible Hosting Platforms

Deploy Project Red as a container or Mix release on a persistent runtime paired with managed **PostgreSQL 16+**:

- **Fly.io** (supports native BEAM clustering via `DNS_CLUSTER_QUERY`, persistent volumes, and WebSockets)
- **Render** (Docker Web Service + managed PostgreSQL)
- **Gigalixir** (native Elixir buildpacks + PostgreSQL)
- **Self-hosted Docker / Kubernetes** (with sticky WebSocket routing when running multiple nodes)

---

## Required Services

1. **Application runtime:** Elixir `1.17.3+`, Erlang/OTP `27+` (container image `elixir:1.17.3-otp-27` or Mix release)
2. **Primary database:** **PostgreSQL 16+** (`Red.Repo` uses Ecto SQL with `ULID` primary keys)
3. **Optional integrations** (feature-gated cleanly; core social/collaboration works without them):
   - **Transactional email:** Mailgun (`MAILGUN_API_KEY`, `MAILGUN_DOMAIN`) or SMTP via `Swoosh`
   - **IPFS pinning:** Kubo RPC (`IPFS_PROVIDER=kubo`) or Pinata (`IPFS_PROVIDER=pinata`)
   - **GitHub repository sync:** GitHub OAuth app (`GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`, `GITHUB_REDIRECT_URI`)
   - **Web3 signature verifier:** Configured module under `:red, :web3, :signature_verifier` plus `WEB3_SIWE_DOMAIN` / `WEB3_SIWE_URI`
   - **AI moderation/ranking:** Configured under `ORACLE_AI_PROVIDER` / `ORACLE_AI_API_KEY` (disabled by default)
   - **Web Push notifications:** `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, `VAPID_SUBJECT`
   - **Financial/Escrow engine (`Red.Keeper`):** Keep `ENABLE_KEEPER_FINANCE=false` until licensed custody/escrow providers and audits are completed

---

## Environment Variables & Secrets Management

Copy `.env.example` as a reference and inject secrets strictly through your hosting provider's secret manager (never commit `.env` or secrets to Git):

| Variable | Required | Default / Purpose |
| --- | --- | --- |
| `SECRET_KEY_BASE` | Yes (prod) | Generate with `mix phx.gen.secret` (64+ bytes) |
| `DATABASE_URL` | Yes (prod) | PostgreSQL URL (`postgres://user:pass@host:5432/red_prod`) |
| `PHX_SERVER` | Yes (prod) | Set to `true` so `RedWeb.Endpoint` starts HTTP server |
| `PHX_HOST` | Yes (prod) | Public domain (e.g., `red.example.com`) for URL generation & origin checks |
| `PORT` | Yes | HTTP listen port (default `4000`) |
| `POOL_SIZE` | Recommended | Ecto pool size (default `10`) |
| `ECTO_IPV6` | Optional | Set `true` on IPv6 private networks (e.g., Fly `.internal`) |
| `DNS_CLUSTER_QUERY` | Multi-node | DNS A/AAAA record for BEAM `DNSCluster` discovery |
| `MAIL_FROM_NAME` / `MAIL_FROM_EMAIL` | Recommended | Sender identity for verification, magic links, and resets |
| `MAILGUN_API_KEY` / `MAILGUN_DOMAIN` | Optional | Activates `Swoosh.Adapters.Mailgun` in `config/runtime.exs` |
| `IPFS_PROVIDER`, `IPFS_API_URL`, `IPFS_PINNING_JWT`, `IPFS_GATEWAY_URL` | Optional | Real IPFS pinning (`unconfigured` by default) |
| `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`, `GITHUB_REDIRECT_URI`, `GITHUB_WEBHOOK_SECRET` | Optional | Server-side OAuth & repository activity sync |
| `WEB3_SIWE_DOMAIN`, `WEB3_SIWE_URI` | Optional | Sign-In With Ethereum domain binding |
| `ENABLE_KEEPER_FINANCE` | Security gate | Must remain `false` unless financial providers are audited |
| `ORACLE_AI_PROVIDER`, `ORACLE_AI_API_KEY` | Optional | External AI inference (`disabled` by default) |
| `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, `VAPID_SUBJECT` | Optional | PWA Web Push keys |
| `MAX_UPLOAD_SIZE_BYTES`, `USER_STORAGE_QUOTA_BYTES` | Optional | Upload limits (`10485760` and `104857600` bytes by default) |

---

## Asset Compilation & Database Migrations

```bash
# Build production static assets and digest manifest
MIX_ENV=prod mix deps.get --only prod
MIX_ENV=prod mix assets.deploy
MIX_ENV=prod mix compile --warnings-as-errors

# Option A: Mix release build & migration helper (Red.Release)
MIX_ENV=prod mix release
_build/prod/rel/red/bin/red eval "Red.Release.migrate()"
_build/prod/rel/red/bin/red start

# Option B: Direct Mix command on container startup
MIX_ENV=prod mix ecto.migrate
MIX_ENV=prod mix phx.server
```

---

## Health Checks, WebSockets, Storage & Operations

- **Health Check:** Configure load-balancer / orchestrator probes against `GET /health` (returns HTTP `200` JSON `{"status":"ok","app":"red"}`).
- **WebSockets & HTTPS:** Terminate TLS at your reverse proxy/platform edge (`force_ssl` in `config/prod.exs` + proxy `X-Forwarded-*` headers) and ensure WebSocket upgrade requests (`Connection: Upgrade`, `Upgrade: websocket`) pass through cleanly for `/live`.
- **File Uploads (`Red.Vault`):** Local uploads persist under `priv/static/uploads/vault`. Mount a durable persistent volume at `/app/priv/static/uploads` on single-node deployments, or back storage with S3/object storage + optional public IPFS pinning before scaling horizontally across ephemeral containers.
- **Background Workers (`Oban`):** Supervised inside `Red.Application` (`queues: [default: 10, mailers: 20, events: 50]`) — requires PostgreSQL connectivity and monitors queued/failed jobs in `/admin`.
- **Logging & Telemetry:** Structured Phoenix/Telemetry metrics are collected via `RedWeb.Telemetry` and `Red.Zade.TelemetryAggregator`. Persist structured logs with log retention on your platform aggregator (`request_id` metadata is enabled in `config/config.exs`).
- **Backups:** Schedule automated daily PostgreSQL logical backups (`pg_dump --format=custom`) and point-in-time recovery (PITR) WAL archiving before production launch, plus regular snapshot backups of the Vault upload volume.
- **Rollback Procedure:**
  1. Take a pre-deploy PostgreSQL snapshot before running `Red.Release.migrate/0`.
  2. To roll back a schema migration on a release node, run `_build/prod/rel/red/bin/red eval "Red.Release.rollback(Red.Repo, TARGET_VERSION)"`.
  3. Redeploy the previous immutable container/release digest (`fly releases rollback` or container tag revert) and verify `GET /health` returns HTTP `200`.
