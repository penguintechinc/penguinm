# WaddleBot

WaddleBot is the Flutter companion mobile app for **streamers and moderators first** (live restream status, combined multi-stream chat, quick moderation & reputation triage, shoutouts/AI chatter), and **general & corporate communities second** (private Admin/Moderator staff chat, bot modules, announcements, polls, and community settings).

## Offline & Connectivity

| Feature | Status | Notes |
|---------|--------|-------|
| Read snapshots (communities, live status, chat history, moderation queues, bot modules, staff threads) | Offline (Read-Cached) | Cached locally via `WaddleBotOfflineCache` on last successful fetch; shows cached data age |
| Staff Chat threads & replies | Offline (Queued) | Queued locally via `SyncQueue` and synced automatically on reconnect |
| Destructive moderation & stream `force-cut` actions (soft-ban, unban, reputation adjustments, force-cut restream) | Online Only | Requires live connectivity; fails loudly offline with no silent queueing |
| Live activity & real-time chat refresh | Online Only | Pulls latest events and paginated chat history from `waddles` Hub API |

## Environments & Build Flavors

| Flavor | Target | Config | API Base |
|--------|--------|--------|----------|
| `dev` | Android emulator / local | `env/dev.json` | `http://10.0.2.2:5000` |
| `beta` | Internal testing | `env/beta.json` | `https://api.waddlebot.penguintech.cloud` |
| `prod` | Production | `env/prod.json` | `https://api.waddlebot.app` |

## Feature Flags

| Module | Route | Flag Key | Notes |
|--------|-------|----------|-------|
| `live_ops` | `/live` | `null` (ungated) | Home route; always accessible so streamers/moderators have an operational deck |
| `combined_chat` | `/chat` | `waddlebot.waddlebot.combined_chat` | Combined multi-platform chat & channel view |
| `moderation` | `/moderation` | `waddlebot.waddlebot.moderation` | At-risk queue, soft-bans, members, reputation policy |
| `staff_chat` | `/staff-chat` | `waddlebot.waddlebot.staff_chat` | Private Admin/Moderator channels, forum threads, chat log |
| `bot_controls` | `/bot` | `waddlebot.waddlebot.bot_controls` | Bot modules, shoutouts, AI chatter, commands, announcements, polls |

## Build & Run

```bash
# Install dependencies
flutter pub get

# Run on Android emulator (dev flavor)
flutter run --flavor dev --dart-define-from-file=env/dev.json

# Build beta / prod artifacts
flutter build apk --flavor beta --dart-define-from-file=env/beta.json
flutter build appbundle --flavor prod --dart-define-from-file=env/prod.json --release
```

## Testing, Linting & Formatting

```bash
# Format check
dart format .
dart format --set-exit-if-changed .

# Static analysis (strict penguin_lints)
flutter analyze --fatal-infos

# Unit & widget tests with coverage
flutter test --coverage --timeout=60s

# Integration test (E2E app boot & navigation)
flutter test integration_test/app_test.dart --timeout=60s
```

## Architecture

- **lib/manifest.dart** — App identity, hosted OIDC config, 5 feature modules, and sibling handoffs (`gazer`, `waddles`, `ruffled`)
- **lib/core/** — Models, `WaddleBotRepository`, `WaddleBotOfflineCache`, Riverpod providers, and shared reputation/platform widgets
- **lib/features/** — `live_ops`, `combined_chat`, `moderation`, `staff_chat`, `bot_controls`
- **test/** — Unit, provider, manifest, telemetry smoke, and widget tests
- **integration_test/** — End-to-end app boot, auth, navigation, and startup telemetry test

## Native Modules

None. All platform capabilities use shared `penguinm` packages; if native Android or iOS code is needed, see `docs/NATIVE_MODULES.md` for the justification process.
