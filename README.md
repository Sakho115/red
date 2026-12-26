# Project Red

Project Red is a mainstream social media and engineering collaboration platform built with **Elixir, Phoenix 1.8, LiveView 1.1, PostgreSQL, Tailwind CSS v4, Oban, Phoenix PubSub/Presence, WebAuthn/Passkeys, and optional Web3/IPFS integrations**.

No crypto wallet or blockchain knowledge is required to use Project Red.

## Documentation
- [Static Audit Report](docs/AUDIT.md)
- [Implementation Plan](docs/IMPLEMENTATION_PLAN.md)
- [Progress Log](docs/PROGRESS.md)
- [Production Deployment Guide](docs/DEPLOYMENT.md)
- [Cloud DevContainer & Browser Testing Guide](docs/BROWSER_TESTING.md)
- [Environment Variables Example](.env.example)

## Architecture
All active code is consolidated under `lib/red/` and `lib/red_web/`:
- **Core contexts:** `Accounts`, `Social` (`Timeline`, `Discussions`), `Communities`, `Messaging`, `Projects`, `Vault`, `Events`, `Marketplace`, `Notifications`, `Search`, `Integrations`, `Workers`, `Shared`.
- **Virtual engines (`lib/red/engines/`):**
  - `Red.Zade` — control plane, DEFCON, policy enforcement, audit vault, supervised healing.
  - `Red.Ghost` — Web3 challenge/signature verification boundary and `Req`-based IPFS pinning adapter (returns `:ipfs_not_configured` honestly when unset).
  - `Red.Keeper` — financial/tipping/escrow interfaces (disabled by default via `ENABLE_KEEPER_FINANCE=false`).
  - `Red.Oracle` — transparent contribution-based reputation, explainable feed ranking, and rule-based content safety filter.
  - `Red.Sentinel` — adaptive ETS rate limiting, DB session revocation, live IPFS node probes, threat logging.
  - `Red.Frontman` — validated server-driven UI (SDUI) schema compiler with strict input/token sanitization.

## Running Locally (requires Elixir 1.17+, Erlang/OTP 27+, PostgreSQL 16+)
```bash
cp .env.example .env
mix setup
mix phx.server
```
Visit `http://localhost:4000/landing` (public) or `http://localhost:4000` (authenticated).

## CI Verification
Every push and pull request runs [.github/workflows/elixir.yml](.github/workflows/elixir.yml) with PostgreSQL 16:
```bash
mix deps.get
mix format --check-formatted
mix compile --warnings-as-errors
mix assets.setup
mix assets.build
mix ecto.create --quiet
mix ecto.migrate --quiet
mix test --trace
mix deps.unlock --check-unused
```

## Notes
- Normal social interactions and messages are stored in PostgreSQL. Messages are **not** end-to-end encrypted unless an audited E2EE protocol is later added.
- IPFS content addressing does not by itself prove legal copyright.
- Private files are never publicly pinned to IPFS.
- `Keeper` financial operations remain disabled by default until provider, audit, and legal reviews are complete.
