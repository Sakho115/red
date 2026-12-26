# Project Red — Comprehensive Repository Audit & Feature Inventory

> **Branch:** `project-red-expansion` (remote tip audited: `502abd2c4ac7aa3b9fbf1d9b51f362a79d4ce598`, Elixir CI Runs #11 & #12 passing with `188 tests, 0 failures`)  
> **Local environment constraint:** Low-memory Arch Linux laptop without local Elixir/Erlang/PostgreSQL. Validation is performed via GitHub Actions CI ([.github/workflows/elixir.yml](../.github/workflows/elixir.yml)).

---

## 1. Engine Architecture & Responsibilities

All six virtual engines are consolidated under `lib/red/engines/` and supervised under `Red.Engines.Supervisor` and `Red.Application`:

| Engine | Module Namespace | Verified Actual Responsibility | Current Honesty / Readiness Assessment |
| --- | --- | --- | --- |
| **Zade** | `Red.Zade` (`Commander`, `DefconController`, `PolicyEnforcer`, `TelemetryAggregator`, `AuditVault`, `HealingCore`, `AuditEvent`, `Worker`) | Control plane, DEFCON level switching (1–5), live policy store + PubSub broadcast, DB-backed immutable audit trail (`audit_events`), engine health telemetry, OTP-supervised auto-healing | Operational (`Complete and tested` at core API; `AdminLive` UI exists, needs user suspension/appeals/system announcements + LiveView tests) |
| **Ghost** | `Red.Ghost` (`Engine`, `Pipeline`, `StorageBridge`, `Web3State`, `Worker`) | Web3 SIWE challenge builder & strict `:signature_verifier` boundary (never accepts arbitrary `0x...` or unverified passkey maps); `Req`-based Kubo/Pinata IPFS pinning adapter returning `{:error, :ipfs_not_configured}` when unset; refuses private pins; `sha256:` integrity helper | Operational (`Complete and tested` honesty boundaries in `engine_test.exs`; external Kubo/Pinata live pinning & real `secp256k1` verifier remain `Blocked` without external node / verifier config) |
| **Keeper** | `Red.Keeper` (`Wallet`, `Escrow`, `GasSponsor`, `Monetization`, `Worker`) | Financial/tipping/escrow/gas-sponsor interface guarded behind `ENABLE_KEEPER_FINANCE=false` | Safely disabled by default (`Blocked` / unexposed in UI until provider, contract audit, and legal compliance are configured) |
| **Oracle** | `Red.Oracle` (`Reputation`, `FeedRanker`, `ContentFilter`, `Worker`) | Contribution-based reputation score + per-factor breakdown (`verified_projects`, `accepted_contributions`, `helpful_answers`, `peer_endorsements`, `community_participation`, `verified_achievements`, `passkey_security`), explainable feed ranking (`rank_posts/2` with `:rank_reasons`), transparent rule-based spam/phishing filter + `ai_provider_status/0` | Core heuristics operational (`Complete and tested` in `engine_test.exs`; DB persistence for `Achievement`/`SkillEndorsement`/`ReputationEvent` tables is `Not implemented` yet; external LLM moderation is `Blocked` without API key) |
| **Sentinel** | `Red.Sentinel` (`RateLimiter`, `SessionVault`, `NodeMonitor`, `ThreatLog`, `Worker`) | Fail-closed ETS sliding-window rate limiter, Postgres DB session token revocation + PubSub/Endpoint disconnect broadcast, live `Req` IPFS node probes (`:unconfigured` when unset), persistent `audit_events` threat logging | Operational (`Partially implemented` — missing dedicated unit/integration tests and unified session ID handling when revoking sessions by DB token ID from `SettingsLive`) |
| **Frontman** | `Red.Frontman` (`Compiler`, `Cache`, `CodeEditor`, `Registry`, `Layout`, `Widget`) | Validated server-driven UI (SDUI) layout schema compiler, ETS cache, widget registry, CSS/HTML template sanitizer (`validate_template/1`, `sanitize_css/1`), rendered via `FrontmanLive` + `LayoutEngine` + `Web3Components` | Operational (`Complete and tested` in `frontman_test.exs`, `code_editor_test.exs`, `frontman_live_test.exs`; auxiliary experimental engine kept clean & optional) |

---

## 2. Feature Inventory (7-Status Classification)

### Complete and tested
- **OTP Supervision & CI Pipeline:** `Red.Application`, `Red.Engines.Supervisor`, `.github/workflows/elixir.yml` (Postgres 16, format check, `--warnings-as-errors`, assets build, Ecto migrate, `188 tests, 0 failures`, `mix deps.unlock --check-unused`).
- **Passwordless Auth (Email OTP & Magic Link):** `AuthenticationLive`, `MagicLinkController`, `SessionController`, `Red.Workers.EmailWorker` (HTML-escaped Oban emails), `Plugs.RateLimiter` on auth POST routes. *(Note: Magic link single-use deletion still needs hardening in Milestone 1.)*
- **Email Verification Route & Health Endpoint:** `EmailVerificationController`, `/health` JSON endpoint, `/landing` 9-section public landing page (`PageControllerTest`).
- **Social Feed Core (`/`) & Timeline Context:** `FeedLive` (5 tabs: `For You`, `Following`, `Latest`, `Trending`, `Build Logs`, post composer with safety check, cursor pagination, likes, bookmarks, honest IPFS pin enqueue, content reporting, `list_tab_feed/3`, `TimelineTest`, `PostLiveTest`).
- **Friendships & Follows Schema/Context:** `Red.Social` (`follow_user`, `unfollow_user`, `send_friend_request`, `accept_friendship`, `get_mutual_friends`, `block_user`, `mute_user`, `SocialTest`, `FriendshipTest`).
- **Project Core CRUD & RBAC Context:** `Red.Projects`, `Red.Projects.RBAC`, `ProjectLive.Index` (list, modal create/edit, show, delete — UI currently uses only name/description and lacks authz!).
- **Discussions Core CRUD & Tests:** `Red.Social.Discussions` + `ThreadLive.Index` (list, create/edit/delete, show — missing comments UI, accept-solution UI, voting, authz).
- **Events & Developer Resources Core LiveViews:** `EventsLive` (`/events`: list, create, duplicate-guarded registration), `MarketplaceLive` (`/marketplace`: list, create, honest payments-disabled banner), `EventsTest`, `MarketplaceTest`, `HackathonLiveTest`, `ListingLiveTest`.
- **Vault Core & Honest IPFS Rejection:** `Red.Vault`, `VaultLive` (`/vault`: list accessible files, quota calculation, refuses private public-IPFS pin, honest unconfigured error, uploader-only pin/delete), `Red.Ghost.StorageBridge`, `IpfsPinWorker`, `VaultTest`, `FileLiveTest`, `Ghost.EngineTest`.
- **Messaging & Communities Core Backend:** `Red.Communities` (`create_server/2`, categories, channels, roles, bitwise `Permissions`, overrides, invites, DMs), `Red.Messaging` (channels, messages, reactions, replies), `CommunitiesTest`, `MessagingTest`.
- **Design System Base & Light/Dark/System Theme:** `assets/css/app.css` (Tailwind v4 without daisyUI or `@apply`), `RedWeb.DesignSystem`, `RedWeb.Sidebar`, `Layouts.theme_toggle`, offline `sw.js`, `manifest.webmanifest`, `offline.html`.

### Implemented but untested
- **`OnboardingLive` (`/onboarding`):** Username availability live check, display name, bio, location, CSV skills, interest chips, suggested follow/community join, safe `onboarding_changeset`.
- **`ExploreLive` (`/explore`):** Public community cards, project cards with basic `status`/`open_only` filters, suggested developers.
- **`SearchLive` (`/search`) & `Red.Search`:** Permission-aware PostgreSQL full-text (`websearch_to_tsquery`) + `ILIKE` search across public users, posts, projects, communities, threads, events, and public files.
- **`ProfileLive.Show` (`/u/:username`, `/profile/:username`):** Profile header, follow/unfollow, DM start, mute/block, `Posts`/`Build Logs`/`Projects`/`Reputation` tabs. *(Missing private-profile/block gate and several profile fields!)*
- **`NotificationsLive` (`/notifications`) & `Red.Notifications`:** Live notification list, unread count, PubSub subscription, mark read / mark all read.
- **`WalletLive` (`/wallet`) & `Accounts.Wallet` / `WalletChallenge`:** Single-use SIWE challenge creation, signature submit boundary, primary wallet selection, unlink.
- **`SettingsLive` (`/settings`):** Profile edits, email verification send, active session list/revoke, privacy toggle, blocked/muted management, theme toggle, JSON account export, account deletion.
- **`AdminLive` (`/admin`) & Zade Engine:** Admin-role gated dashboard showing counts, DEFCON controls, policy toggles, engine telemetry, open report queue, and `AuditVault` feed.
- **`RegistrationLive` (`webauthn_components`):** Passkey WebAuthn LiveView exists on disk but is disconnected from `/sign-up` in `router.ex`.
- **`ScheduledPostWorker` & `UserTokenCleaner`:** Written Oban/GenServer workers, not wired into composer scheduling or unit-tested yet.
- **`EmailVerificationController` & `RedWeb.Plugs.RateLimiter`:** No dedicated integration tests yet.

### Partially implemented
- **Communities & Discord Workspace (`AppLive.Index`, `ChannelLive.Chat`):**
  - `/s/:server_id` in `app_live/index.html.heex` shows only a static welcome message with **no channel navigation list**, no community creation/settings/invite/moderation UI, and no `"restricted"` visibility / membership requests.
  - `ChannelLive.Chat` renders real-time PubSub messages, replies, inline edit, delete, and reactions, **but lacks membership authorization on mount and message ownership authorization on edit/delete**, uses unreadable **hardcoded dark-only `text-white/*` classes**, and has unwired bell/attachment buttons.
  - `/dms` lacks a "New Conversation" / group chat creator, unread counts, read receipts, message requests, and conversation search.
- **Projects Ecosystem (`Red.Projects`, `ProjectLive.Index`, `ExploreLive`):**
  - Migration & context already define `milestones`, `tasks`, `collaboration_requests`, `project_followers`, `tech_stack`, `repo_url`, `website_url`, `license`, `status`, `looking_for_developers`, `required_skills`, `open_roles`, and `Red.Integrations.Git.fetch_recent_commits/1` exists.
  - However `ProjectLive.Index` only renders `:name` and `:description` inputs/details and **lacks ownership/RBAC enforcement on edit/delete and private project isolation**.
- **Posts & Social Features (`Red.Social.Timeline`, `FeedLive`):**
  - DB tables `post_comments`, `user_blocks`, `user_mutes`, `content_reports` and columns `repost_of_id`, `quote_of_id`, `media_urls`, `alt_texts`, `scheduled_for`, `hashtags` exist, **but** UI lacks nested comments/replies, reposts/quotes, polls, drafts/scheduling, editing/deleting/pinning posts, image attachments, `@mentions` notifications, and hide-post controls.
- **Notifications (`Red.Notifications`):** Engine exists, **but zero domain events (follow, like, comment, DM, invite, report resolution) currently call `Notifications.notify/5`**, and preferences/dedup/deep-links are missing.
- **Accounts & Profiles (`Red.Accounts`, `User`):** Missing password login/reset option, suspension support, timezone, programming languages, experience/education, portfolio links, pinned post, and private-profile/block gate in `ProfileLive.Show`.
- **Technical Discussions (`ThreadLive.Index`):** Missing comments UI, accepted solution button (`mark_as_solution`), voting/helpful count, tags/tutorials, search, bookmarks, and author authz on edit/delete.
- **Developer Resources & Opportunities (`MarketplaceLive`, `EventsLive`):** Missing opportunity categories (`internship`, `open_source`, `collaboration`, `recruitment`), tags, expiration dates, saved bookmarks, applications/interest submission, search/filters, and listing reporting.
- **PWA (`manifest.webmanifest`, `sw.js`, `app.js`):** Missing raster `192x192` & `512x512` PNG icons, install prompt UX in UI, WebSocket offline indicator polish, and notification permission setting.

### UI only (Unwired / Placeholder / Dead Modules)
- **`RedWeb.Live.MiscScaffolding`** (15 unrouted placeholder LiveViews calling `PlaceholderComponents`).
- **`RedWeb.DiscoveryLive.Index` / `Explore`**, **`RedWeb.HomeLive.Index`** (unrouted placeholders).
- **`RedWeb.PlaceholderComponents`**, **`RedWeb.AppComponents`** (`dynamic_panel`, `dynamic_modal`, `settings_overlay` literal stub `"Placeholder for @active_modal"`), **`RedWeb.ChatDrawer`** (`"mocked for now"`, unwired `send_message`), **`RedWeb.ChannelLive.Project`** (unwired `Settings`/`Deploy`/`Open in Vault`/`Invite Engineers`/`Link Project` buttons and `"Activity stream coming soon"`).
- **`RedWeb.ServerComponents`** (contains unimplemented `phx-click` events like `open_server_form`, `open_server_settings`, `open_create_channel`, `open_invite_modal`, `open_channel_settings`, `toggle_mute`, `toggle_deafen` and hardcoded `#1337` discriminator / dark-only `text-white/*` classes).
- **Unread Notification Counter:** `FeedLive` and `NotificationsLive` pass `unread_count` to Sidebar, other LiveViews default to `0`.

### Mocked or simulated
- None inside active user-facing flows after Milestone 1–17 cleanup (all fake CIDs, fake commits, fake signatures, and misleading E2EE labels were already removed).
- `Red.Keeper.*` remains disabled (`ENABLE_KEEPER_FINANCE=false`) so zero simulated token transfers or escrows are exposed.
- Legacy repo root scratch files (`desc.txt`, `engine.txt`, `final_test_output.txt`, `logic.txt`, `mix_test_output.txt`, `problems.txt`, `steps.txt`, `test_child.exs`, `test_output.txt`) are historical logs only and should be cleaned or ignored before production signoff.

### Not implemented
- Email+password registration/login/reset + password validation & account suspension enforcement.
- Nested post comments UI, reposts/quotes UI, interactive polls, post edit/delete/drafts/scheduled UI, `@mentions` notifications, hide post.
- Live profile fields (`timezone`, `programming_languages`, `experience`, `education`, `portfolio_links`, `pinned_post_id`), Ecto schemas & UI for `SkillEndorsement` and `UserAchievement`, private profile privacy guard.
- Unified notification fan-out (`notify_with_preferences`), dedup, and deep links.
- Working Group DMs, message read receipts / unread counts, message requests, conversation search, DM/channel attachment UI, and full Community Management / Moderation / Membership Request UI.
- Full Project Detail Workspace (milestones, tasks, collaboration requests/invitations, GitHub commits widget, extended discovery filters).
- Discussion Q&A detail page (`/threads/:id`) with comments, accept answer, voting, bookmarks, tutorial support.
- Opportunities workflow (`/opportunities` & `/marketplace` categories, deadlines, save/apply/report).
- Community governance proposals & voting (`CommunityProposal`, `CommunityVote`).
- Moderation appeals, admin user role/suspension controls, system announcements, and Oban job status in `AdminLive`.
- File `allow_upload` form + SHA-256 verification & retry pin controls in `VaultLive`.
- DevContainer (`.devcontainer/`), realistic `priv/repo/seeds.exs`, `docs/DEPLOYMENT.md`, `docs/BROWSER_TESTING.md`, and E2E integration tests for all 10 critical user journeys.

### Blocked (Requires External Credentials / Dependencies / Local Runtime)
- **Local `mix` / `iex` / Postgres execution:** Blocked on local Arch laptop (4 GB RAM constraint); unblocked remotely via GitHub Actions CI and the upcoming DevContainer setup.
- **Cryptographic EVM `secp256k1` signature recovery:** `Accounts.verify_and_link_wallet/3` / `Ghost.Web3State.verify_session/1` requires an external `:signature_verifier` module (unless a verified compatible library is configured or kept behind test-configured verifier behavior per dependency lock constraint).
- **Live IPFS pinning (`Kubo` / `Pinata`):** Requires `IPFS_PROVIDER`, `IPFS_API_URL` or `IPFS_PINNING_JWT`.
- **Live SMTP email delivery & GitHub OAuth:** Requires `MAILGUN_API_KEY`/`MAILGUN_DOMAIN` and `GITHUB_CLIENT_ID`/`GITHUB_CLIENT_SECRET`.
- **External AI moderation, Web Push VAPID delivery, Keeper financial execution:** Blocked until API keys, VAPID keys, and licensed provider/legal compliance are configured.

---

## 3. Critical Bugs & Security Gaps to Fix Immediately Across Milestones

1. **CRITICAL (`ChannelLive.Chat`):** Missing channel/DM membership authorization on `mount/3` and missing author/moderator authorization on `edit_message`, `save_edit`, and `delete_message`.
2. **CRITICAL (`ChannelLive.Chat` & `ServerComponents`):** Hardcoded `text-white/*` and `bg-black/20` classes render chat messages and controls unreadable in Light Mode.
3. **HIGH (`ProjectLive.Index` & `ThreadLive.Index`):** Missing project/thread visibility scoping and missing owner/maintainer/author authorization checks on edit and delete.
4. **HIGH (`ProfileLive.Show`):** Ignores `profile_user.is_private` and `UserBlock` records, exposing private profiles publicly.
5. **HIGH (`Accounts.verify_user_magic_link/1`):** Magic link tokens are not deleted after consumption, allowing 15-minute replay.
6. **MEDIUM (`Router` & `RegistrationLive`):** `/sign-up` routes to `AuthenticationLive`, leaving `RegistrationLive` (WebAuthn Passkey registration) unrouted and untested, while `Red.Accounts.User` has no password authentication option.
7. **MEDIUM (Placeholder/Dead Handlers):** `AppLive.Index` `/s/:server_id` renders no channels; `ChannelLive.Project` and `ServerComponents` contain dead buttons without `handle_event` clauses.
