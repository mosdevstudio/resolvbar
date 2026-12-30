<p align="center">
  <img src="docs/banner.jpg" width="100%" alt="Resolvbar — Fast, lightweight macOS menu bar DNS switcher" />
</p>

<p align="center">
  <strong>English</strong> · <a href="README.fr.md">Français</a>
  &nbsp;&nbsp;|&nbsp;&nbsp;
  Previews: <a href="docs/preview-popover.png">Custom DNS</a> · <a href="docs/preview-paused.png">Captive Portal Pause</a>
</p>

<p align="center">
  <a href="https://swift.org"><img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6" /></a>
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white" alt="macOS 14+" /></a>
  <a href="#architecture"><img src="https://img.shields.io/badge/Dependencies-0-brightgreen" alt="Zero Dependencies" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" /></a>
  <a href="https://ko-fi.com/mosdevstudio"><img src="https://img.shields.io/badge/Ko--fi-Support-FF5E5B?logo=ko-fi&logoColor=white" alt="Ko-fi" /></a>
</p>

---

**Resolvbar** is a fast, lightweight macOS menu bar DNS switcher. Switch between custom DNS profiles and Automatic (DHCP) in one click, pause custom DNS for Wi-Fi captive portals, benchmark resolver latency, and flush the macOS DNS cache — without ever opening System Settings. Native macOS 14+ app written in Swift 6 & SwiftUI with **zero external dependencies**.

## Installation

### Homebrew

```bash
brew tap mosdevstudio/resolvbar https://github.com/mosdevstudio/resolvbar
brew install --cask resolvbar
```

### Manual download

1. Download `Resolvbar.dmg` (and optional `.sha256`) from the latest [Release](../../releases/latest).
2. Open the `.dmg` and drag **Resolvbar.app** to **Applications**.
3. On first launch (unsigned without a paid Apple Developer certificate), open *System Settings → Privacy & Security → Open Anyway*, or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Resolvbar.app
   ```

### Unlock Zero-Prompt Mode (Optional, Free)

With a free **Apple Development** certificate (*Xcode → Settings → Accounts → Manage Certificates*):

```bash
codesign --force --options runtime --sign "Apple Development" \
  --identifier "com.resolvbar.helper" \
  /Applications/Resolvbar.app/Contents/MacOS/ResolvbarHelper

codesign --force --options runtime --sign "Apple Development" \
  --identifier "com.resolvbar.app" \
  /Applications/Resolvbar.app
```

Then open **Resolvbar → Settings → Security → Install / Enable Helper**.

## Screenshots

<table>
  <tr>
    <td><img src="docs/preview-popover.png" alt="Resolvbar menu bar popover with active DNS and latency" /></td>
    <td><img src="docs/preview-paused.png" alt="Resolvbar captive portal pause countdown" /></td>
  </tr>
  <tr>
    <td align="center"><sub>Custom DNS active with live latency</sub></td>
    <td align="center"><sub>Captive portal pause (5 min auto-resume)</sub></td>
  </tr>
</table>

## Footprint & Native Efficiency

Built strictly with Apple system frameworks (Swift 6, SwiftUI, `SystemConfiguration`) — no Electron, no embedded browser, no background polling loops.

| Metric | Resolvbar |
| --- | --- |
| **Download (`.dmg`)** | **~1.1 MB** |
| **Installed on disk (`.app`)** | **2.7 MB** (`Resolvbar` 2.1 MB + helper 184 KB) |
| **Memory footprint (`phys_footprint`)** | **~16 MB** |
| **Idle CPU** | **0.0%** (event-driven via `SCDynamicStore`) |
| **Third-party dependencies** | **0** |
| **Telemetry / Analytics** | **None** |

## Features

- **One-Click DNS Switching** — Toggle between Automatic (DHCP), default presets (**Cloudflare**, **Quad9**, **AdGuard DNS**, **Google Public DNS**), and unlimited custom IPv4/IPv6 + Search Domain profiles.
- **Curated Preset Catalog in Settings** — Browse and add trusted public resolvers in one click (**Cloudflare Security & Family**, **Mullvad DNS & Adblock**, **Control D**, **NextDNS**, **OpenDNS & FamilyShield**, **AdGuard Family**, **CleanBrowsing**) filtered by Privacy, Ad-Blocking, Security, or Family — without cluttering your menu bar popover.
- **Wi-Fi Rules (Opt-In SSID Auto-Switch)** — Match DNS profiles to specific Wi-Fi networks (e.g. *Home → Pi-hole*, *Office → Internal DNS*, *Everywhere else → Cloudflare*). **100% opt-in**: Location permission is only requested if you enable this feature in Settings, strictly to read the local Wi-Fi SSID.
- **Blocked DNS & Captive Portal Detection** — Automatically detects when a Wi-Fi network blocks port 53 or intercepts DNS and highlights a one-click **DNS unreachable — Pause 5 min** action right in the popover.
- **Captive Portal Pause (5 min)** — Temporarily drops back to DHCP with a live countdown (`+5m` / `Resume`) and automatically restores your custom DNS when the timer ends.
- **Multi-Interface & All Active Mode** — Auto-detects the primary interface (Wi-Fi, Ethernet, USB LAN) via `SCDynamicStore`, lets you target a single interface or switch **All Active Interfaces** at once, and shows active DNS info on menu bar hover.
- **Zero-Prompt Privileged Helper (`SMAppService` + XPC)** — Instant switching with zero password prompts when signed, plus automatic native `SCPreferencesCreateWithAuthorization` (Touch ID / Admin) fallback when unsigned.
- **Built-in DNS Speed Test (IPv4 + IPv6 Fallback)** — Measures real UDP DNS query round-trip latency (ms) in parallel, automatically falls back to IPv6 on IPv6-only networks, and offers a one-click **Use Fastest** action in the status bar.
- **One-Click DNS Cache Flush & Safe Backup** — Clears macOS DNS cache directly (`mDNSResponder` `SIGHUP` via `libproc` in helper mode, or `/usr/bin/dscacheutil -flushcache` in fallback mode) and preserves your pre-Resolvbar DNS locally (`0600` permissions).
- **Read-Only Update Checker** — Optional on-demand or launch check against GitHub Releases in *Settings → About* (off by default to preserve zero background network activity).

## Why Trust Resolvbar?

Asking for privileged access on macOS is a serious trust boundary. Resolvbar is engineered to be **auditable in under 2 minutes**:

1. **Read the entire root helper (~125 lines)**: [`Sources/ResolvbarHelper/main.swift`](Sources/ResolvbarHelper/main.swift)
2. **Zero shell execution**: Resolvbar never invokes `/bin/sh`, `osascript`, or `networksetup`. All DNS mutations use Apple's native `SystemConfiguration` (`SCPreferences`) API directly after strict POSIX `inet_pton` IPv4/IPv6 validation.
3. **Stateless root daemon**: The helper performs **zero filesystem writes**. Profiles and backups live exclusively in `~/Library/Application Support/Resolvbar/` (`0600` permissions).
4. **Bidirectional XPC signature validation**: Both the helper and app enforce `NSXPCConnection.setCodeSigningRequirement` locked to the same Apple Team ID and bundle identifiers.
5. **Zero third-party dependencies & zero telemetry**: Apple system frameworks only. One-click **Uninstall Helper** in Settings (`SMAppService.daemon.unregister()`).

See [`SECURITY.md`](SECURITY.md) for the full threat model and security policy.

## Build from Source

Requirements: macOS 14+, Xcode 16+ / Swift 6.

```bash
git clone https://github.com/mosdevstudio/resolvbar.git
cd resolvbar

# Run unit tests & Thread Sanitizer
swift test
swift test --sanitize=thread

# Build Resolvbar.app (and optional .dmg + .sha256)
./scripts/build.sh --dmg
open build/Resolvbar.app
```

## Architecture

| Module | Role |
| --- | --- |
| [`Sources/ResolvbarHelperShared`](Sources/ResolvbarHelperShared) | XPC protocol, `inet_pton` IPv4/IPv6 & RFC 1035 validator, `SystemConfiguration` (`SCPreferences`) DNS engine, verified `ProcessLookup` |
| [`Sources/ResolvbarCore`](Sources/ResolvbarCore) | Models, atomic `0600` profile & backup stores, hybrid privilege backend (XPC + `SFAuthorization`), `SCDynamicStore` monitor, UDP latency tester, `@MainActor @Observable DNSManager` |
| [`Sources/ResolvbarHelper`](Sources/ResolvbarHelper) | Minimal stateless root `SMAppService` LaunchDaemon (~125 LOC) with `setCodeSigningRequirement` & verified `/usr/sbin/mDNSResponder` flush |
| [`Sources/Resolvbar`](Sources/Resolvbar) | Native SwiftUI `MenuBarExtra` popover & 4-tab `Settings` window (`LSUIElement = true`) |
| [`Tests/ResolvbarCoreTests`](Tests/ResolvbarCoreTests) | Swift Testing unit suite (validators, persistence, backup lifecycle, pause timer, multi-interface, DNS packets, process lookup) |

## Privacy

Resolvbar collects **zero telemetry**. All settings, custom profiles, and original DNS backups stay locally in `~/Library/Application Support/Resolvbar/` with `0600` permissions. Outbound network packets are only sent when you explicitly click **Speed** (minimal UDP DNS queries to the resolvers in your profile list).

## Related Project

- [**glinford/dns-easy-switcher**](https://github.com/glinford/dns-easy-switcher) — an earlier macOS menu bar DNS switcher (MIT License).

## Feedback & Bugs

Found a bug or have a feature idea? Open an issue via [GitHub Issues](https://github.com/mosdevstudio/resolvbar/issues/new/choose).

## Support

Resolvbar is free and open source. If you find it useful, you can support its development on [Ko-fi](https://ko-fi.com/mosdevstudio).

## License

MIT — see [LICENSE](LICENSE) and [CHANGELOG.md](CHANGELOG.md).
