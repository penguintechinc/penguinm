# DevOps Local Overrides (`penguinm` ONLY)

Overrides global `devops.md` branch & release naming for app-scoped work inside the `penguinm` multi-app mobile macro-repo (`<app>` = directory name under `apps/<app>/`).

## Per-App Branch & Release Prefixes

| Work scope | Release branch (permanent) | Short-lived branch (`<type>` = `feature`/`fix`/`chore`/`hotfix`/`docs`/`refactor`) | Release tag |
|---|---|---|---|
| **Single app** (`apps/<app>/`) | `<app>/release/v<Major>.<Minor>.X` (e.g. `gazer/release/v0.1.X`, `elder/release/v0.1.X`, `penguincloud/release/v0.1.X`) | `<app>/<type>/<short-desc>` (e.g. `gazer/feature/uvc-capture`, `gazer/fix/login-url`, `gazer/chore/deps`, `gazer/hotfix/cve-2026-1234`) | `<app>/v<Major>.<Minor>.<Patch>` (e.g. `gazer/v1.0.0`) |
| **Shared workspace** (`packages/`, `shells/`, `tooling/`, root infra) | `release/v<Major>.<Minor>.X` | `<type>/<short-desc>` | — |

- Always branch app short-lived work off `<app>/release/v<Major>.<Minor>.X` and open PRs back into `<app>/release/v<Major>.<Minor>.X` (never `main`).
- Never use `release/<app>/v*` or `feat/` — normalize to `<app>/release/v<Major>.<Minor>.X` and `<app>/feature/<short-desc>`.
- Never delete `<app>/release/v*.X`, `release/v*.X`, or `main`; delete merged short-lived branches and worktrees after merge.
- `ci.yml` and `security.yml` trigger on pushes to `*/release/**`, `release/**`, and `main`; `release-android.yml` triggers on `<app>/vX.Y.Z` GitHub releases.
- Version per app via `apps/<app>/VERSION` and `make version APP=<app>`; root `VERSION` is shared-library only.
