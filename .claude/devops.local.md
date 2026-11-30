# DevOps Local Override (penguinm)

`penguinm` is a multi-app Flutter macro-repo; individual apps and shared core packages branch, version, and release independently (overrides global `devops.md` single-product `release/vX.Y.X`, unprefixed short-lived branch, and `vX.Y.Z` tag rules **for this repo only**).

- **Release branches (permanent — never delete)**: `{app_or_core}/release/v{Major}.{Minor}.X`
  - Shared framework/base (`packages/`, `shells/`, `platform/`, `tooling/`, root `VERSION`): `core/release/v{Major}.{Minor}.X` (e.g., `core/release/v0.1.X`; legacy `release/v0.1.X` kept during transition).
  - Individual apps (`apps/<app>/`, `apps/<app>/VERSION`): `<app>/release/v{Major}.{Minor}.X` (e.g., `waddles/release/v0.1.X`, `waddlebot/release/v0.1.X`, `gazer/release/v0.1.X`, `elder/release/v0.1.X`, `penguincloud/release/v0.1.X`).
- **Short-lived branches**: `{app_or_core}/{type}/<short-desc>` where `<type>` is `feature|fix|chore|hotfix|docs|refactor` (e.g., `waddles/feature/waddlebot-app`, `waddlebot/fix/chat-cursor`, `core/chore/bump-pins`) — branch off and PR back into the owning `{app_or_core}/release/v{Major}.{Minor}.X` branch (never `main`).
- **Release tags**: `{app_or_core}/v{Major}.{Minor}.{Patch}`
  - Base/shared framework: `core/v{Major}.{Minor}.{Patch}` (e.g., `core/v0.1.0`) — shared-library tag (no Android AAB build/upload).
  - Individual apps: `<app>/v{Major}.{Minor}.{Patch}` (e.g., `waddlebot/v0.1.0`, `waddles/v0.1.0`, `gazer/v0.1.0`, `elder/v0.1.0`) — builds and ships that app only.
- **Main gate**: `{app_or_core}/release/vX.Y.X` → `main` remains user-gated (explicit human review + approval).
