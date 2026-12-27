# Project Red — Virtual Engine Backend Reliability & Test Report

**Branch:** `project-red-expansion` (`main` untouched)
**Verified Commit:** `47a6c968ce2a42e9f83ab44f3b57d6b02d535ced`
**Verification Environment:** GitHub Actions (`ubuntu-24.04`, Elixir `1.17.3`, Erlang/OTP `27.2`, PostgreSQL `16-alpine`)

---

## Executive Summary

| Engine | Implemented capabilities | Passed | Failed | Mocked | Dependencies | Readiness |
|---|---|---:|---:|---|---|---|
| **Zade** | `Commander` (10 RPC commands), `DefconController` (levels 1–5 state machine), `PolicyEnforcer` (live policy Agent), `AuditVault` (500-entry ring buffer + `audit_events` PostgreSQL persistence), `TelemetryAggregator`, `HealingCore` (supervisor recovery), `Worker` | 14 | 0 | None (`TelemetryAggregator` tested via synthetic PubSub heartbeats; supervised worker restarts verified directly) | PostgreSQL (`audit_events`), `Red.PubSub`, `Red.Engines.Supervisor` | **Integration verified** *(control-plane DB/PubSub/recovery pass; workers do not yet subscribe to `zade:commands`)* |
| **Ghost** | `Web3State` (EVM address regex, EIP-4361 SIWE builder, passkey/SIWE verifier hook, token gate check), `Pipeline`, `StorageBridge` (SHA-256 digest, Kubo/Pinata `Req` upload, private-content guard), `Engine`, `Worker` | 13 | 0 | `StubVerifier` for `secp256k1` `verify_personal_sign/3`; loopback `:gen_tcp` HTTP stub for Kubo 200/500 responses | `Red.PubSub`, `Red.Zade.PolicyEnforcer`, optional IPFS Kubo/Pinata HTTP, optional Web3 `:signature_verifier` | **Partially implemented** *(`StorageBridge` & `Web3State` work; `Engine.process_action_type/1` is in-memory only and no cryptographic ECDSA library is bundled)* |
| **Keeper** | `Wallet`, `Escrow`, `GasSponsor`, `Monetization`, `Worker` fail-closed guards (`:invalid_amount`, `:finance_disabled`, `:provider_not_configured`) | 4 | 0 | None (intentionally returns honest error tuples without fabricating transactions or ledger rows) | `Application.get_env(:red, :web3)` (`ENABLE_KEEPER_FINANCE`) | **Skeleton** *(fail-closed safety layer only; no blockchain/paymaster/escrow provider implemented)* |
| **Oracle** | `Reputation` (transparent contribution weights, 50-cap, 5 levels, Sybil flag), `FeedRanker` (explainable scoring), `ContentFilter` (rule heuristics + honest AI status), `Achievement` & `ReputationEvent` Ecto persistence, `Worker` | 11 | 0 | None (`ORACLE_AI_PROVIDER=disabled` tested with real config map toggle) | PostgreSQL (`user_achievements`, `reputation_events`, `users`), optional AI provider | **Integration verified** *(off-chain reputation, ranking, rule filtering, and DB persistence verified; external AI unconfigured)* |
| **Sentinel** | `RateLimiter` (ETS fixed-window + live Zade ceiling), `NodeMonitor` (live `Req` IPFS HTTP probe), `ThreatLog` (`AuditVault` integration), `SessionVault` (PostgreSQL token revocation + PubSub/Endpoint disconnect broadcast), `Worker` | 8 | 0 | Loopback `:gen_tcp` HTTP stub for `:online`/`:degraded` HTTP probing | ETS `:red_rate_limit`, PostgreSQL (`user_tokens`), `Red.PubSub`, `RedWeb.Endpoint`, `Red.Zade`, `Red.Ghost.StorageBridge` | **Integration verified** *(security gates & DB revocation verified; `RateLimiter` uses non-atomic ETS RMW and `Worker` is an idle GenServer)* |
| **Frontman** | `Registry` (6 widget definitions), `Compiler` (grid sorting & fallback tree), `Cache` (ETS 600s TTL cache), `CodeEditor` (XSS/directive validator & `--red-*` token serializer), `Layout` & `Widget` Ecto persistence | 9 | 0 | None | ETS `:red_frontman_compiled_cache`, PostgreSQL (`frontman_layouts`, `frontman_widgets`) | **Integration verified** *(SDUI schema validation, compilation, caching, and DB CRUD verified)* |

**Overall totals across isolated engine suites (`mix test test/red/engines/<engine>/`):** `59 tests, 0 failures`.
**Full repository CI suite (`Elixir CI`):** `297 tests, 0 failures` (includes all 59 new engine tests plus legacy `test/red/frontman_test.exs`, `test/red/frontman/code_editor_test.exs`, `test/red/ghost/engine_test.exs`, and application tests).

---

## CI Execution Proof

- **All-Engines Matrix Run (`Engine Backend Tests`, push):**
  [`https://github.com/Sakho115/red/actions/runs/52114498597`](https://github.com/Sakho115/red/actions/runs/52114498597) — **Success** (all 6 engine jobs passed independently)
- **Manual `workflow_dispatch` Run (`engine=Zade`):**
  [`https://github.com/Sakho115/red/actions/runs/52114586943`](https://github.com/Sakho115/red/actions/runs/52114586943) — **Success**
- **Full Repository CI & Production Docker Build (`Elixir CI`):**
  [`https://github.com/Sakho115/red/actions/runs/52114498542`](https://github.com/Sakho115/red/actions/runs/52114498542) — **Success** (`mix format --check-formatted`, `mix compile --warnings-as-errors`, asset build, `297 tests, 0 failures`, idempotent seeds, unused deps check, and Docker release smoke test)

### Per-Engine CI Measurements (Run `52114498597`)

| Engine | ExUnit Result | ExUnit Time | Wall-Clock Test Step Duration | Key Module Coverage (`mix test --cover`) |
|---|---|---:|---:|---|
| **Zade** | `14 tests, 0 failures` | `0.1s` (`0.00s` async, `0.1s` sync) | `958ms` | `AuditEvent` `100.00%`, `DefconController` `96.97%`, `Zade` `85.71%`, `AuditVault` `85.71%`, `PolicyEnforcer` `84.62%`, `TelemetryAggregator` `80.00%`, `Worker` `66.67%`, `HealingCore` `64.29%`, `Commander` `60.00%`, `Engines.Supervisor` `62.50%` |
| **Ghost** | `13 tests, 0 failures` | `0.1s` (`0.00s` async, `0.1s` sync) | `956ms` | `Ghost.Engine` `94.44%`, `Web3State` `88.24%`, `Ghost.Worker` `75.00%`, `StorageBridge` `72.09%`, `Pipeline` `70.59%`, `Red.Ghost` `15.38%` |
| **Keeper** | `4 tests, 0 failures` | `0.07s` (`0.00s` async, `0.07s` sync) | `1085ms` | `Red.Keeper` `100.00%`, `Escrow` `100.00%`, `GasSponsor` `100.00%`, `Monetization` `100.00%`, `Wallet` `100.00%`, `Keeper.Worker` `83.33%` |
| **Oracle** | `11 tests, 0 failures` | `0.1s` (`0.00s` async, `0.1s` sync) | `1224ms` | `Red.Oracle` `100.00%`, `Achievement` `100.00%`, `ContentFilter` `100.00%`, `FeedRanker` `100.00%`, `Reputation` `100.00%`, `ReputationEvent` `100.00%`, `Oracle.Worker` `83.33%` |
| **Sentinel** | `8 tests, 0 failures` | `0.1s` (`0.00s` async, `0.1s` sync) | `833ms` | `Red.Sentinel` `100.00%`, `NodeMonitor` `100.00%`, `ThreatLog` `100.00%`, `RateLimiter` `81.82%`, `SessionVault` `72.73%`, `Sentinel.Worker` `50.00%` |
| **Frontman** | `9 tests, 0 failures` | `0.1s` (`0.07s` async, `0.04s` sync) | `913ms` | `Layout` `100.00%`, `Registry` `100.00%`, `Widget` `100.00%`, `Compiler` `94.12%`, `CodeEditor` `86.67%`, `Red.Frontman` `73.08%`, `Cache` `66.67%` |

*(Note: `mix test --cover` returns exit code `3` when total whole-app coverage across all `lib/` modules is below ExUnit's default `90%` threshold, which is expected when running one engine directory in isolation. CI treats ExUnit failures strictly via `mix test --trace` and prints module coverage without failing on global repo threshold.)*

---

## Architecture Inspection & Capability Matrix

### 1. Zade (`lib/red/engines/zade.ex`, `lib/red/engines/zade/*.ex`)
- **Purpose:** Control-plane administration, DEFCON threat state machine, global live policy store, immutable audit ring buffer + PostgreSQL `audit_events` sink, telemetry aggregation, and OTP worker recovery.
- **Process Placement:** `AuditVault`, `PolicyEnforcer`, `DefconController`, `TelemetryAggregator`, `HealingCore`, and `Worker` start directly in `Red.Application`. Data-plane workers sit under `Red.Engines.Supervisor`.
- **Implemented:** `PolicyEnforcer` Agent (`push/3`, `get/1`, `all/0`, `reset_to_defaults/1`), `DefconController` GenServer (`1..5`), `Commander` (`10` commands with payload validation), `AuditVault` (500-entry ring buffer + `AuditEvent` DB writes), `TelemetryAggregator`, `HealingCore` (`30s` periodic scan + manual `scan_all/0` invoking `Red.Engines.Supervisor.restart_worker/1`).
- **Architectural Gaps Found:**
  1. `DefconController` broadcasts `{:policy_update, ...}` onto `"zade:commands"`, **but neither `PolicyEnforcer` nor any data-plane worker subscribes to `"zade:commands"`**. Raising DEFCON to `1` does not automatically update `PolicyEnforcer.get(:ghost_writes)` or `:rate_limit_ceiling`.
  2. Data-plane workers do not emit periodic heartbeats onto `"zade:telemetry"`, so `TelemetryAggregator` remains at `:initializing` unless `HealingCore` restarts a crashed worker or another caller publishes `{:engine_heartbeat, ...}`.
  3. `HealingCore` scans `{Ghost, Oracle, Keeper, Sentinel}.Worker` but omits `Red.Frontman.Cache`, even though `Red.Engines.Supervisor` supervises all five.
  4. `AuditVault.persist_async/1` spawns an unsupervised fire-and-forget `Task.start` which can hit sandbox checkout teardown warnings if invoked in short-lived async contexts.

### 2. Ghost (`lib/red/engines/ghost.ex`, `lib/red/engines/ghost/*.ex`)
- **Purpose:** Web3 identity verification boundary (SIWE + verified passkey flag), token-gating evaluation, composable action pipeline, IPFS Kubo/Pinata pinning bridge, and async worker execution.
- **Implemented:** `Web3State.valid_eth_address?/1`, `build_siwe_message/3`, `verify_session/1` (fails closed with `:signature_verifier_not_configured` if `:signature_verifier` is unset), `evaluate_gate/2`, `Pipeline.run_pipeline/2`, `StorageBridge.compute_sha256/1`, `compute_cid/1`, `pin_content/2` (blocks `:private` visibility, executes real `Req.post/2` against Kubo `/api/v0/add` or Pinata `/pinning/pinFileToIPFS`), `gateway_url_for/1`.
- **Partially Implemented / Placeholder:**
  1. `Ghost.Engine.process_action_type/1` creates synthetic in-memory maps (`"create_post"` returns a non-persisted map with a ULID, `"react"` returns static `%{count: 1}`) rather than writing to PostgreSQL.
  2. No cryptographic `secp256k1` signature recovery library is installed; SIWE verification relies on a configured `:signature_verifier` module.

### 3. Keeper (`lib/red/engines/keeper.ex`, `lib/red/engines/keeper/*.ex`)
- **Purpose:** Future Web3 wallet transfer, escrow, ERC-4337 paymaster sponsorship, and creator monetization boundary.
- **Implemented:** Parameter guards (`:invalid_amount`, `is_map/1`, `is_binary/1`) and fail-closed flag checks (`:finance_disabled` by default; `:provider_not_configured` even when `ENABLE_KEEPER_FINANCE=true`).
- **Placeholder / Missing:** No blockchain RPC client, smart contract ABI bindings, custody integration, or settlement provider exists. All financial operations cleanly refuse execution rather than simulating transactions.

### 4. Oracle (`lib/red/engines/oracle.ex`, `lib/red/engines/oracle/*.ex`, `lib/red/oracle/*.ex`)
- **Purpose:** Contribution-based developer reputation, explainable feed ranking, rule-based safety scanning, and PostgreSQL achievement & reputation event tracking.
- **Implemented:** `Reputation.calculate_breakdown/1` (capped participation, 5 levels `Beginner`–`Architect`, normalized `0.0..1.0`, `is_sybil?/1`), `FeedRanker.rank_posts/2` (interest match, engagement, recency decay, human-readable `:rank_reasons`), `ContentFilter.evaluate_content/1` (phishing domains, seed-phrase solicitation, uppercase spam) & `ai_provider_status/0`, DB queries/inserts for `Achievement` (`[user_id, slug]` idempotency) and `ReputationEvent`, async `Oracle.Worker`.
- **Not Implemented:** External LLM/AI classification client (explicitly reports `%{configured?: false, provider: :rule_based_only}`).

### 5. Sentinel (`lib/red/engines/sentinel.ex`, `lib/red/engines/sentinel/*.ex`)
- **Purpose:** Rate limiting, IPFS node probing, security threat logging, and session revocation.
- **Implemented:** `RateLimiter.check_rate/3` backed by ETS `:red_rate_limit` + `PolicyEnforcer`, `NodeMonitor.audit_nodes/0` via `Req.get/2`, `ThreatLog.record_threat/2` forwarding to `AuditVault`, `SessionVault.revoke_session/1` deleting PostgreSQL `user_tokens` (`:session`) and broadcasting disconnects over `Red.PubSub` (`"sentinel:revocations"`) & `RedWeb.Endpoint`.
- **Architectural Gaps Found:**
  1. `RateLimiter` uses non-atomic `:ets.lookup` + `:ets.insert` rather than `:ets.update_counter/4`, making concurrent calls near the ceiling susceptible to read-modify-write races.
  2. `Sentinel.Worker` is an idle `GenServer` that does not schedule periodic node health checks or expired rate-limit bucket pruning.

### 6. Frontman (`lib/red/engines/frontman.ex`, `lib/red/engines/frontman/*.ex`)
- **Purpose:** Server-driven UI (SDUI) layout catalog, compilation, ETS caching, HTML/CSS security filtering, and PostgreSQL persistence.
- **Implemented:** `Registry` (6 canonical widget definitions), `Compiler` (widget normalization, grid defaults, fallback layout), `Cache` (ETS `:red_frontman_compiled_cache`, 600s TTL), `CodeEditor` (regex rejection of `<script>`, `<iframe>`, `on*=`, `javascript:`, `<% %>`, 50KB limit, CSS sanitization, `--red-*` token allowlist), Ecto schemas `Layout` and `Widget`, and `Red.Frontman` CRUD/compile entrypoint.

---

## Confirmed Engine Defects Fixed

Four genuine runtime/consistency defects were identified during inspection and fixed cleanly without altering public contracts or masking architectural gaps:

1. [`lib/red/engines/zade/audit_vault.ex`](file:///home/focus/red/red/lib/red/engines/zade/audit_vault.ex): Guarded `stringify_val/1` for structs (`DateTime`, schema structs) before `is_map/1` so `persist_async/1` does not raise `Protocol.UndefinedError`, and handled non-positive limits in `recent/1`.
2. [`lib/red/engines/ghost/worker.ex`](file:///home/focus/red/red/lib/red/engines/ghost/worker.ex): Forwarded `Map.get(task, :user_session, %{})` in `handle_cast({:dispatch, ...})` instead of dropping `user_session` and causing every async dispatch to fail authentication.
3. [`lib/red/engines/oracle/feed_ranker.ex`](file:///home/focus/red/red/lib/red/engines/oracle/feed_ranker.ex): Added `nil`-safe guards for `user_profile[:interests]`, `post[:hashtags]`, engagement counts, `:author_trust_score`, and `:age_hours` so `nil` Ecto fields never raise `Protocol.UndefinedError` or `ArithmeticError`.
4. [`lib/red/engines/frontman.ex`](file:///home/focus/red/red/lib/red/engines/frontman.ex) & [`lib/red/engines/frontman/compiler.ex`](file:///home/focus/red/red/lib/red/engines/frontman/compiler.ex): Normalized keys in `Frontman.create_widget/2` to prevent mixed-key `Ecto.CastError` on atom-key maps, and used `Map.get(&1, :position, 0)` when sorting widgets in `Compiler.compile_layout/1`.

---

## Running Engine Suites Independently

### ExUnit Commands

```bash
mix test test/red/engines/zade/
mix test test/red/engines/ghost/
mix test test/red/engines/keeper/
mix test test/red/engines/oracle/
mix test test/red/engines/sentinel/
mix test test/red/engines/frontman/
```

Each engine folder separates isolated unit tests (`unit_test.exs` / `worker_test.exs`) from PostgreSQL/PubSub integration tests (`integration_test.exs`).

### Safe Manual Invocation (`mix run` / `iex -S mix`) & Observed CI Outputs

All examples below were executed verbatim during GitHub Actions run `52114498597` (`MIX_ENV=test` with `Ecto.Adapters.SQL.Sandbox.mode(Red.Repo, :auto)` where database access occurs):

#### Zade
```bash
mix run -e 'Ecto.Adapters.SQL.Sandbox.mode(Red.Repo, :auto); IO.inspect(%{defcon: Red.Zade.defcon_status(), commands: Red.Zade.list_commands(), policy_ghost_writes: Red.Zade.get_policy(:ghost_writes)}, label: "zade_sample")'
```
Observed output:
```elixir
zade_sample: %{
  commands: [:flush_all_caches, :rebuild_feed_index, :ban_wallet, :unban_wallet,
   :set_royalty_split, :revoke_all_sessions, :trigger_defcon, :push_policy,
   :restart_engine, :broadcast_announcement],
  defcon: :nominal,
  policy_ghost_writes: :enabled
}
```

#### Ghost
```bash
mix run -e 'IO.inspect(%{valid_eth: Red.Ghost.valid_eth_address?("0x1111111111111111111111111111111111111111"), ipfs: Red.Ghost.ipfs_status(), cid: Red.Ghost.compute_cid(%{hello: "red"})}, label: "ghost_sample")'
```
Observed output:
```elixir
ghost_sample: %{
  ipfs: %{
    provider: :unconfigured,
    gateway_url: "https://ipfs.io/ipfs",
    configured?: false
  },
  valid_eth: true,
  cid: "sha256:7fa8c698aefa8cdcf6173572320aab888efef85acb1dc96bcb755a08f496b0b2"
}
```

#### Keeper
```bash
mix run -e 'IO.inspect(%{transfer: Red.Keeper.transfer("0x1", "0x2", 10), bad_amount: Red.Keeper.tip_creator("0x1", "0x2", -1), escrow: Red.Keeper.create_escrow("0x1", "0x2", 5)}, label: "keeper_sample")'
```
Observed output:
```elixir
keeper_sample: %{
  transfer: {:error, :finance_disabled},
  bad_amount: {:error, :invalid_amount},
  escrow: {:error, :finance_disabled}
}
```

#### Oracle
```bash
mix run -e 'IO.inspect(%{reputation: Red.Oracle.reputation_breakdown(%{verified_projects: 2, helpful_answers: 3, verified_passkey: true}), filter_clean: Red.Oracle.evaluate_content("Hello Phoenix"), filter_phish: Red.Oracle.evaluate_content("Visit phish-wallet.xyz"), ai_status: Red.Oracle.ai_provider_status()}, label: "oracle_sample")'
```
Observed output:
```elixir
oracle_sample: %{
  reputation: %{
    total: 90,
    level: "Builder",
    factors: %{
      verified_projects: 50,
      helpful_answers: 30,
      accepted_contributions: 0,
      peer_endorsements: 0,
      community_participation: 0,
      verified_achievements: 0,
      passkey_security: 10
    },
    normalized: 0.36,
    weights: %{
      verified_projects: 25,
      helpful_answers: 10,
      accepted_contributions: 15,
      peer_endorsements: 8,
      community_participation: 3,
      verified_achievements: 20,
      passkey_security: 10
    }
  },
  filter_clean: {:ok, :clean},
  filter_phish: {:flagged, :phishing_detected},
  ai_status: %{provider: :rule_based_only, configured?: false}
}
```

#### Sentinel
```bash
mix run -e 'IO.inspect(%{rate1: Red.Sentinel.check_rate("smoke:key", 2), rate2: Red.Sentinel.check_rate("smoke:key", 2), rate3: Red.Sentinel.check_rate("smoke:key", 2), nodes: Red.Sentinel.audit_nodes()}, label: "sentinel_sample")'
```
Observed output:
```elixir
sentinel_sample: %{
  nodes: %{
    status: :unconfigured,
    provider: :unconfigured,
    audited_at: ~U[2026-12-27 13:19:51Z],
    ipfs_gateway: %{
      status: :degraded,
      host: "ipfs.io",
      latency_ms: 172,
      http_status: 521
    },
    ipfs_primary: %{status: :unconfigured, host: nil, latency_ms: nil}
  },
  rate1: {:ok, :allowed},
  rate2: {:ok, :allowed},
  rate3: {:error, :rate_limited}
}
```

#### Frontman
```bash
mix run -e 'Ecto.Adapters.SQL.Sandbox.mode(Red.Repo, :auto); IO.inspect(%{widget_count: map_size(Red.Frontman.registered_widgets()), xss_check: Red.Frontman.CodeEditor.validate_template("<script>alert(1)</script>"), layout_fallback: Red.Frontman.generate_layout("nonexistent") |> Map.take([:type, :title, :grid_cols])}, label: "frontman_sample")'
```
Observed output:
```elixir
frontman_sample: %{
  widget_count: 6,
  xss_check: {:error,
   "Unsafe markup or script execution is prohibited in Frontman templates. Use validated schema widgets instead."},
  layout_fallback: %{
    type: "four_pane",
    title: "Red Web3 Social Command",
    grid_cols: 12
  }
}
```
