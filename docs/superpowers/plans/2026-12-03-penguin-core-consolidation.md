# penguin_core Consolidation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fold 10 Flutter packages (incl. `flutter_libs`) into one `penguin_core`, make RASP always-on with an opt-out kill switch, and retire Flutter from penguin-libs.

**Architecture:** Mechanical `git mv` of each package into an area under `packages/penguin_core/lib/src/<area>/` with one public library per area plus a barrel; consumers rewired by import rewrite; one intentional behavior change (RASP default-on). penguin-libs deletion is a separate PR after penguinm merges.

**Tech Stack:** Flutter 3.44.8 / Dart ≥3.12.2 pub workspace, melos, riverpod 3.4.3, freerasp 8.2.2, toolchain image `penguinm/flutter-android:local`.

**Spec:** `docs/superpowers/specs/2026-12-01-penguin-core-consolidation-design.md`

## Global Constraints

- Base: `release/v0.1.X`; branch `refactor/penguin-core-consolidation` in worktree `.worktrees/penguin-core-consolidation`.
- Area map (old package → area / public library):
  `penguin_core`→`contracts` · `flutter_libs`→`widgets` · `penguin_api`→`api` · `penguin_auth`→`auth` · `penguin_flags`→`flags` · `penguin_offline`→`offline` · `penguin_rasp`→`rasp` · `penguin_telemetry`→`telemetry` · `penguin_ui`→`ui` · `penguin_update`→`update` · plus a new `state` area (old `penguin_core` Riverpod/shared_preferences wiring: `AppConfigController`, `KeyValueStore`, providers — approved 2026-12-03); barrel hides `Unknown` from `update`.
- Remaining packages: `packages/penguin_core`, `packages/penguin_lints`, `packages/penguin_testing`. No shim packages.
- Every third-party dep keeps its exact existing pin (all already agree: riverpod 3.4.3, http 1.6.0, shared_preferences 2.5.5, mocktail 1.0.5, …). A disagreeing pin → STOP and report.
- `contracts` imports no third-party package except `package:flutter`/`package:meta`; anything in old `penguin_core` using riverpod or shared_preferences moves to the area that owns it.
- SDK constraints: `sdk: '>=3.12.2 <4.0.0'`, `flutter: '>=3.44.8'`.
- Kill-switch flag key: `${productKey}.disable-rasp` (unseen/OFF = RASP on).
- Every class/function keeps or gains a 2–3 line doc comment; 90%+ coverage; `make pre-commit` green.
- Toolchain: all flutter/dart commands via make targets (they run in the toolchain image); `make docker-build` first if the image is missing (check `docker images penguinm/flutter-android`).

## Review Focus

1. Barrel name collisions — two areas exporting the same identifier → `flutter analyze` "ambiguous export"; must be resolved by `hide`/rename, never by dropping an export silently. Test: Task 2 step "analyze barrel".
2. Debug/emulator builds with RASP now default-on — freeRASP flags emulators/debuggers; dev builds must not hard-terminate. Test in Task 4 (`debug build reports threat without terminating`).
3. iOS release build without bundle IDs must refuse to start (not silently skip). Task 4 test.
4. Flag server unreachable at first launch → unseen `disable-rasp` → RASP ON. Task 4 test.
5. Tests importing another package's `src/` (e.g. `penguin_telemetry/src/otlp_json.dart`, 7 uses) — must be rewritten to `penguin_core/src/telemetry/...`, not left to resolve via stale lockfile. Task 3 grep gate.

---

### Task 0: Worktree + docs

**Files:** Create `docs/superpowers/specs/2026-12-01-penguin-core-consolidation-design.md`, `docs/superpowers/plans/2026-12-03-penguin-core-consolidation.md` (copy from session scratchpad); add `docs/screenshots/gazer/status-panel-tablet.png` (from `feature/gazer-waddles-delta` commit `84918dc`).

- [ ] Create worktree off `origin/release/v0.1.X` (github-ops / `using-git-worktrees`), push branch.
- [ ] Copy spec + plan; `git checkout 84918dc -- docs/screenshots/gazer/status-panel-tablet.png`.
- [ ] Commit `docs: penguin_core consolidation spec + plan; port gazer tablet screenshot`; push.

### Task 1: Reconcile flutter_libs with penguin-libs

**Files:** Modify `packages/flutter_libs/**` only.

- [ ] Find the penguin-libs commit penguinm imported from (`git log --format=%B origin/release/v0.1.X -- packages/flutter_libs`, else nearest by tree similarity) → `BASE`.
- [ ] For each penguin-libs ref `origin/main`, `origin/release/flutter_libs/v0.1.x`, `feature/rust-shared-libs`: `git -C ~/code/penguin-libs diff BASE..REF -- packages/flutter_libs` → port penguin-libs-only hunks; penguinm wins conflicts unless same fix. Skip `pubspec.lock`, `.version`, `.gitignore`.
- [ ] Run `make test` (flutter_libs) → PASS. Commit `chore(flutter_libs): port penguin-libs deltas (<refs>)` with a ported-hunks list in the body. If nothing to port, record that in the PR body instead.

### Task 2: Assemble penguin_core

**Files:**
- Move: `packages/<old>/lib/src/**` → `packages/penguin_core/lib/src/<area>/**`; `packages/<old>/test/**` → `packages/penguin_core/test/<area>/**`; `packages/flutter_libs/example` → `packages/penguin_core/example`.
- Create: `packages/penguin_core/lib/{contracts,widgets,api,auth,flags,offline,rasp,telemetry,ui,update}.dart` (each = the old package's public library contents, exports retargeted to `src/<area>/`); rewrite `lib/penguin_core.dart` as barrel exporting all ten.
- Modify: `packages/penguin_core/pubspec.yaml` (union deps, drop intra-workspace deps, dev_deps `penguin_lints`, `penguin_testing`, `mocktail: 1.0.5`, `flutter_test`), merged `CHANGELOG.md`/`README.md`; delete the nine old package dirs.

**Interfaces:** Produces `package:penguin_core/<area>.dart` for each area and `package:penguin_core/penguin_core.dart` (barrel). Internal imports: `package:penguin_<x>/src/Y.dart` → `package:penguin_core/src/<area>/Y.dart`.

- [ ] `git mv` everything per area map (preserve history).
- [ ] Rewrite intra-core imports (sed over `packages/penguin_core`): `package:penguin_<x>/penguin_<x>.dart`→`package:penguin_core/<area>.dart`, `package:flutter_libs/flutter_libs.dart`→`package:penguin_core/widgets.dart`, `package:penguin_<x>/src/`→`package:penguin_core/src/<area>/`.
- [ ] Move riverpod/shared_preferences users out of `src/contracts/` into their owning area; `grep -rE "package:(flutter_riverpod|shared_preferences)" lib/src/contracts` → 0 lines.
- [ ] Analyze barrel: `make lint` → 0 issues. Resolve ambiguous exports with `hide`, list them in the commit body.
- [ ] `make test` for penguin_core → all moved tests pass (count must equal sum of the ten old packages' test counts; print both).
- [ ] Commit `refactor(core): merge 9 packages + flutter_libs into penguin_core`.

### Task 3: Rewire consumers + tooling

**Files:** root `pubspec.yaml` (workspace members) + melos config; `packages/penguin_testing/{pubspec.yaml,lib/**}`; `shells/penguin_app_shell/**`; `apps/{gazer,penguin_reference,penguincloud}/**`; `templates/penguin_app/__brick__/**`; `tooling/otlp_sink/pubspec.yaml`; `tooling/scripts/{check-logging.sh,coverage-gate.sh,README.md}`; `.github/workflows/*` path filters; `.pre-commit-config.yaml`; `README.md`, `CLAUDE.md`, `apps/README.md`, `packages/*/README.md`.

- [ ] Same import rewrite as Task 2 across all consumers; replace pubspec deps on any removed package with `penguin_core:` (workspace).
- [ ] Gate: `git grep -nE "package:(flutter_libs|penguin_(api|auth|flags|offline|rasp|telemetry|ui|update))/" -- . ':!docs/superpowers'` → 0 lines; `git grep -nE "packages/(flutter_libs|penguin_(api|auth|flags|offline|rasp|telemetry|ui|update))"` → 0 lines outside `docs/superpowers`.
- [ ] check-logging.sh allowlist paths → `packages/penguin_core/lib/src/{contracts/console_logger.dart,widgets/console_version/version_logger.dart,widgets/form_modal_builder/sanitized_logger.dart}`; coverage-gate comments → `packages/penguin_core/example`.
- [ ] `make bootstrap && make lint && make smoke-test` → PASS (print telemetry log/metric counts).
- [ ] `make new-app NAME=tmp_probe PRODUCT=probe DISPLAY=Probe` in a scratch copy → generated app analyzes clean; delete it.
- [ ] Commit `refactor: rewire workspace, shell, apps, brick and tooling to penguin_core`.

### Task 4: RASP always-on

**Files:** Modify `shells/penguin_app_shell/lib/src/{app_manifest.dart,bootstrap.dart}`, `packages/penguin_core/lib/src/rasp/{freerasp_engine.dart,rasp_guard.dart}`, `apps/penguin_reference/lib/manifest.dart`, brick manifest; Test `shells/penguin_app_shell/test/rasp_default_on_test.dart`, `packages/penguin_core/test/rasp/ios_config_test.dart`.

**Interfaces:** `RaspPolicy({bool enabled = true, int minAndroidSdk = 24})`; flag key `'${manifest.productKey}.disable-rasp'`; `RaspConfigError implements Exception` thrown by `FreeraspEngine` config build when `Platform.isIOS && kReleaseMode && bundleIds.isEmpty`.

- [ ] Failing tests (fake `RaspEngine`, fake flags):
  - `rasp starts when disable flag unseen` → engine.start called once.
  - `rasp skipped when disable-rasp ON` → not started; one warn log + metric `rasp.disabled` =1.
  - `ios release with empty bundleIds throws RaspConfigError` and bootstrap surfaces it (app does not start, OTel error log emitted).
  - `ios debug with empty bundleIds warns and starts android-only config`.
  - `debug build reports threat without terminating` → terminate callback not invoked, metric emitted.
- [ ] Run → FAIL. Implement: default `enabled = true`; replace `${productKey}.rasp` opt-in gate with `${productKey}.disable-rasp` opt-out; release-only terminate (preserve current behavior if already so).
- [ ] Run → PASS; `make coverage` ≥90%.
- [ ] Commit `feat(rasp): always-on RASP with disable-rasp kill switch; iOS release fails loud without bundle IDs`.

### Task 5: Full gate + PR

- [ ] `make pre-commit` → all stages pass; record counts (tests, coverage %, telemetry records).
- [ ] `make build-android APP=penguin_reference FLAVOR=dev FORMAT=apk` → APK produced.
- [ ] PR → `release/v0.1.X` (assignee PenguinzTech, body: summary, ported-hunks list, behavior change note, in-flight branches rebase note for #8/#9). Auto-merge when green.

### Task 6: Retire Flutter from penguin-libs (after Task 5 merges)

**Repo:** `/home/penguin/code/penguin-libs`, branch `chore/retire-flutter-libs` off its active release/dev base (ask github-ops which base Flutter work targets; `release/flutter_libs/v0.1.x` is a candidate).

- [ ] Delete `packages/flutter_libs/`, `ci.yml` job `build-flutter`, `publish.yml` job `publish-flutter-libs` (+ `flutter-libs-v*` trigger), `docs/flutter-libs/`, Flutter rows in `TEST_COVERAGE_REPORT.md`, `.fvmrc` iff Flutter-only, Flutter mentions in `PACKAGE_PUBLISHING_STATUS.md`.
- [ ] README: "Flutter libraries moved to penguinm `packages/penguin_core`." Keep tag `flutter-libs-v0.1.0`.
- [ ] `git grep -niE "flutter_libs|flutter" -- ':!CHANGELOG*'` → only the README pointer. actionlint passes.
- [ ] PR (assignee PenguinzTech); release → main stays user-gated.
