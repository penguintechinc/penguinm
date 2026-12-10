# penguin_core Consolidation & penguin-libs Flutter Retirement — Design

Date: 2026-12-01 · Status: APPROVED 2026-12-03 · Repo: `penguinm` · Base branch: `release/v0.1.X`

## Intent / Why

- penguinm is the **only** Flutter repo and will stay that way (monorepo decision). Flutter code living in `penguin-libs` is a second home with its own CI, tags and drift risk — remove it.
- The `packages/penguin_*` split (11 packages + `flutter_libs`) was designed for independently-consumed libraries. Every penguin mobile app needs the same foundation, so independent packages add versioning, wiring and import overhead for no consumer benefit. Collapse them into **one `penguin_core` skeleton** every app builds on.

## Current state (verified 2026-12-01)

| Location | Content |
|---|---|
| `penguin-libs/packages/flutter_libs` | Sole Flutter package (~6k LOC, 42 files, 17 tests): Elder theme, forms, login (email/OAuth2+PKCE/OIDC/SAML/MFA/ALTCHA), sidebar, console version. No native code. Tag `flutter-libs-v0.1.0`. CI: `ci.yml` job `build-flutter` (~L194), `publish.yml` job `publish-flutter-libs` (~L418, no real publish). Docs: `docs/flutter-libs/`, `TEST_COVERAGE_REPORT.md`. Working tree has uncommitted edits + CHANGELOG "Unreleased" section. |
| `penguinm@release/v0.1.X` | Root pub workspace. `packages/`: `flutter_libs` (copy), `penguin_api`, `penguin_auth`, `penguin_core` (zero-dep interfaces: TokenProvider, MetricsSink, TraceSink, KnownApps), `penguin_flags`, `penguin_lints`, `penguin_offline`, `penguin_rasp` (freeRASP wrapper), `penguin_telemetry`, `penguin_testing`, `penguin_ui`, `penguin_update`. `shells/penguin_app_shell`. `templates/penguin_app` mason brick. Apps: `gazer`, `penguin_reference`, `penguincloud`. |
| `flutter_libs` consumers in penguinm | root `pubspec.yaml`, `apps/gazer`, `packages/penguin_auth`, `packages/penguin_ui`, `shells/penguin_app_shell`, mason brick, `flutter_libs/example` |

## Goals

1. `penguin-libs` contains zero Flutter/Dart code, CI jobs, or Flutter docs; a pointer to penguinm remains.
2. penguinm's `packages/flutter_libs` reflects the latest penguin-libs state (incl. unreleased edits) **before** penguin-libs deletion — no lost work.
3. One `penguin_core` package containing: former `penguin_core`, `flutter_libs`, `penguin_api`, `penguin_auth`, `penguin_flags`, `penguin_offline`, `penguin_rasp`, `penguin_telemetry`, `penguin_ui`, `penguin_update`.
4. Separate (dev-only) packages remain: `penguin_lints`, `penguin_testing`.
4a. Layout: `packages/{penguin_core,penguin_lints,penguin_testing}` — only three packages remain.
5. Every app, the shell, and the mason brick depend on `penguin_core` (+ dev deps); RASP is active in every app by default.
6. All gates green: analyze, tests, 90%+ coverage, telemetry validation, no-stubs, pre-commit.

## Non-goals

- No behavior changes to auth, telemetry, RASP, etc. — move + rewire only (bugs found → filed, not fixed in this set).
- Not resolving the Flutter version split (workspace 3.44.8 vs gazer 3.47.2).
- Not touching other repos' React/Rust/Python libs in penguin-libs.
- Not deciding RASP app-identity config (tracked in penguinm issue #5).

## Anti-goals (failure even if it "works")

- Deleting from penguin-libs before penguinm has the latest code.
- Compatibility shim packages (`penguin_auth` re-exporting core) left behind — tech debt.
- One giant barrel forcing every file to import everything with no structure.
- RASP silently disabled/no-op in any app (fail-loud rule).

## Approaches considered

| | Shape | Trade-off | Decision |
|---|---|---|---|
| A | Everything (incl. lints/testing) in one `penguin_core` | Simplest, but dev-only code ships in app dependency graph | Rejected |
| **B′** | One `penguin_core` incl. RASP; `penguin_lints` + `penguin_testing` separate | Matches "one skeleton"; dev tooling stays dev-only; every app gets RASP | **Chosen by user** (RASP folded in per user: "rasp should be merged into every app") |
| C | Keep packages; shell is the "core" | Least work; doesn't reduce package overhead | Rejected |

## Design (decided)

**Package layout** — sub-library per former package, barrel on top:

**Location:** stays `packages/` (user OK'd either; my call — Dart convention, matches `client.md`, lints/testing don't move). User's `libs/` alternative was considered and set aside.

```
packages/penguin_core/
  lib/
    penguin_core.dart        # barrel: re-exports all below
    contracts.dart           # former penguin_core interfaces
    widgets.dart             # former flutter_libs
    api.dart  auth.dart  flags.dart  offline.dart
    rasp.dart telemetry.dart ui.dart  update.dart
    src/<area>/...           # former packages' lib/src, one dir per area
  test/<area>/...            # former packages' tests, preserved
packages/penguin_lints/      # unchanged
packages/penguin_testing/    # unchanged location, now depends on penguin_core
```

- Former cross-package imports become intra-package `src/` imports — dependency direction inside core (contracts ← everything else) must be preserved; no new cycles.
- Union of the merged pubspecs' dependencies, each kept at its existing pinned version; conflicting pins → stop and report, do not pick silently.
- Old package dirs **deleted** (git history keeps them); no shims.
- Workspace `pubspec.yaml`, shell, brick, all apps rewired to `penguin_core`.
- In-flight branches/worktrees (`gazer-m2`, `waddles`, `waddlebot`, `feature/gazer-waddles-delta`) are NOT edited by this set; they update imports when they rebase (mechanical) — **my call**, see Open.

**penguin-libs retirement** — separate PR in penguin-libs (its own release branch):

1. Diff penguin-libs `flutter_libs` (HEAD + uncommitted edits, which belong to the user — ask before taking them) vs penguinm copy; port deltas into penguinm first.
2. Then delete `packages/flutter_libs`, `ci.yml` build-flutter job, `publish.yml` publish-flutter-libs job, `docs/flutter-libs/`, Flutter rows in `TEST_COVERAGE_REPORT.md`, `.fvmrc` if Flutter-only.
3. Add a README pointer: "Flutter libraries moved to penguinm `packages/penguin_core`". Keep tag `flutter-libs-v0.1.0` (history).

**Ordering**: (1) sync deltas → (2) consolidate in penguinm (one `refactor/` branch off `release/v0.1.X`) → (3) penguin-libs deletion PR after (2) merges.

## Builder-check resolutions

- **flutter_libs has diverged in both directions** (verified 2026-12-01, `diff -rq`): penguinm's copy has ~20 extra test files and differs in ~45 lib/test files; penguin-libs has `origin/main`, `origin/release/flutter_libs/v0.1.x` (bd9f722) and local `feature/rust-shared-libs` (7667a5f) each touching it. Step 1 is therefore a **reconciliation**, not a copy: for each penguin-libs ref, diff vs the commit penguinm imported from, port penguin-libs-only changes into penguinm; penguinm's own changes win on conflict unless they're the same fix. Report what was ported. The uncommitted-edits question is moot (none under `flutter_libs`).
- **"Zero-dep" core was wrong** — release `penguin_core` depends on `flutter_riverpod` and `shared_preferences`. Decision (my call): `contracts.dart` stays pure Dart with no third-party imports; anything using riverpod/shared_prefs moves to the area that needs it. Direction remains contracts ← all.
- **SDK constraints**: package floor = highest floor among merged packages; workspace 3.44.8 must satisfy it. Not a "conflict" unless no single constraint satisfies all (my call).
- **penguin-libs PR flow**: feature branch → penguin-libs release branch auto-merges when green per org rules; release → main is user-gated as always.
- **penguin_testing**: depends on `penguin_core` (normal dep); `penguin_core` uses `penguin_testing` only as a dev_dependency — allowed by pub, no runtime cycle (my call).

## Left to the builder

- Exact file moves, export lists per sub-library, merging `analysis_options`/CHANGELOGs.
- Test relocation and coverage config for the single package.
- Updating `pre-commit` paths, Makefile targets and CI path filters referencing old package dirs.
- Updating README/CLAUDE.md package docs; `client.md` "(layout PROPOSED)" note → admin repo follow-up (rules are not edited here).

## Open (for user)

- In-flight branches: update them now vs on rebase (my call: on rebase).
- (resolved) RASP iOS config — see RASP policy below.

## RASP policy (user decision 2026-12-01)

- RASP is on in every app; core platform mechanism with opt-out kill-switch flag `{product}.disable-rasp` (unseen/OFF = RASP on).
- iOS with no bundle IDs configured: **release builds fail loud at startup** (refuse to run, logged + OTel error); debug/profile builds warn only. Android unaffected.
- This is the one intentional behavior change in this set (exception to the "move + rewire only" non-goal); needs tests for release-fail / debug-warn / kill-switch paths.
- Every app must configure iOS bundle IDs before its first iOS release; issue #5 (app-identity config) becomes a prerequisite for iOS releases, not for this set.
