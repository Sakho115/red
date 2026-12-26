# Project Red — Master Implementation Plan

> **Local constraint:** Laptop is low-memory Arch Linux with no local Elixir, Erlang, or PostgreSQL installed. Every milestone is implemented vertically (migrations, contexts, authorization, LiveViews, tests), committed on `project-red-expansion`, and verified through GitHub Actions CI ([.github/workflows/elixir.yml](../.github/workflows/elixir.yml)). **`main` is never modified.**

---

## Status Key
- `[x]` Complete & CI-verified (automated checks; live external credentials & interactive browser clicks tracked separately)
- `[~]` In Progress
- `[ ]` Planned

---

## Completed Foundation
- [x] **Baseline Audit, EngHub → Red Consolidation & CI Green Pipeline** ([Elixir CI runs #11 & #12](https://github.com/Sakho115/red/actions/runs/51822399866), `188 tests, 0 failures`, `502abd2c4ac7aa3b9fbf1d9b51f362a79d4ce598`).

---

## Master Production Milestones

- [x] **Milestone 0 — Deep Repository Audit & Inventory**
  - Updated [docs/AUDIT.md](AUDIT.md) with verified engine responsibilities, 7-status feature inventory, and prioritized security/UX bug list.
  - Locked in incremental Milestones 1–6 in this plan.

- [x] **Milestone 1 — Authentication, Security Hardening, Account Lifecycle & Developer Profiles** (`Elixir CI run #14`, `203 tests, 0 failures`, `4fd1630f1198b9922378e804ea3942f4a2d5a627`)
  - **Auth & Security:** Pure-OTP PBKDF2 password hashing + validation (email+password signup/login, password reset emails & single-use tokens), make magic link tokens single-use, wire WebAuthn Passkey link/registration cleanly, add account suspension fields & enforcement across plugs/LiveViews/controllers, unify single-session revocation via `Sentinel.SessionVault`.
  - **Profiles & Endorsements:** Add `timezone`, `show_timezone`, `programming_languages`, `experience`, `education`, `portfolio_links`, `pinned_post_id`, `github_username`/`github_url` on `users`; add `Red.Accounts.SkillEndorsement`, `Red.Oracle.Achievement`, `Red.Oracle.ReputationEvent` schemas/contexts; enforce `is_private` and `UserBlock` on `ProfileLive.Show`; expand `ProfileLive.Show` tabs (`Posts`, `Build Logs`, `Projects`, `Achievements`, `Activity`) + skill endorsing; expand `SettingsLive` (username change/uniqueness, all profile fields, password management, notification preferences, public profile preview link).
  - **Tests:** `AccountsTest`, `AuthenticationLiveTest`, `ProfileLiveTest`, `SettingsLiveTest`, `EmailVerificationControllerTest`, `RateLimiterTest`.

- [x] **Milestone 2 — Social Posts, Comments/Replies, Engagement, Feed Enrichment & Notifications** (`Elixir CI run #20`, `212 tests, 0 failures`, `fea6c882b315d2da6626cf3cd2e712cbcb3fa34a`)
  - **Social Publishing & Engagement:** Wire `post_comments` nested comments/replies (depth-limited to 3) + interactive drawer and `/posts/:id` detail route (`PostLive.Show`); add reposts & quote posts, polls (`poll_options` + `poll_votes` unique constraint), drafts & scheduled publishing (`ScheduledPostWorker`), post edit/delete/pin (author-authorized), safe image upload attachments with alt text, syntax-highlighted code snippets with language label, `@mention` parsing, hide post (`hidden_posts`).
  - **Feeds:** Expand `FeedLive` with `For You`, `Following`, `Latest`, `Trending`, `Build Logs`, `Interests`, `Communities`, `Projects` tabs + `Drafts` management view, cursor pagination, deduplication, and efficient preloading.
  - **Unified Notifications:** Wire real preference-aware, deduplicated notifications (`Notifications.notify_for_event/4`) across follow, like, comment, reply, mention, repost, DM, invites, project updates, moderation decisions, and announcements; add deep links in `NotificationsLive` + unread badge hook/shared load.
  - **Tests:** `TimelineTest`, `PostLiveTest`, `NotificationsTest`, `NotificationsLiveTest`.

- [x] **Milestone 3 — Communities, Real-Time Messaging & Light/Dark Workspace Repair** (`Elixir CI run 51949378642`, `219 tests, 0 failures`, `04b60bfb85c54a7dda6067e0796b11054ba5a8a8`)
  - **Security & UI Fixes:** Enforce strict `ChannelMember` / `ServerMember` authorization on `ChannelLive.Chat` and ownership/role authorization on message edit/delete; enforce block lists & DM privacy rules; eliminate hardcoded `text-white/*` dark-only classes across `ChannelLive.Chat`, `ServerComponents`, `AppComponents`; clean up orphaned placeholder components (`MiscScaffolding`, `PlaceholderComponents`, `ChatDrawer` stub, `ChannelLive.Project` dead buttons).
  - **Communities:** Support `"restricted"` communities + `community_membership_requests`, rules/avatars/banners/categories, community creation modal, channel creation modal (text, announcement, project, forum), invite creation + `/invite/:code` join flow, channel navigation sidebar inside `/s/:server_id`, role/member management (`owner`, `admin`, `moderator`, `member`), pinned messages, moderation tools, and community reporting.
  - **Messaging:** Start 1:1 DMs and Group Chats from `/dms`, read receipts & unread counters (`channel_members.last_read_at`), message requests, attachments & link metadata, conversation message search, failed send / optimistic UI handling, reconnection resilience.
  - **Tests:** `CommunitiesTest`, `MessagingTest`, `CommunitiesLiveTest`, `MessagingLiveTest`.

- [x] **Milestone 4 — Projects Workspace, Technical Discussions & Opportunities** (`Elixir CI run 51953496107`, `227 tests, 0 failures`, `013317b274ed13d9c31db0c13d5f401619710ace`)
  - **Projects:** Enforce private project isolation & RBAC authorization on `ProjectLive` edits/deletes; expose full metadata in project forms; build complete Project Detail Workspace (`/projects/:id` + clean `ChannelLive.Project`) with milestones, tasks, contributor roles/invitations, collaboration request submission & approval, activity timeline, announcements, project follow/bookmark, GitHub commits widget (`Red.Integrations.Git` with honest degraded states), and rich discovery filters (language, tech, category, status, license, open-source, looking for contributors, skills).
  - **Discussions:** Enforce author authorization on edit/delete; build `/threads/:id` (`ThreadLive.Show`) with comments/replies, voting/helpful reactions, **Accept Answer** button (`mark_as_solution`), tags, tutorial/article type, code blocks, search, bookmarks, and reporting.
  - **Opportunities & Events:** Expand `/marketplace` + `/opportunities` & `/events` with categories (`hackathon`, `open_source`, `internship`, `collaboration`, `recruitment`, `tool`, `template`), tags, expiration dates, search & filters, **Save Opportunity**, **Submit Application / Express Interest** (`opportunity_applications`), owner management, honest non-verification notice, and suspicious listing reports.
  - **Tests:** `ProjectLiveTest`, `ThreadLiveTest`, `HackathonLiveTest`, `ListingLiveTest`.

- [x] **Milestone 5 — Optional Web3, Governance, Admin Moderation, Performance & PWA** (`Elixir CI run 51979312267`, `237 tests, 0 failures`, `2673224f8b06a3f78053880363df2b33538ebec4`)
  - **Web3, Vault & Governance:** Add live `allow_upload` in `VaultLive` (quota + size + MIME/extension enforcement), file version history UI, SHA-256 integrity verification (`StorageBridge.compute_sha256/1`), retry failed IPFS pins, file reporting; add off-chain Community Proposals & Governance voting (`community_proposals`, `community_votes`); add verifiable off-chain credentials view in `WalletLive`.
  - **Admin, Trust & Moderation:** Expand `AdminLive` with user search/role/suspension controls, moderation report actions (hide/remove reported content), **Moderation Appeals** (`moderation_appeals` + user appeal flow), **System Announcements** (`system_announcements` + live app banner via `Layouts.active_announcements/1`), and live **Oban job status** inspector.
  - **PWA, Accessibility & Performance:** Generate `192x192` & `512x512` PNG app icons for `manifest.webmanifest`, add interactive PWA install banner + LiveView reconnect status + notification permission control, run query/index audit across all contexts.
  - **Tests:** `FileLiveTest`, `WalletLiveTest`, `GovernanceLiveTest`, `AdminLiveTest`, `ExploreSearchOnboardingTest`, `VaultTest`, `GovernanceTest`.

- [x] **Milestone 6 — Cloud DevContainer, Realistic Seed Data, Production Docs & Signoff**
  - Add `.devcontainer/` (`Dockerfile`, `docker-compose.yml`, `devcontainer.json`) configured for Elixir `1.17.3`, OTP `27`, PostgreSQL `16`, `inotify-tools`, `PHX_BIND_IP=0.0.0.0`, and port `4000` forwarding, plus `Red.Release` migration helper.
  - Write comprehensive idempotent `priv/repo/seeds.exs` (admin + 2 developer accounts, follows, skill endorsements, posts, build logs, polls, comments, projects, milestones, tasks, communities, channels, DMs, proposals, discussions, opportunities, events) and verify double-execution in CI.
  - Add [docs/DEPLOYMENT.md](DEPLOYMENT.md) and [docs/BROWSER_TESTING.md](BROWSER_TESTING.md) covering BEAM hosting (why Vercel cannot run stateful LiveView directly), env vars, secrets, migrations, Oban, WebSockets, backups, rollback, and interactive desktop + mobile acceptance checklists, and remove obsolete root scratch logs (`test_child.exs`, `steps.txt`, `test_output.txt`, `mix_test_output.txt`, `final_test_output.txt`).
  - Run final full GitHub Actions CI validation and produce the complete final engineering report.
