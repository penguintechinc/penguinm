# DevOps Local Override (penguinm)

`penguinm` is a multi-app Flutter macro-repo; individual apps and shared core packages branch, version, and release independently (overrides global `devops.md` single-product `release/vX.Y.X` / `vX.Y.Z` rules).

- **Release branches (permanent — never delete)**: `{app_or_module_or_core}/release/v{Major}.{Minor}.X`
  - Shared framework/base (`packages/`, `shells/`, `platform/`, `tooling/`, root `VERSION`): `core/release/v{Major}.{Minor}.X` (e.g., `core/release/v0.1.X`; legacy `release/v0.1.X` kept during transition).
  - Individual apps (`apps/<app>/`, `apps/<app>/VERSION`): `<app>/release/v{Major}.{Minor}.X` (e.g., `elder/release/v0.1.X`, `waddles/release/v0.1.X`, `gazer/release/v0.1.X`, `penguincloud/release/v0.1.X`).
- **Release tags**: `{app_or_core}/v{Major}.{Minor}.{Patch}`
  - Base/shared framework: `core/v{Major}.{Minor}.{Patch}` (e.g., `core/v0.1.0`) — shared-library tag (no Android AAB build/upload).
  - Individual apps: `<app>/v{Major}.{Minor}.{Patch}` (e.g., `elder/v0.1.0`, `waddles/v0.1.0`, `gazer/v0.1.0`) — builds and ships that app only.
- **Short-lived branches & main gate**: `feature|fix|chore|hotfix|docs|refactor/<desc>` branch off and PR into the owning `{app_or_core}/release/vX.Y.X` branch (never `main`); `{app_or_core}/release/vX.Y.X` → `main` remains user-gated.
