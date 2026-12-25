# Project Red — Implementation Plan

> **Local constraint:** Laptop has 4 GB RAM and no Elixir/Erlang/PostgreSQL installed. All code is written directly and verified via GitHub Actions CI ([.github/workflows/elixir.yml](../.github/workflows/elixir.yml)).

## Status Key
- `[x]` Written & **CI-verified** in [Elixir CI run #11](https://github.com/Sakho115/red/actions/runs/51821815072) (see [docs/PROGRESS.md](PROGRESS.md) — `188 tests, 0 failures`, commit `8233ec3fb07f31659bcde05d01598e5d4cb6d416`; live external credentials remain unverified)
- `[ ]` Remaining

## Phase Checklist

- [x] **Phase 0** — Static Repository Audit ([docs/AUDIT.md](AUDIT.md))
- [x] **Phase 0.5** — GitHub Actions CI (PostgreSQL 16, format, compile `--warnings-as-errors`, assets, migrate, test) & `.env.example`
- [x] **Phase 1** — Namespace consolidation (`EngHub` → `Red`), config/credential cleanup, boot & security fixes, honest engine hardening
- [x] **Phase 2** — Neutral light/dark/system Tailwind v4 design system (no daisyUI, no `@apply`, no external CDN) & reusable `RedWeb.DesignSystem` components
- [x] **Phase 3** — Mainstream 9-section landing page (`/landing`), `/health`, email verification controller, and guided onboarding (`/onboarding`)
- [x] **Phase 4** — Expanded `Post` schema, reactions/comments/bookmarks/blocks/mutes/reports, and `FeedLive` (`/`) with 5 tabs, composer, PubSub, cursor pagination
- [x] **Phase 5** — Public developer profiles (`/u/:username`, `/profile/:username`) with tabs, follow/DM/mute/block, transparent reputation breakdown
- [x] **Phase 6** — Expanded `Project` schema + milestones, tasks, collaboration requests, and project discovery filters on `/explore`
- [x] **Phase 7** — Communities discovery & DM list fixes (`AppLive.Index` crash & stub fixes, honest messaging labels without false E2EE claim)
- [x] **Phase 8** — Non-custodial SIWE challenge/verify boundary (`user_wallets`, `wallet_challenges`), `WalletLive` (`/wallet`), real `Req`-based IPFS adapter (`StorageBridge` + `IpfsPinWorker`), honest `:ipfs_not_configured` states
- [x] **Phase 9** — Contribution-based `Red.Oracle.Reputation` breakdown and achievement/endorsement schemas
- [x] **Phase 10** — Global permission-aware PostgreSQL search (`/search`) using safe `websearch_to_tsquery`
- [x] **Phase 11** — Real-time notification center (`/notifications`)
- [x] **Phase 12** — File Vault UI (`/vault`) with quota bar, validation helper, and public-only IPFS pinning
- [x] **Phase 13** — Events (`/events`) & Developer Resources Marketplace (`/marketplace`, financial checkout disabled)
- [x] **Phase 14** — Explainable `Oracle.FeedRanker` & rule-based `Oracle.ContentFilter` with `ai_provider_status/0`
- [x] **Phase 15** — Role-gated Zade Admin Dashboard (`/admin`), DB-backed `AuditVault`, supervised `HealingCore`, tightened `Frontman.CodeEditor`
- [x] **Phase 16** — Settings & Privacy (`/settings`: Profile, Account/Sessions, Privacy/Blocks/Mutes, Appearance, Data Export & Deletion)
- [x] **Phase 17** — Installable PWA (`manifest.webmanifest`, safe static-only `sw.js`, `offline.html`, `logo.svg`)
- [ ] **Phase 18 (Post-CI)** — CI formatting/compilation/test findings resolved (green run #11). Remaining: add PNG PWA icons, wire GitHub OAuth & file `allow_upload`, add nested post comment drawer, project milestone/task UI, WebAuthn passkey management in Settings, community moderation/pinning UI, `.ics` export, VAPID push worker, LiveView tests for remaining routes, and optional `secp256k1` verifier dependency.
