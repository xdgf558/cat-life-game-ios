# cat-life-game-ios

Native iOS SwiftUI app (`CatLife.xcodeproj`) + pure Swift core (`CatGameCore`). Automated lints (`scripts/check_repo_rules.py`), policy tests (`CatLifeTests/RepoPolicyTests.swift`), and CI enforce architecture boundaries, offline-only APIs, `#if DEBUG` isolation, trilingual parity and idiomatic copy, WCAG AA contrast, 11pt floor, `.monospacedDigit()`, daylight keepsake export, VoiceOver card hygiene, internal View visibility, and version sync.

## Verification & Workflow
- Run `./scripts/verify.sh --core` (or `--sim-build` / `--app-tests <SIM_UDID>`); external build cache MUST live on mounted `/Volumes/AI作品素材/开发缓存/本机编译缓存/` (never fall back to `/tmp` or local `.build`).
- See [DOMAIN.md](DOMAIN.md) for product & visual principles not checked by static tools.
- Never merge PRs, archive/upload to TestFlight, modify TestFlight groups/review, or reset real player saves without explicit user approval.
- Report status separating: finished, partially finished, broken, and next steps; never cite stale test runs as current.
