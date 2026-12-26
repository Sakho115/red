# Project Red — Development Progress Log

All entries distinguish between **Written (Unverified locally — awaiting GitHub Actions CI)** and **CI-Verified**.

---

## 2026-12-25 — Unverified Implementation Pass (No Local Elixir/Postgres)

### Phase 0: Static Repository Audit — COMPLETE
- Documented findings in [docs/AUDIT.md](AUDIT.md).

### Phase 0.5: GitHub Actions CI & Docs — WRITTEN (Unverified locally)
- Upgraded [.github/workflows/elixir.yml](../.github/workflows/elixir.yml) with PostgreSQL 16 service container, OTP `27.2`, Elixir `1.17.3`, dependency/`_build` caching, `mix format --check-formatted`, `mix compile --warnings-as-errors`, asset build, Ecto create/migrate, `mix test --trace`, and `mix deps.unlock --check-unused`.
- Added [.env.example](../.env.example), updated [.gitignore](../.gitignore) and [README.md](../README.md).

### Phase 1: Namespace Consolidation (`EngHub` → `Red`) & Security Fixes — WRITTEN (Unverified locally)
- Consolidated `lib/eng_hub/*` → `lib/red/{accounts,social,communities,messaging,projects,vault,events,marketplace,notifications,search,integrations,workers}/`.
- Moved virtual engines under `lib/red/engines/{zade,ghost,keeper,oracle,sentinel,frontman}/` preserving `Red.Zade`, `Red.Ghost`, `Red.Keeper`, `Red.Oracle`, `Red.Sentinel`, `Red.Frontman` module names.
- Added [lib/red/engines/supervisor.ex](../lib/red/engines/supervisor.ex) and updated `Red.Zade.HealingCore` to restart workers through OTP supervision instead of calling `start_link/1` directly.
- Consolidated `lib/eng_hub_web/*` → `lib/red_web/*`; fixed `RedWeb` Gettext macro (`use Gettext, backend: RedWeb.Gettext`) and component helpers.
- Consolidated `test/eng_hub*` → `test/red*` and `test/support/*` + `test/test_helper.exs`.
- Updated `config/{dev,test,prod,runtime}.exs`, `assets/css/app.css`, `assets/js/app.js`, and `priv/repo/seeds.exs` to `:red` / `Red.*` / `RedWeb.*` and removed hardcoded `sakho115` / `Wee@b115` credentials.
- Fixed critical security issues:
  - Removed `__schema__(:fields)` mass assignment in `Red.Accounts.User`, `UserKey`, `UserToken`.
  - Fixed `RedWeb.UserAuth.log_out_user/1` to revoke only the current session token safely.
  - Scoped `RedWeb.Plugs.RateLimiter` to auth POST endpoints using Zade policy ceiling.
  - Unified and HTML-escaped `Red.Workers.EmailWorker` (removed duplicate `Notifications.EmailWorker`).
  - Removed fake mock commit fallback (`sakho115`) in `Red.Integrations.Git`.
  - Split `Red.Frontman.Layout` and `Red.Frontman.Widget` into separate files; tightened `Red.Frontman.CodeEditor` validation and allowlisted CSS tokens (including `font`).
  - Replaced `to_tsquery` crash risk in `Red.Social.Timeline.search_posts/1` with `websearch_to_tsquery`.
  - Removed arbitrary `String.to_existing_atom/1` in `RedWeb.AppLive.Index.handle_event("open_modal", ...)`.
- Hardened virtual engines to be honest (no simulations/fabrications):
  - `Red.Ghost.StorageBridge`: `Req`-based Kubo/Pinata adapter; returns `{:error, :ipfs_not_configured}` when unset; refuses private pins; `compute_cid/1` uses `sha256:` prefix.
  - `Red.Ghost.Web3State`: rejects unverified `0x...` addresses and unverified passkeys; requires configured `:signature_verifier`.
  - `Red.Keeper.*`: disabled by default via `ENABLE_KEEPER_FINANCE=false`.
  - `Red.Sentinel.NodeMonitor`: live `Req` probes returning `:unconfigured` when unset.
  - `Red.Sentinel.SessionVault`: deletes DB session token + broadcasts revocation.
  - `Red.Sentinel.RateLimiter`: fails closed & logs on ETS error.
  - `Red.Sentinel.ThreatLog` & `Red.Zade.AuditVault`: persisted to `audit_events`.
  - `Red.Oracle.Reputation`: transparent contribution-based breakdown.
  - `Red.Oracle.FeedRanker`: recency, engagement, trust, interests, and `:rank_reasons`.
  - `Red.Oracle.ContentFilter`: rule-based heuristics (phishing + seed-phrase solicitation + caps spam) with explicit `ai_provider_status/0`.
  - `Red.Vault.ThumbnailWorker`: honest skip log instead of simulated success.

### Phase 2–17: Design System, Core LiveViews, Migration & PWA — WRITTEN (Unverified locally)
- Added migration [20261225210000_project_red_platform_expansion.exs](../priv/repo/migrations/20261225210000_project_red_platform_expansion.exs) (frontman columns, expanded users/posts/projects/events/messages/files, reactions, comments, bookmarks, blocks, mutes, reports, wallets, challenges, endorsements, reputation events, achievements, milestones, tasks, collaboration requests, audit events).
- Built neutral light/dark/system Tailwind v4 CSS in [assets/css/app.css](../assets/css/app.css) (no daisyUI, no `@apply`, reduced-motion aware).
- Removed external CDN scripts and inline theme `<script>` from [root.html.heex](../lib/red_web/components/layouts/root.html.heex); moved theme + safe SW registration + `CopyText` hook to [assets/js/app.js](../assets/js/app.js).
- Added [RedWeb.DesignSystem](../lib/red_web/components/design_system.ex), updated `RedWeb.Sidebar`, `RedWeb.UI.{Badge,Card}`, `RedWeb.Domain.FeedCard`, and Frontman components (removed misleading `"encrypted message"` label).
- Added PWA assets: [manifest.webmanifest](../priv/static/manifest.webmanifest), [sw.js](../priv/static/sw.js), [offline.html](../priv/static/offline.html), updated [logo.svg](../priv/static/images/logo.svg).
- Implemented LiveViews & routes:
  - `/landing` (`PageController.home`, all 9 mainstream sections) & `/health`
  - `/auth/verify-email/:token` (`EmailVerificationController`)
  - `/onboarding` (`OnboardingLive`)
  - `/` (`FeedLive` — 5 tabs, composer, PubSub, cursor pagination, likes, bookmarks, IPFS pin queue, report)
  - `/explore` (`ExploreLive`)
  - `/search` (`SearchLive`)
  - `/u/:username` & `/profile/:username` (`ProfileLive.Show`)
  - `/notifications` (`NotificationsLive`)
  - `/events` (`EventsLive`)
  - `/marketplace` (`MarketplaceLive` — payments disabled notice)
  - `/vault` (`VaultLive` — quota bar, IPFS status, public-only pinning)
  - `/wallet` (`WalletLive` — SIWE challenge flow, non-custodial)
  - `/settings` (`SettingsLive` — profile, account/sessions, privacy/blocks/mutes, appearance, data export & delete)
  - `/admin` (`AdminLive` — role-gated Zade control plane)
- Fixed dead `~p` routes in `server_components.ex` and fixed `AppLive.Index` stub loaders, `:project` typo, DM crash (`@active_channel.id || 'dm'`), and duplicate `flash_group`.

---

## Known Items to Expect on First CI Run
1. **`mix format --check-formatted`**: Because no local `mix format` binary is available, formatting drift may appear on the first CI run.
2. **Pre-existing scaffold LiveView tests**: `test/red_web/live/{file,hackathon,listing,post}_live_test.exs` reference legacy routes (`/files`, `/hackathons`, `/listings`, `/posts`) that were not present in the router before these edits.
3. **Compatibility tests / edge cases**: `test/red/social/timeline_test.exs`, `test/red/accounts_test.exs`, `test/red/messaging_test.exs` (previously had 4 failures per `final_test_output.txt`), and any Ecto/HEEx compiler warnings flagged by `mix compile --warnings-as-errors`.
- **Remaining roadmap (next phases after CI goes green):**
   - Full `AppLive.Index` project detail UI for milestones/tasks/collaboration requests/GitHub commit display.
   - GitHub OAuth callback/token storage (`GITHUB_CLIENT_ID` / `GITHUB_CLIENT_SECRET`).
   - WebAuthn passkey management UI inside `/settings` (`Account` tab).
   - Real `secp256k1` verifier dependency (e.g., `ex_secp256k1` / `ethers` after checking compatibility).
   - Nested comment UI thread drawer inside `FeedLive`.
   - File upload form (with `allow_upload`) inside `VaultLive`.
   - `priv/static/images/` raster PNG icons (192x192, 512x512) for older Android PWA launchers.
   - Community moderation / pinning UI inside `ChannelLive.Chat`.
   - Real Web Push VAPID delivery worker.
   - `.ics` calendar export on `EventsLive`.

---

## 2026-12-25 — CI Formatting Remediation (Round 1)
- CI run on `project-red-expansion` set up Elixir, Erlang, PostgreSQL, and dependencies, then failed at `mix format --check-formatted`.
- Inspected [.formatter.exs](../.formatter.exs) (`import_deps: [:ecto, :ecto_sql, :phoenix]`, `subdirectories: ["priv/*/migrations"]`, `plugins: [Phoenix.LiveView.HTMLFormatter]`) and [priv/repo/migrations/.formatter.exs](../priv/repo/migrations/.formatter.exs) (`import_deps: [:ecto_sql]`).
- Added temporary `workflow_dispatch`-only workflow [.github/workflows/format.yml](../.github/workflows/format.yml) with `contents: write` scoped solely to that workflow:
  - Targets `project-red-expansion` explicitly (aborts if branch differs; never merges to `main`; no force push).
  - Uses OTP `27.2`, Elixir `1.17.3`, and locked deps from `mix.lock` (exact `Phoenix.LiveView.HTMLFormatter` version `1.1.25`).
  - Runs `mix format`, verifies `mix format --check-formatted`, refuses to stage non-`.ex`/`.exs`/`.heex` files, commits as `github-actions[bot]`, and pushes `HEAD:project-red-expansion`.
- Updated [.github/workflows/elixir.yml](../.github/workflows/elixir.yml) triggers to include `project-red-expansion` and `workflow_dispatch` so CI can be rerun directly on that branch without weakening any checks (`permissions: contents: read` preserved).
- Investigated `asn1ct` and deprecated `Bitwise` warnings:
  - Confirmed zero `use Bitwise` calls exist in Project Red source (`lib/`).
  - Traced to transitive locked dependencies: `webauthn_components` `0.8.0` → `wax_` `0.6.7` → `asn1_compiler` `0.1.1`.
  - Left `mix.exs` / `mix.lock` unchanged (do not blindly upgrade `webauthn_components` to `0.11` / `wax_` `0.7` without reviewing breaking API changes and verifying compilation/tests).

---

## 2026-12-25 — CI-Verified Green Pipeline (`Elixir CI` Run #11)

- **Status:** **CI-Verified GREEN** on branch `project-red-expansion` (`origin/main` untouched at `d9f23d042b6ecdb106e2875fba96358f6451e227`).
- **Passing run:** [Run #11 (`51821815072`)](https://github.com/Sakho115/red/actions/runs/51821815072) on commit `8233ec3fb07f31659bcde05d01598e5d4cb6d416` (tree `ff7265b82b10f4cf739da485f31d27b37cdb32a1`, local `5afec56`).
- **Passing checks:**
  - `mix format --check-formatted` — success
  - `mix compile --warnings-as-errors` — success
  - `Set up and build frontend assets` — success
  - `Create and migrate test database` (PostgreSQL 16) — success
  - `mix test --trace` — **188 tests, 0 failures** (1.8s: 0.6s async, 1.2s sync)
  - `mix deps.unlock --check-unused` — success
- **Resolution sequence (zero checks disabled or weakened):**
  1. **Run #7 (`51815575000`) → `e78720d` (local `6b14e07`):** Applied exact `mix format --check-formatted` diff across all 65 files.
  2. **Run #8 (`51818523080`) → `600ff79` (local `808024d`):** Resolved all 8 `--warnings-as-errors` compiler warnings across 7 files (`pipeline.ex`, `escrow.ex`, `commander.ex`, `channel_live/project.ex`, `project_live/index.ex`, `thread_live/index.ex`, `misc_scaffolding.ex`).
  3. **Run #9 (`51819251744`) → `90d0a76` (local `12b6ae0`):** Fixed 42 test failures across 4 root causes (12 stale `IdentityFixtures.` calls in `accounts_test.exs` and `communities_test.exs`; reserved `:layout` assign collision in `FrontmanLive` + widget title expectation in `frontman_live_test.exs`; `ProjectLive` heading/button text + accessible `sr-only` Edit/Delete labels; updated legacy `/posts`, `/hackathons`, `/listings`, `/files` scaffold tests to cover active LiveViews `/`, `/events`, `/marketplace`, `/vault`) plus removed unused `thread` var warning in `thread_live_test.exs`.
  4. **Run #10 (`51820616918`) → `8233ec3` (local `5afec56`):** Fixed real `DBConnection.EncodeError` in `Red.Social.Timeline.list_tab_feed/3` (raw SQL `fragment(...)` did not dump `Ecto.ULID` parameter `^user_id`), selecting `{b.blocker_id, b.blocked_id}` and resolving the peer ID in Elixir instead.
- **Cleanup:** Removed temporary `.github/workflows/format.yml` (`workflow_dispatch` with `contents: write`).
- **Remaining non-blocking warnings:**
  - `asn1_compiler 0.1.1` (`lib/mix/tasks/compile.asn1.ex:74:15`): `:asn1ct.compile/2 is undefined` (transitive dep of `webauthn_components 0.8.0` → `wax_ 0.6.7`).
  - `uuid 1.1.8` (`lib/uuid.ex:2`): `use Bitwise is deprecated. import Bitwise instead` (transitive dep of `webauthn_components 0.8.0`).
  - Legacy migration warning in `priv/repo/migrations/20260410150000_add_server_and_channel_scoping_to_resources.exs:99`: unused `index_name`, `table`, and `not_exists_index?/2`.
- **Still unverified / deferred (Phase 18 roadmap):**
  - Live external integrations (IPFS Kubo/Pinata HTTP upload/pinning, GitHub OAuth, SMTP/Swoosh delivery, external AI provider, `secp256k1` wallet signature verification, Web Push VAPID delivery) — not exercised with live credentials in CI.
  - Uncovered LiveViews without dedicated test files yet (`OnboardingLive`, `ExploreLive`, `SearchLive`, `ProfileLive.Show`, `NotificationsLive`, `WalletLive`, `SettingsLive`, `AdminLive`, `AppLive.Index` community/DM flows).
  - Features still to build: project milestone/task/collaboration UI inside `AppLive.Index`, nested post comment drawer in `FeedLive`, `allow_upload` form in `VaultLive`, WebAuthn passkey management UI in `/settings`, PNG PWA icons (`192`/`512`), community moderation/pinning UI in `ChannelLive.Chat`, `.ics` export in `EventsLive`.

---

## Milestones 1–6 Completion Summary (project-red-expansion)

1. **Milestone 1 (`4fd1630f`, CI `203 tests, 0 failures`)**: Email+password/OTP/Magic Link auth, PBKDF2 hashing, email verification, password resets, developer profiles (`experience`, `education`, `portfolio_links`, `programming_languages`, skills endorsements), privacy/blocking/muting, account export/deletion.
2. **Milestone 2 (`fea6c882`, CI `212 tests, 0 failures`)**: Feed tabs (`For You`, `Following`, `Latest`, `Trending`, `Build Logs`), polls, reposts/quotes, nested post comments (`@max_comment_depth = 3`), reactions, bookmarks, drafts/scheduled posts, unified `Red.Notifications`.
3. **Milestone 3 (`04b60bfb8`, CI Run `51949378642`, `219 tests, 0 failures`)**: Communities visibility gates (`public`/`restricted`/`private`), membership requests, invites, roles/permissions, real-time channel & 1:1/group DM messaging with edits, replies, reactions, pinning, and `ChannelMember` unread tracking.
4. **Milestone 4 (`013317b2`, CI Run `51953496107`, `227 tests, 0 failures`)**: Project workspaces, milestones, tasks, announcements, contributor invitations & collaboration request review, Q&A discussions + accepted answers, developer opportunities & applications, events + `.ics` calendar export.
5. **Milestone 5 (`2673224f`, CI Run `51979312267`, `237 tests, 0 failures`)**: Vault live uploads (`allow_upload`), versioning, SHA-256 verification, IPFS pin guards & file reports; off-chain Governance (`/governance`); Wallet & Oracle credentials panel; `AdminLive` moderation removals, appeals, Oban monitor, and global `Layouts.active_announcements/1` banner; PWA PNG icons (`192x192`, `512x512`) and offline/install UX.
6. **Milestone 6 (Final Packaging, DevContainer, Seeds & Signoff)**:
   - Added `.devcontainer/` (`Dockerfile`, `docker-compose.yml`, `devcontainer.json`), configurable `PHX_BIND_IP` in `config/dev.exs`, and `Red.Release` migration runner.
   - Populated idempotent `priv/repo/seeds.exs` with admin/developer accounts (`admin@red.dev`, `alice@red.dev`, `bob@red.dev`) and full realistic data across all contexts, verified with double execution in `.github/workflows/elixir.yml`.
   - Added [docs/DEPLOYMENT.md](DEPLOYMENT.md) and [docs/BROWSER_TESTING.md](BROWSER_TESTING.md) and linked them from [README.md](../README.md).
   - Cleaned up obsolete pre-consolidation root scratch files noted in [docs/AUDIT.md](AUDIT.md): removed broken `test_child.exs` (`EngHubWeb` namespace), obsolete `steps.txt` (superseded by `README.md` / `docs/BROWSER_TESTING.md`), and stale August 2025 log dumps (`final_test_output.txt`, `mix_test_output.txt`, `test_output.txt`).



