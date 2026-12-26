# Project Red — Cloud DevContainer & Manual Browser Testing Guide

> [!NOTE]
> Automated CI (`mix test` across ExUnit & LiveViewTest) validates server behavior against PostgreSQL 16 on GitHub Actions. Live desktop/mobile browser rendering and interactive visual checks must be executed manually against a running Phoenix server using this DevContainer setup.

## 1. Environment Setup (DevContainer / Cloud Workspace)

You do **not** need Elixir, Erlang, or PostgreSQL installed on your host laptop. Use VS Code Dev Containers, GitHub Codespaces, or Docker Compose via `.devcontainer/`:

```bash
# Option A: Open repository in VS Code Dev Containers / GitHub Codespaces
# .devcontainer/devcontainer.json automatically builds Elixir 1.17.3 + OTP 27 + Postgres 16
# and executes `postCreateCommand: "mix setup"`.

# Option B: Launch directly with Docker Compose
docker compose -f .devcontainer/docker-compose.yml up -d --build
docker compose -f .devcontainer/docker-compose.yml exec app mix setup
```

### Database & Idempotent Seed Verification

`mix setup` executes:

```bash
mix deps.get
mix ecto.create
mix ecto.migrate
mix run priv/repo/seeds.exs
mix assets.setup
mix assets.build
```

You can re-run `mix run priv/repo/seeds.exs` at any time without duplicating records.

### Start Phoenix Server & Forward Port 4000

Inside the container:

```bash
PHX_BIND_IP=0.0.0.0 mix phx.server
```

(`PHX_BIND_IP=0.0.0.0` is preconfigured in `.devcontainer/docker-compose.yml`; port `4000` is auto-forwarded in `.devcontainer/devcontainer.json`.)

---

## 2. Seeded Test Accounts

All seeded accounts are pre-verified, onboarded, and require **no** crypto wallet:

| Role | Email | Username | Password | Use Case |
| --- | --- | --- | --- | --- |
| Admin | `admin@red.dev` | `red_admin` | `Password123!` | Admin dashboard, moderation, announcements, governance |
| Developer A | `alice@red.dev` | `alice_dev` | `Password123!` | Owns `OpenTelemetry Elixir Exporter` & `Elixir & BEAM Builders` |
| Developer B | `bob@red.dev` | `bob_dev` | `Password123!` | Applicant, Q&A author, polls, messaging partner |

---

## 3. Exact Browser Testing URLs

| Feature Area | URL |
| --- | --- |
| Public Landing Page | `http://localhost:4000/landing` |
| Health Check Endpoint | `http://localhost:4000/health` |
| Sign Up / Sign In | `http://localhost:4000/sign-up`, `http://localhost:4000/sign-in` |
| Onboarding Flow | `http://localhost:4000/onboarding` |
| Social Home Feed | `http://localhost:4000/` |
| Single Post Permalink | `http://localhost:4000/posts/<post_id>` |
| Developer Profile | `http://localhost:4000/u/alice_dev` |
| Projects Workspace | `http://localhost:4000/projects` |
| Technical Q&A Discussions | `http://localhost:4000/threads` |
| Communities & Real-time Chat | `http://localhost:4000/s/<server_id>`, `http://localhost:4000/dms` |
| Explore & Discovery | `http://localhost:4000/explore` |
| Global Search | `http://localhost:4000/search` |
| Opportunities & Marketplace | `http://localhost:4000/opportunities`, `http://localhost:4000/marketplace` |
| Events & Hackathons | `http://localhost:4000/events` |
| File Vault | `http://localhost:4000/vault` |
| Optional Web3 & Credentials | `http://localhost:4000/wallet` |
| Off-Chain Governance | `http://localhost:4000/governance` |
| Notifications Center | `http://localhost:4000/notifications` |
| Account, Privacy & Data Settings | `http://localhost:4000/settings` |
| Zade Admin Dashboard | `http://localhost:4000/admin` |

---

## 4. Interactive Acceptance Checklist

Verify each scenario interactively on both **desktop (`1280x800`)** and **mobile (`375x812`)** viewports (checking no horizontal scrollbars, dark/light theme readability, and accessible keyboard focus):

1. **[ ] Registration, Login & Profile Onboarding:**
   - Visit `/landing` -> `/sign-up`, register a fresh user with password or passwordless OTP, verify `POST /sign-in`, complete `/onboarding` without linking any wallet, then inspect `/u/<username>`.
   - **Negative check:** Attempt weak password (<8 chars) or taken username (`alice_dev`) and verify clear inline error messages.
2. **[ ] Social Feed & Engagement:**
   - Sign in as `alice@red.dev`, switch feed tabs (`For You`, `Following`, `Latest`, `Trending`, `Build Logs`), create a post, reply to a comment, toggle reaction, repost, and bookmark.
3. **[ ] Real-time 1:1 Direct Messaging & Communities:**
   - Open `alice@red.dev` in normal browser and `bob@red.dev` in Incognito/private window.
   - Exchange messages in `/dms` and in `Elixir & BEAM Builders` `#general`; confirm real-time delivery, edit, reaction, and pin actions.
   - **Negative check:** Verify unauthenticated/non-member cannot open private/restricted channel URLs.
4. **[ ] Developer Projects & RBAC:**
   - Visit `/projects` as `alice@red.dev`, open `OpenTelemetry Elixir Exporter`, add a milestone/task, publish an announcement, and review `bob@red.dev`'s pending collaboration request.
   - **Negative check:** Sign in as `bob@red.dev` and verify non-owner cannot edit/delete Alice's project or view `Internal Benchmark Suite`.
5. **[ ] Technical Discussions & Accepted Answers:**
   - Visit `/threads` as `bob@red.dev`, create a question with a code block, reply from `alice@red.dev`, and verify only thread author (`bob_dev`) sees/uses `Accept Answer`.
6. **[ ] Opportunities, Events & Governance:**
   - Visit `/opportunities`, save a listing and submit an application; visit `/events`, toggle RSVP and download `.ics`; visit `/governance`, cast a vote and verify duplicate vote prevention.
7. **[ ] Vault & Optional Web3 (`/vault` & `/wallet`):**
   - Upload a small `.md` file in `/vault`, click `Verify Integrity` (SHA-256), upload v2, and confirm private files cannot be queued for public IPFS pinning.
   - Visit `/wallet`, generate a SIWE challenge, confirm honest unconfigured/verifier status without private-key/seed fields.
8. **[ ] Admin & Moderation (`/admin`):**
   - Attempt `/admin` as `alice@red.dev` -> confirm redirect to `/`.
   - Open `/admin` as `admin@red.dev`, publish a system announcement, review Bob/Alice reports, remove reported content, and inspect appeal resolution + Oban monitor.
9. **[ ] Settings, Privacy, Block/Mute & Account Export (`/settings`):**
   - Toggle Dark/Light/System theme (`appearance` tab), submit an appeal (`data` tab), trigger JSON account export.
10. **[ ] Progressive Web App & Reconnect Banner:**
    - Inspect DevTools -> Application -> Manifest (`/manifest.webmanifest`), confirm `192x192` & `512x512` icons load (`200 OK`) and Service Worker registers cleanly.
    - Toggle network Offline in DevTools: verify `/offline.html` fallback for offline navigation and visible LiveView reconnect banner rather than silent failure.
