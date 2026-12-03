# penguinm — Agent Repository Guidance

**Precedence**: `~/.claude/rules/*.md` wins on conflict, except explicit repo overrides in `.claude/*.local.md` (`.claude/devops.local.md`). Never edit `CLAUDE.md` directly — put repo overrides in `.claude/{subject}.local.md` and standards in `docs/`.

## Repo Override — Branches, Versions & Tags

Overrides global `devops.md` single-product `release/vX.Y.X` / `vX.Y.Z` rules for this multi-app macro-repo.

- **Release branches (permanent — never delete)**: `{app_or_module_or_core}/release/v{Major}.{Minor}.X`
  - **Shared framework/base** (`packages/`, `shells/`, `platform/`, `tooling/`, root `VERSION`): `core/release/v{Major}.{Minor}.X` (e.g., `core/release/v0.1.X`; legacy `release/v0.1.X` transitions to this pattern).
  - **Individual apps** (`apps/<app>/`, `apps/<app>/VERSION`): `<app>/release/v{Major}.{Minor}.X` (e.g., `elder/release/v0.1.X`, `waddles/release/v0.1.X`, `gazer/release/v0.1.X`, `penguincloud/release/v0.1.X`).
- **Release tags**: `{app_or_core}/v{Major}.{Minor}.{Patch}`
  - **App releases**: `<app>/v{Major}.{Minor}.{Patch}` (e.g., `elder/v0.1.0`, `waddles/v0.1.0`, `gazer/v0.1.0`) — triggers `release-android.yml` to build and ship that single app only.
  - **Base/shared framework releases**: `core/v{Major}.{Minor}.{Patch}` (e.g., `core/v0.1.0`) — shared-library tag (skips Play Store AAB build/upload).
- **Short-lived branches**: `feature|fix|chore|hotfix|docs|refactor/<desc>` branch off the owning `{app_or_core}/release/vX.Y.X` (never `main`) and PR back into that release branch.
- **Main gate**: `{app_or_core}/release/vX.Y.X` → `main` remains user-gated (explicit human review + approval).

## Macro-Repo Architecture & Product Conventions

- **Scope & platforms**: Single Flutter macro-repo (`penguinm`) for all PenguinTech mobile apps; **Android first-class**, iOS sequenced after Android works.
- **Common framework first**: Shared capabilities live in `packages/` (`penguin_core`, `penguin_api`, `penguin_auth`, `penguin_flags`, `penguin_offline`, `penguin_telemetry`, `penguin_ui`, `penguin_update`, `penguin_rasp`, `penguin_ai`, `penguin_diagram_viewer`, `penguin_testing`, `penguin_lints`, `flutter_libs`) and `shells/penguin_app_shell/` — never recreate shared logic per app.

### Product App Roles

| App | Role / Status |
|---|---|
| `apps/elder` | On-call / incident / ticket / alerting triage + prominent Elder AI + resource lookup + read-only static diagrams/flows/streams/CodeRuns |
| `apps/waddles` | Waddles **social** mobile app |
| `apps/gazer` | Waddles **streaming** mobile app (converging onto `shells/penguin_app_shell`) |
| `apps/ruffled` | **On pause** (planned CRM frontend / external ticketing solution) |

### Key Commands & Gates

- **Lint & analysis**: `make lint` (`dart format --set-exit-if-changed .` + `flutter analyze --fatal-infos`)
- **Tests & coverage**: `make test`, `make coverage` (`>=90%` per package, enforced by `tooling/scripts/coverage-gate.sh`)
- **Smoke & pre-commit**: `make smoke-test`, `make pre-commit`
- **Build & version**: `make build-android APP=<app> FLAVOR=<dev|beta|prod> FORMAT=<apk|aab>`, `make version APP=<app>`, `make new-app NAME=<name> PRODUCT=<key> DISPLAY="<Name>"`
- **Mandatory invariants**: exact dependency pins only (no `^`/`~`, verified by `tooling/scripts/check-pins.sh`), `flutter_secure_storage` for tokens, and `PenguinLogger` only (no `print`/`debugPrint`/`developer.log`, verified by `tooling/scripts/check-logging.sh`).
