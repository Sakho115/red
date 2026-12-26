# Project Red — Render Free-Tier Staging Deployment Guide

This setup deploys **staging only** from the `project-red-expansion` branch (`render.yaml` is isolated from `main` and production).

> [!WARNING]
> **Free-tier staging limits:**
> - Render Free Web Services spin down after ~15 minutes of inactivity (first load after idle takes ~50 seconds).
> - Render Free PostgreSQL databases expire after 30 days.
> - Container local disk is **ephemeral** — uploaded files under `priv/vault_storage` and `priv/static/uploads` reset on every restart/redeploy. Do **not** store real user or confidential data here.
> - No software installation on your laptop is required.

## 1. Deploy in 3 Steps on Render

1. Open [https://dashboard.render.com/blueprints](https://dashboard.render.com/blueprints) and click **New Blueprint Instance**.
2. Connect your GitHub repo **`Sakho115/red`**, select branch **`project-red-expansion`**, and select **`render.yaml`** (it creates `project-red-staging` + `project-red-staging-db` on the Free plan).
3. When prompted for **`SECRET_KEY_BASE`**, paste a **64+ byte** secret (for example generated in your browser/terminal with `openssl rand -base64 48 | tr -d '\n'` — do not reuse Render's shorter `generateValue` default, because Phoenix requires ≥ 64 bytes).
4. Click **Apply**. Render will:
   - Build the Docker release image from [Dockerfile](../Dockerfile).
   - Start PostgreSQL 16 (`red_staging`) and inject `DATABASE_URL` automatically.
   - Run `/app/bin/server`, which executes `Red.Release.migrate()`, runs idempotent `Red.Release.seed()` (`SEED_STAGING=true`), and starts Phoenix on port `10000`.
   - Wait for `GET /health` to return HTTP `200` `{"status":"ok","app":"red"}`.
5. Once live, open the URL shown at the top of the `project-red-staging` service page (e.g. `https://project-red-staging.onrender.com/landing`). `PHX_HOST` falls back automatically to Render's `RENDER_EXTERNAL_HOSTNAME`.

## 2. Optional Environment Variables (Staging)

All core features work with only `DATABASE_URL` and `SECRET_KEY_BASE`. Optional keys (add only if testing external services):

| Variable | Default in Staging | Notes |
| --- | --- | --- |
| `PHX_HOST` | `RENDER_EXTERNAL_HOSTNAME` | Override only if attaching a custom staging domain |
| `WEB3_SIWE_DOMAIN` / `WEB3_SIWE_URI` | `localhost` / `http://localhost:4000` | Set to your staging hostname/URL if testing wallet SIWE |
| `MAILGUN_API_KEY` / `MAILGUN_DOMAIN` | Unset (disabled) | Required for real OTP / magic link / verification emails |
| `IPFS_PROVIDER`, `IPFS_API_URL`, `IPFS_PINNING_JWT` | `unconfigured` | Required for live Kubo/Pinata IPFS pinning |
| `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`, `GITHUB_REDIRECT_URI` | Unset | Required for live GitHub OAuth |
| `ORACLE_AI_PROVIDER`, `ORACLE_AI_API_KEY` | `disabled` | Rule-based content filter active when disabled |
| `ENABLE_KEEPER_FINANCE` | `false` | **Keep `false`** on staging |

## 3. Seeded Staging Test Accounts

When `SEED_STAGING=true`, [priv/repo/seeds.exs](../priv/repo/seeds.exs) creates these accounts idempotently (no crypto wallet required):

| Role | Email | Username | Password |
| --- | --- | --- | --- |
| Admin | `admin@red.dev` | `red_admin` | `Password123!` |
| Developer A | `alice@red.dev` | `alice_dev` | `Password123!` |
| Developer B | `bob@red.dev` | `bob_dev` | `Password123!` |

## 4. Keep Staging Separate From Production

- Never change `render.yaml`'s `branch:` to `main` for staging.
- Before any real production launch, create a separate paid PostgreSQL + container service (Fly.io, Render Starter+, or Gigalixir), rotate `SECRET_KEY_BASE`, set **`SEED_STAGING=false`**, and move uploads to durable object storage (S3) or a persistent volume.
