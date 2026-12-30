# Contributing to ResolvBar

Thank you for your interest in contributing to ResolvBar!

## Development Principles

- **Zero third-party dependencies**: Keep `Package.swift` free of external packages.
- **Swift 6 strict concurrency**: All code must compile cleanly with `.swiftLanguageMode(.v6)` and zero warnings.
- **Zero shell execution**: Never introduce `networksetup`, `osascript`, or `/bin/sh` calls for DNS changes or privilege escalation.
- **Test-driven changes**: Every bug fix or core behavior change must include a Swift Testing unit test in `Tests/ResolvBarCoreTests/`.

## Local Setup

```bash
git clone https://github.com/mosdevstudio/resolvbar.git
cd resolvbar
swift test
swift test --sanitize=thread
./scripts/build.sh
```

## Pull Request Checklist

- [ ] `swift test` passes with zero failures
- [ ] `swift test --sanitize=thread` passes with zero data races
- [ ] `./scripts/build.sh` builds and verifies `build/ResolvBar.app`
- [ ] No third-party dependencies or telemetry added
- [ ] Security invariants in `SECURITY.md` remain intact
