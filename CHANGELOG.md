# Changelog

All notable changes to Resolvbar are documented in this file.

## [1.1.0] - 2026-12-30

### Added
- **Curated DNS Preset Catalog in Settings**: browse and add 11 trusted public DNS presets (**Cloudflare Security**, **Cloudflare Family**, **Mullvad DNS**, **Mullvad Base Adblock**, **Control D**, **Control D Ads & Trackers**, **NextDNS**, **OpenDNS**, **OpenDNS FamilyShield**, **AdGuard Family**, **CleanBrowsing Security**) with category filters (Privacy, Ad-Blocking, Security, Family), instant search, and one-click Add — keeping the menu bar popover clean and uncluttered.
- **Measured Footprint Metrics**: documented real `.dmg`, installed `.app`, `phys_footprint` RAM, idle CPU, zero-dependency, and zero-telemetry figures in `README.md` and `README.fr.md`.

### Changed
- **Consistent Branding (`Resolvbar`)**: standardized the app name, bundle/module identifiers, UI labels, documentation, and visual assets to **Resolvbar**.

## [1.0.1] - 2026-12-30

### Fixed
- **Wake-from-sleep pause reconciliation**: observes `NSWorkspace.didWakeNotification` so an active captive portal pause immediately resumes (or reschedules for the exact remaining wall-clock time) after waking your Mac from sleep.
- **Deterministic CI Thread Sanitizer tests**: replaced fixed sleep waits in pause-timer tests with deadline polling to eliminate timing flakes on shared CI runners.

## [1.0.0] - 2026-12-30

### Added
- **One-click DNS switching**: switch between Automatic (DHCP), built-in presets (**Cloudflare**, **Quad9**, **AdGuard DNS**, **Google Public DNS**), and unlimited custom IPv4/IPv6 + Search Domain profiles directly from the macOS menu bar.
- **Captive portal pause**: one-click **Pause DNS · 5 min** (configurable 2 / 5 / 10 / 15 min) with live countdown, `+5m` extend, `Resume`, and non-intrusive `.resumePendingAuth` fallback when unsigned Touch ID authorization expires.
- **Multi-interface & All Active mode**: auto-detects the primary active interface (Wi-Fi, Ethernet, USB LAN) via `SCDynamicStore`, supports switching a single interface or **All Active Interfaces** at once, and displays active DNS info in a rich menu bar hover tooltip.
- **Hybrid privilege architecture**:
  - Stateless `SMAppService.daemon` + XPC privileged helper (`ResolvbarHelper`) with bidirectional `setCodeSigningRequirement`, `admin`-group caller verification, and explicit `NSXPCInterface.setClasses` allowlists for zero-prompt switching when signed.
  - Automatic native `SCPreferencesCreateWithAuthorization` (Touch ID / Admin) fallback for immediate unsigned/local use.
- **Built-in DNS speed test & cache flush**: parallel pure-Swift UDP DNS latency benchmark with progressive per-profile latency pills, plus one-click DNS cache flush (`SIGHUP` to verified `/usr/sbin/mDNSResponder` owned by `_mdnsresponder` in helper mode, or `/usr/bin/dscacheutil -flushcache` in fallback mode).
- **Safe takeover & atomic backup**: stores pre-Resolvbar DNS configurations locally (`0700` directory + `openat` `0600` atomic writes, `O_NOFOLLOW`) with one-click **Restore Original DNS** in Settings and optional restore-all on Quit.
- **Native macOS UI & bilingual localization**: fixed-height zero-jitter `MenuBarExtra` popover with inline status bar & contextual hover hints, custom matte-charcoal globe icon with live colored status dot, 4-tab `Settings` window, and automatic English / French localization.
- **Zero-dependency packaging & CI**: Swift 6 strict concurrency (`swift test` + Thread Sanitizer), `scripts/build.sh` (`.app`, `.dmg`, `.sha256`), Homebrew Cask (`Casks/resolvbar.rb`), and GitHub Actions CI & Release workflows.
