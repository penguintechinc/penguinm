# AGENTS.md — `penguinm` Repository Guide

This file documents conventions **specific to `penguinm`** (PenguinTech's multi-app mobile macro-repo). Global PenguinTech standards (`~/.claude/rules/*.md`) apply everywhere unless explicitly overridden here or in `.claude/*.local.md`.

## Branch & Release Naming (`penguinm` ONLY)

Because `penguinm` houses multiple independently versioned and released mobile apps under `apps/<app>/`, **app-scoped branches and releases MUST be prefixed with the app's directory name (`<app>`)**:

| Scope | Pattern | Example | Notes |
|---|---|---|---|
| **App release branch** | `<app>/release/v<Major>.<Minor>.X` | `gazer/release/v0.1.X`, `elder/release/v0.1.X`, `penguincloud/release/v0.1.X` | Permanent — never delete |
| **App short-lived branch** | `<app>/<type>/<short-desc>` | `gazer/feature/uvc-capture`, `gazer/fix/login-url`, `gazer/chore/deps`, `gazer/hotfix/cve-2026-1234` | Branched off & PR'd into `<app>/release/v<Major>.<Minor>.X`; use `feature/` (never `feat/`) |
| **App release tag / GitHub Release** | `<app>/v<Major>.<Minor>.<Patch>` | `gazer/v1.0.0`, `penguincloud/v0.1.1` | Parsed fail-closed by `.github/workflows/release-android.yml` |
| **Shared workspace work** (`packages/`, `shells/`, `tooling/`, root infra) | `release/v<Major>.<Minor>.X`, `<type>/<short-desc>` | `release/v0.1.X`, `chore/upgrade-riverpod` | Unprefixed |

- `.github/workflows/ci.yml` and `.github/workflows/security.yml` trigger on pushes to `*/release/**`, `release/**`, and `main`.
- Delete merged short-lived branches (remote + local) and worktrees; never delete `<app>/release/v*.X`, `release/v*.X`, or `main`.
- Release → `main` PRs remain gated on explicit human review and approval.

## Repository Rules

- **Never edit `CLAUDE.md`** or standardized `.claude/*.md` files. Place repo-specific overrides in `.claude/{subject}.local.md` (e.g. `.claude/devops.local.md`) and architecture/standards in `docs/APP_STANDARDS.md`.
- **Per-app versioning:** each app versions independently via `apps/<app>/VERSION`; apply with `make version APP=<app>` (updates only that app's `pubspec.yaml`). Root `VERSION` tracks shared libraries (`packages/` + `shells/`) only.
- **Pinned Flutter toolchain:** Flutter `3.44.8` (`.fvmrc`, `.flutter-version`), single committed workspace `pubspec.lock`, exact dependency version pins (`tooling/scripts/check-pins.sh`).
- **Gazer exception (`apps/gazer/`):** standalone Android streaming client that retains its Gazer 1.0 Play Store package ID (`io.waddlebot.gazer`) and uses a single non-flavored release build (`GAZER_REQUIRE_SIGNING=1`) rather than `dev`/`beta`/`prod` flavors — see `docs/RELEASE.md`.
