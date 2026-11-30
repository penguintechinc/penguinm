# penguinm — Agent Repository Guidance

**Precedence**: `~/.claude/rules/*.md` wins on conflict, except explicit repo overrides in `.claude/*.local.md` (`.claude/devops.local.md`). Never edit `CLAUDE.md` directly — put repo overrides in `.claude/{subject}.local.md` and standards in `docs/`.

## Repo Override — Branches, Versions & Tags (`penguinm` Only)

Overrides global `devops.md` single-product `release/vX.Y.X`, short-lived branch, and `vX.Y.Z` rules **for this multi-app macro-repo only**:

- **Release branches (permanent — never delete)**: `{app_or_core}/release/v{Major}.{Minor}.X`
  - **Shared framework/base** (`packages/`, `shells/`, `platform/`, `tooling/`, root `VERSION`): `core/release/v{Major}.{Minor}.X` (e.g., `core/release/v0.1.X`; legacy `release/v0.1.X` transitions to this pattern).
  - **Individual apps** (`apps/<app>/`, `apps/<app>/VERSION`): `<app>/release/v{Major}.{Minor}.X` (e.g., `waddles/release/v0.1.X`, `waddlebot/release/v0.1.X`, `gazer/release/v0.1.X`, `elder/release/v0.1.X`, `penguincloud/release/v0.1.X`).
- **Short-lived branches**: `{app_or_core}/{type}/<short-desc>` where `<type>` is `feature|fix|chore|hotfix|docs|refactor` (e.g., `waddles/feature/waddlebot-app`, `waddlebot/fix/chat-cursor`, `core/chore/bump-pins`) — branch off and PR back into the owning `{app_or_core}/release/v{Major}.{Minor}.X` (never `main`).
- **Release tags / GitHub releases**: `{app_or_core}/v{Major}.{Minor}.{Patch}`
  - **App releases**: `<app>/v{Major}.{Minor}.{Patch}` (e.g., `waddlebot/v0.1.0`, `waddles/v0.1.0`, `gazer/v0.1.0`, `elder/v0.1.0`) — triggers `release-android.yml` to build and ship that single app only.
  - **Base/shared framework releases**: `core/v{Major}.{Minor}.{Patch}` (e.g., `core/v0.1.0`) — shared-library tag (skips Play Store AAB build/upload).
- **Main gate**: `{app_or_core}/release/vX.Y.X` → `main` remains user-gated (explicit human review + approval).

## Macro-Repo Architecture & Product Conventions

- **Scope & platforms**: Single Flutter macro-repo (`penguinm`) for all PenguinTech mobile apps; **Android first-class**, iOS sequenced after Android works.
- **Common framework first**: Shared capabilities live in `packages/` (`penguin_core`, `penguin_api`, `penguin_auth`, `penguin_flags`, `penguin_offline`, `penguin_telemetry`, `penguin_ui`, `penguin_update`, `penguin_rasp`, `penguin_testing`, `penguin_lints`, `flutter_libs`) and `shells/penguin_app_shell/` — never recreate shared logic per app.

### Product App Roles

| App | Role / Status |
|---|---|
| `apps/waddlebot` | WaddleBot companion for streamers/moderators (live ops, multi-stream chat, moderation/reputation triage, private staff chat, bot controls) |
| `apps/waddles` | Waddles **social** mobile app |
| `apps/gazer` | Waddles **streaming** mobile app (converging onto `shells/penguin_app_shell`) |
| `apps/elder` | On-call / incident / ticket / alerting triage + Elder AI + resource lookup |
| `apps/ruffled` | **On pause** (planned CRM frontend / external ticketing solution) |

### Key Commands & Gates

- **Lint & analysis**: `make lint` (`dart format --set-exit-if-changed .` + `flutter analyze --fatal-infos`)
- **Tests & coverage**: `make test`, `make coverage` (`>=90%` per package, enforced by `tooling/scripts/coverage-gate.sh`)
- **Smoke & pre-commit**: `make smoke-test`, `make pre-commit`
- **Build & version**: `make build-android APP=<app> FLAVOR=<dev|beta|prod> FORMAT=<apk|aab>`, `make version APP=<app>`, `make new-app NAME=<name> PRODUCT=<key> DISPLAY="<Name>"`
- **Mandatory invariants**: exact dependency pins only (no `^`/`~`, verified by `tooling/scripts/check-pins.sh`), `flutter_secure_storage` for tokens, and `PenguinLogger` only (no `print`/`debugPrint`/`developer.log`, verified by `tooling/scripts/check-logging.sh`).
