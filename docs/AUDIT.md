# Project Red — Phase 1 Architecture & Feature Audit

> **Status:** Complete (static inspection) — **Runtime tests blocked:** `elixir`, `erl`, `mix`, and `postgres`/`psql` are not installed in this environment, and `deps/` + `_build/` are absent. No code was modified prior to this audit.
>
> **Last historical test output:** [final_test_output.txt](../final_test_output.txt) (pre-migration snapshot) recorded `169 tests, 4 failures`.

---

## 1. Environment & Build Blockers

| Check | Result | Impact |
| --- | --- | --- |
| `elixir` / `erl` / `mix` | Not installed (absent from `PATH`, `/usr/bin`, `/usr/local/bin`, `/opt`, `~/.asdf`, `~/.mise`, `~/.elixir-install`) | Cannot run `mix compile`, `mix format`, `mix ecto.migrate`, or `mix test` |
| `postgres` / `psql` | Not installed | Cannot run database migrations or integration tests |
| `deps/` and `_build/` | Absent in repo root | Dependencies from `mix.lock` are not fetched locally |
| `node` / `npm` | Node `v20.20.2` available via nvm | JS inspection only; Phoenix asset build still runs via `mix assets.build` |

---

## 2. Broken Compilation & Boot State (Partial `EngHub` → `Red` Migration)

The repository currently has unstaged changes from an incomplete rename of `:eng_hub` / `EngHub` / `EngHubWeb` to `:red` / `Red` / `RedWeb`. As a result, **`Red.Application` cannot compile or boot**:

1. **Missing modules referenced by [lib/red/application.ex](../lib/red/application.ex):**
   - `RedWeb.Telemetry` (only `EngHubWeb.Telemetry` exists)
   - `Red.UserTokenCleaner` (only `EngHub.UserTokenCleaner` exists)
   - `RedWeb.Presence` (only `EngHubWeb.Presence` exists)
   - `Red.Cache` (only `EngHub.Cache` exists)
   - `RedWeb.Endpoint` (only `EngHubWeb.Endpoint` exists)
2. **Missing modules referenced by [lib/red_web/router.ex](../lib/red_web/router.ex):**
   - `RedWeb.Layouts`, `RedWeb.UserAuth`, `RedWeb.Plugs.RateLimiter`, `RedWeb.PageController`, `RedWeb.AuthenticationLive`, `RedWeb.SessionController`, `RedWeb.MagicLinkController`, `RedWeb.AppLive.Index`, `RedWeb.Telemetry`.
3. **Broken Ecto association in [lib/red/frontman/schema.ex](../lib/red/frontman/schema.ex):**
   - `Red.Frontman.Layout` declares `belongs_to :user, Red.Identity.User` (does not exist; user schema is `EngHub.Identity.User`).
   - Defines two modules (`Red.Frontman.Layout` and `Red.Frontman.Widget`) in one file (against `AGENTS.md` guideline).
   - References `:custom_css` and `:code_template` columns that **do not exist** in [20260815223000_create_frontman_layouts.exs](../priv/repo/migrations/20260815223000_create_frontman_layouts.exs).
   - Migration uses `type: :binary_id` for `user_id` FK while `users.id` is `Ecto.ULID` (needs schema/type alignment check during migration).
4. **Configuration split across `:red` and `:eng_hub`:**
   - [config/config.exs](../config/config.exs): migrated to `:red`, `Red.Repo`, `RedWeb.Endpoint`, `Red.Mailer`, `Oban`.
   - [config/dev.exs](../config/dev.exs): `:red` for Repo/Endpoint, **still `:eng_hub`** for `live_reload` and `dev_routes: true`.
   - [config/test.exs](../config/test.exs): migrated to `:red`.
   - [config/prod.exs](../config/prod.exs): **still `:eng_hub` / `EngHubWeb.Endpoint`**.
   - [config/runtime.exs](../config/runtime.exs): **still `:eng_hub` / `EngHub.Repo` / `EngHubWeb.Endpoint` / `EngHub.Mailer`**.
   - [lib/eng_hub_web/endpoint.ex](../lib/eng_hub_web/endpoint.ex): still uses `otp_app: :eng_hub`, `key: "_eng_hub_key"`, `from: :eng_hub`.
   - [assets/css/app.css](../assets/css/app.css): `@source "../../lib/eng_hub_web";`
   - [assets/js/app.js](../assets/js/app.js): `import { hooks as colocatedHooks } from "phoenix-colocated/eng_hub"`
5. **Test harness mismatch:**
   - [test/support/conn_case.ex](../test/support/conn_case.ex) and [test/support/data_case.ex](../test/support/data_case.ex) were renamed to `RedWeb.ConnCase` and `Red.DataCase` (while still calling `EngHub.Identity` / `EngHub.IdentityFixtures`), whereas all `test/eng_hub*` files still expect `EngHub.DataCase` / `EngHubWeb.ConnCase`.
6. **Runtime bugs in existing `EngHub` code:**
   - [lib/eng_hub_web/live/app_live/index.html.heex](../lib/eng_hub_web/live/app_live/index.html.heex): line 10 compares `@current_view_type == :project` instead of `:projects`; line 31 evaluates `@active_channel.id || 'dm'` (crashes on DMs when `@active_channel` is `nil`, and uses charlist `'dm'`).
   - [lib/eng_hub_web/controllers/page_html/home.html.heex](../lib/eng_hub_web/controllers/page_html/home.html.heex): links to `~p"/servers"` which is not defined in either router.
   - [lib/eng_hub/timeline/post.ex](../lib/eng_hub/timeline/post.ex): requires `:code_snippet` and `:github_url` on every post, preventing plain text/image/poll posts.
   - [lib/eng_hub_web/user_auth.ex](../lib/eng_hub_web/user_auth.ex): `log_out_user/1` calls `delete_all_user_sessions(conn.assigns.current_user.id)` — revokes all devices instead of only the current token, and crashes if `current_user` is `nil` while a cookie exists.
   - [lib/red/zade/healing_core.ex](../lib/red/zade/healing_core.ex): calls `worker_mod.start_link([])` directly inside the `HealingCore` GenServer instead of restarting under an OTP Supervisor.
   - [lib/eng_hub_web/plugs/rate_limiter.ex](../lib/eng_hub_web/plugs/rate_limiter.ex): applies a 5-req/15-min IP cap to **every** `POST` request and reads `:eng_hub_rate_limit` (whereas `Red.Application` creates `:red_rate_limit`).
   - [assets/js/service_worker.js](../assets/js/service_worker.js): caches `'/'` (authenticated HTML!) and broken paths `/assets/app.js` and `/assets/app.css` (actual output is `/assets/js/app.js` and `/assets/css/app.css`).

---

## 3. Duplicated Modules (`EngHub` vs `Red`)

| Area | `EngHub` Module(s) | `Red` Module(s) | Notes |
| --- | --- | --- | --- |
| OTP App / Entry | `lib/eng_hub.ex`, `lib/eng_hub/application.ex`, `lib/eng_hub/repo.ex` | `lib/red.ex`, `lib/red/application.ex`, `lib/red/repo.ex` | Both define Application/Repo |
| Web Entry / Router | `lib/eng_hub_web.ex`, `lib/eng_hub_web/router.ex` | `lib/red_web.ex`, `lib/red_web/router.ex` | Identical route paths |
| Frontman Context | `lib/eng_hub/frontman.ex` + `frontman/{cache,compiler,registry,schema}.ex` | `lib/red/frontman.ex` + `frontman/{cache,code_editor,compiler,registry,schema}.ex` | `Red` has `CodeEditor` & extra update fns |
| Frontman Web | `lib/eng_hub_web/live/frontman_live.ex`, `components/frontman/*` | `lib/red_web/live/frontman_live.ex`, `components/frontman/*` | `RedWeb` version bypasses `use RedWeb, :live_view` and `<Layouts.app>` |
| Email Worker | `lib/eng_hub/workers/email_worker.ex` AND `lib/eng_hub/notifications/email_worker.ex` | None | Duplicate worker names/responsibilities inside `EngHub` itself |
| Tests | `test/eng_hub/frontman_test.exs`, `test/eng_hub_web/live/frontman_live_test.exs` | `test/red/frontman_test.exs`, `test/red_web/live/frontman_live_test.exs`, `test/red/frontman/code_editor_test.exs` | Duplicated coverage |

---

## 4. Feature Status Matrix

### Fully Implemented (Core Backend / Working Foundations)
- **Communities schema & context** ([lib/eng_hub/communities.ex](../lib/eng_hub/communities.ex)): servers, categories, channels, roles, bitwise permissions ([permissions.ex](../lib/eng_hub/communities/permissions.ex)), channel overrides, server members, invites, DM channel creation/listing, reordering.
- **Messaging context** ([lib/eng_hub/messaging.ex](../lib/eng_hub/messaging.ex)): channels, messages, replies (`parent_id`), edits (`edited_at`), emoji reactions (`toggle_reaction/3`), PubSub subscription.
- **Channel chat LiveView** ([lib/eng_hub_web/live/channel_live/chat.ex](../lib/eng_hub_web/live/channel_live/chat.ex)): LiveView streams, day separators, message grouping, typing PubSub subscription (needs design system polish & migration to `Red`).
- **Discussions context** ([lib/eng_hub/discussions.ex](../lib/eng_hub/discussions.ex)): Q&A threads, comments, `mark_as_solution/1`, PubSub.
- **Projects & RBAC contexts** ([lib/eng_hub/projects.ex](../lib/eng_hub/projects.ex), [rbac.ex](../lib/eng_hub/projects/rbac.ex)): basic CRUD + owner/member role hierarchy (missing expanded statuses, milestones, tasks, build logs, recruitment, bookmarks, followers).
- **Social context** ([lib/eng_hub/social.ex](../lib/eng_hub/social.ex)): follows, friend requests, mutual friends (missing block/mute, endorsements, reporting).
- **Notifications context** ([lib/eng_hub/notifications.ex](../lib/eng_hub/notifications.ex)): DB notifications, unread count, mark read/all read, PubSub (UI is placeholder).
- **Settings context** ([lib/eng_hub/settings.ex](../lib/eng_hub/settings.ex)): JSONB settings getters/setters on users & servers (UI is placeholder).
- **Identity & Passwordless Auth** ([lib/eng_hub/identity.ex](../lib/eng_hub/identity.ex), [authentication_live.ex](../lib/eng_hub_web/live/authentication_live.ex), [registration_live.ex](../lib/eng_hub_web/live/registration_live.ex)): OTP, Magic Link, WebAuthn Passkeys via `webauthn_components`, `UserTokenCleaner`, session tokens with device metadata.

### Partially Implemented
- **Timeline / Feed** ([lib/eng_hub/timeline.ex](../lib/eng_hub/timeline.ex)): basic `Post` and `Activity` CRUD + follow feed + search, but `Post` requires `code_snippet` & `github_url`; missing feed tabs, cursor pagination, likes, comments, reposts, bookmarks, polls, drafts, scheduling, alt text, content warnings, reporting.
- **App Shell** ([lib/eng_hub_web/live/app_live/index.ex](../lib/eng_hub_web/live/app_live/index.ex)): routes exist, but `load_threads/1`, `load_projects/1`, `setup_dm_context/2` are stubs; `HomeComponents.Dashboard`, `dynamic_panel`, `dynamic_modal`, `settings_overlay`, and `ChatDrawer` are placeholders/mocked.
- **Developer Profiles** ([lib/eng_hub_web/live/profile_live/show.ex](../lib/eng_hub_web/live/profile_live/show.ex)): basic card only; missing route in router, tabs, follow/DM/block actions, skills, achievements, GitHub activity, privacy controls. Also uses external `ui-avatars.com`.
- **Vault** ([lib/eng_hub/vault.ex](../lib/eng_hub/vault.ex)): DB metadata CRUD + `FileVersion` + `cid` field, but no actual upload pipeline, quota enforcement, MIME/extension validation, permissions, or real IPFS integration.
- **Search** ([lib/eng_hub/search.ex](../lib/eng_hub/search.ex)): server-scoped message/post/thread search only; missing global search, users/projects/communities/hashtags/events/files, suggestions, recent searches, filters.
- **Events & Marketplace** ([lib/eng_hub/events.ex](../lib/eng_hub/events.ex), [lib/eng_hub/marketplace.ex](../lib/eng_hub/marketplace.ex)): minimal schemas/CRUD only; no UI routes, registrations, reminders, or developer resource categories.
- **Zade Control Plane** ([lib/red/zade.ex](../lib/red/zade.ex)): working in-memory `Agent`/`GenServer` modules (`Commander`, `DefconController`, `PolicyEnforcer`, `TelemetryAggregator`, `AuditVault`, `HealingCore`), but not persisted to PostgreSQL, no protected admin UI, and `HealingCore` restarts workers directly instead of via a Supervisor.
- **Oracle** ([lib/red/oracle.ex](../lib/red/oracle.ex)): basic pure functions; `Reputation` weights `token_balance` / `wallet_age_days` instead of contributions, `FeedRanker` lacks recency/preferences/explanations, `ContentFilter` checks 3 hardcoded domains + ALL-CAPS heuristic.
- **Sentinel** ([lib/red/sentinel.ex](../lib/red/sentinel.ex)): ETS rate limiter exists (swallows exceptions as `:allowed`); `SessionVault` only publishes PubSub without deleting DB tokens; `ThreatLog` only logs warnings without persistence; `NodeMonitor` returns hardcoded fake metrics.
- **Frontman SDUI** ([lib/red/frontman.ex](../lib/red/frontman.ex)): compiler, ETS cache, widget registry exist, but widgets render hardcoded mock data (`@alex.red`, `0x4a...8f9e`), and `CodeEditor` sanitization is inadequate.
- **Landing Page** ([home.html.heex](../lib/eng_hub_web/controllers/page_html/home.html.heex)): EngHub-branded, dark neon glassmorphism, broken `/servers` link, missing required sections (social, dev collaboration, communities, IPFS ownership, reputation, privacy/security, FAQ, footer).
- **CI** ([.github/workflows/elixir.yml](../.github/workflows/elixir.yml)): missing PostgreSQL service, `mix format --check-formatted`, `mix compile --warnings-as-errors`.

### Mock / Simulated / Placeholder (Must NOT Be Presented as Real)
- **`Red.Ghost.StorageBridge`** ([storage_bridge.ex](../lib/red/ghost/storage_bridge.ex)): computes `"Qm" <> sha256_hex` (not a valid CIDv0/CIDv1) and returns `pinned: true` without contacting any IPFS daemon or pinning service.
- **`Red.Ghost.Web3State`** ([web3_state.ex](../lib/red/ghost/web3_state.ex)): accepts any `"0x"` 42-char string without cryptographic signature verification or single-use nonce validation; accepts any binary `passkey_id`.
- **`Red.Keeper.*`** (`Wallet`, `Escrow`, `GasSponsor`, `Monetization`): all fabricate `"0xkeeper_..."` / `"0xop_..."` / `:settled` / `:released` maps in memory. Must remain **disabled / unexposed** until audited legal, security, and provider requirements are met.
- **`Red.Sentinel.NodeMonitor`**: returns hardcoded online status and latencies (`ipfs.red.network`, `42ms`).
- **`EngHub.Integrations.Git`** ([git.ex](../lib/eng_hub/integrations/git.ex)): falls back to hardcoded mock commit (`abc1234`, author `sakho115`) on API failure.
- **`EngHub.Vault.ThumbnailWorker`** ([thumbnail_worker.ex](../lib/eng_hub/vault/thumbnail_worker.ex)): calls `IO.inspect` and returns `:ok`.
- **`EngHubWeb.Live.MiscScaffolding`** ([misc_scaffolding.ex](../lib/eng_hub_web/live/misc_scaffolding.ex)) & **`DiscoveryLive`** ([discovery_live/index.ex](../lib/eng_hub_web/live/discovery_live/index.ex)): 15 placeholder LiveViews.
- **`EngHubWeb.Frontman.Web3Components`**: line 140 labels chat input `"Send encrypted message..."` despite **no E2EE** implementation.

### Not Implemented
- Onboarding flow (username check, display name, avatar upload, interests, skills, communities, optional wallet, suggested follows).
- Email verification flag, account recovery, account deletion & data export.
- Light/dark/system neutral mainstream design system (without daisyUI, excessive glassmorphism, or neon glow).
- Full developer profiles, GitHub OAuth & repo ownership verification.
- Project milestones, tasks, build logs, collaboration requests, recruitment filters.
- Real-time typing broadcast/cleanup, unread counters, pinned messages, message search, attachments, link previews, group chats.
- Real wallet linking (SIWE EIP-4361 with cryptographic `secp256k1` recovery + expiring single-use nonce), multiple wallets, primary wallet, verifiable credentials.
- Real IPFS adapter (Kubo HTTP API / Pinata via `Req`) with pinning status, retry Oban jobs, integrity checks.
- Contribution-based reputation breakdown, achievement badges, skill endorsements.
- Notification center UI, grouping, email/push preferences.
- Protected Zade Admin dashboard UI + DB-backed audit log / reports / moderation queue.
- Complete Settings & Privacy pages (account, profile, privacy, Web3, appearance, notifications, data export/delete).
- Installable PWA: `manifest.webmanifest`, proper app icons, safe service worker (no caching authenticated HTML), offline/reconnect UI, update handler.

### Requires External Credentials / Infrastructure
- **PostgreSQL** (`DATABASE_URL`)
- **Transactional email provider** (e.g., Mailgun/Postmark/Resend/SES for Swoosh in prod)
- **IPFS pinning provider / Kubo node** (`IPFS_API_URL`, `IPFS_PINNING_JWT` / Pinata credentials, `IPFS_GATEWAY_URL`)
- **GitHub OAuth App** (`GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`, webhook secret)
- **Wallet / Chain RPC** (optional, e.g., `ETH_RPC_URL` for optional attestations)
- **Web Push VAPID keys** (optional, for PWA push notifications)
- **AI moderation provider** (optional; disabled/rule-based fallback when unconfigured)

---

## 5. Security & Compliance Concerns

| Severity | Location | Issue |
| --- | --- | --- |
| **Critical** | [config/dev.exs](../config/dev.exs), [config/test.exs](../config/test.exs) | Hardcoded DB credentials (`username: "sakho115"`, `password: "Wee@b115"`) committed to repo |
| **Critical** | [lib/red/ghost/web3_state.ex](../lib/red/ghost/web3_state.ex) | Auth bypass: accepts any 42-char `"0x..."` address or binary `passkey_id` without signature or nonce verification |
| **Critical** | [lib/eng_hub/identity/user.ex](../lib/eng_hub/identity/user.ex) | Mass assignment: `changeset/2` casts `__MODULE__.__schema__(:fields)`, allowing callers to overwrite `reputation_score`, `contribution_level`, `id`, etc. |
| **High** | [lib/eng_hub/identity/user_token.ex](../lib/eng_hub/identity/user_token.ex), [user_key.ex](../lib/eng_hub/identity/user_key.ex) | Mass assignment via `__schema__(:fields)` in `changeset/2` / `new_changeset/2` |
| **High** | [lib/red/frontman/code_editor.ex](../lib/red/frontman/code_editor.ex) | Weak XSS/CSS sanitization (only checks literal `<script>`, `expression(...)`, `javascript:`) |
| **High** | [lib/eng_hub/workers/email_worker.ex](../lib/eng_hub/workers/email_worker.ex) | Unescaped string interpolation into HTML email body |
| **High** | [lib/eng_hub_web/components/layouts/root.html.heex](../lib/eng_hub_web/components/layouts/root.html.heex) | Loads external CDN scripts (`cdnjs.cloudflare.com/highlight.js`) without SRI and violates `AGENTS.md` bundling rules; inline `<script>` for theme |
| **High** | [assets/js/service_worker.js](../assets/js/service_worker.js) | Caches `'/'` (authenticated HTML risk) in cache storage |
| **Medium** | [lib/eng_hub_web/components/frontman/web3_components.ex](../lib/eng_hub_web/components/frontman/web3_components.ex) | Falsely labels chat input as `"Send encrypted message..."` without E2EE |
| **Medium** | [lib/eng_hub_web/user_auth.ex](../lib/eng_hub_web/user_auth.ex) | `log_out_user/1` wipes all sessions and crashes if `current_user` is `nil` |
| **Medium** | [lib/eng_hub_web/live/app_live/index.ex](../lib/eng_hub_web/live/app_live/index.ex) | Uses `String.to_existing_atom/1` on client event param (`open_modal`) |
| **Medium** | [lib/red/sentinel/rate_limiter.ex](../lib/red/sentinel/rate_limiter.ex) | `rescue _ -> {:ok, :allowed}` fails open silently |
| **Low** | [config/dev.exs](../config/dev.exs), [config/test.exs](../config/test.exs), [git.ex](../lib/eng_hub/integrations/git.ex), [steps.txt](../steps.txt) | Personal branding (`sakho115`) in code/config/docs |
| **Low** | [assets/css/app.css](../assets/css/app.css) | Uses `@plugin "../vendor/daisyui"` (violates `AGENTS.md` rule) |

---

## 6. Consolidated Target Architecture (Phase 1 Migration Plan)

```
lib/
  red/
    application.ex          # Single OTP tree (Zade, engines, Repo, PubSub, Presence, Cache, Oban, Endpoint)
    repo.ex
    mailer.ex
    cache.ex
    accounts/               # Migrated from EngHub.Identity + UserTokenCleaner + Authz + Settings
    social/                 # Migrated from EngHub.Social + EngHub.Timeline + Discussions
    communities/            # Migrated from EngHub.Communities (servers, categories, channels, roles, permissions, invites)
    messaging/              # Migrated from EngHub.Messaging (messages, reactions, DMs, attachments)
    projects/               # Migrated from EngHub.Projects + RBAC
    vault/                  # Migrated from EngHub.Vault + ThumbnailWorker + real IPFS adapter
    events/                 # Migrated from EngHub.Events
    marketplace/            # Migrated from EngHub.Marketplace (no unconfigured real-money payments)
    notifications/          # Migrated from EngHub.Notifications
    search/                 # Migrated from EngHub.Search
    integrations/           # GitHub OAuth & repo sync (no mock commit fallback)
    workers/                # Unified EmailWorker, IPFS pinning worker, scheduled post worker
    shared/                 # Pagination, QueryHelpers, Sanitizer
    engines/
      zade/                 # Orchestration, DEFCON, policy, DB-backed audit vault, supervised healing
      ghost/                # Real Web3 challenge verification + Req-based IPFS adapter
      keeper/               # Feature-flagged / unexposed until provider & legal review
      oracle/               # Contribution-based reputation, explainable feed ranking, moderation
      sentinel/             # Rate limiter, real session revocation, persisted threat log, real node probes
      frontman/             # Schema-only safe SDUI (no arbitrary template/CSS execution)
  red_web/
    endpoint.ex, router.ex, telemetry.ex, user_auth.ex, gettext.ex
    controllers/
    live/
    components/             # Unified neutral design system (light/dark, no daisyUI)
    channels/
    hooks/
```

---

## 7. Scratch / Log Artifacts Recommended for Cleanup
Repo root contains temporary text/test files that should be removed or gitignored once confirmed:
- `desc.txt`, `engine.txt`, `final_test_output.txt`, `logic.txt`, `mix_test_output.txt`, `problems.txt`, `steps.txt`, `test_child.exs`, `test_output.txt`
