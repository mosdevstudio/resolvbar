# Security Policy

ResolvBar manages system-level DNS settings on macOS. Because privileged utilities represent a sensitive trust boundary, ResolvBar is designed for minimal attack surface and fast manual auditing.

## Quick Security Audit

You can audit the entire privileged component and its shared validation layer in a few minutes:

- [`Sources/ResolvBarHelper/main.swift`](Sources/ResolvBarHelper/main.swift) (root LaunchDaemon, XPC verification, and `mDNSResponder` signaling)
- [`Sources/ResolvBarHelperShared/IPAddressValidator.swift`](Sources/ResolvBarHelperShared/IPAddressValidator.swift) (strict IPv4/IPv6, search domain, and service ID validation)
- [`Sources/ResolvBarHelperShared/SystemConfigurationDNSEngine.swift`](Sources/ResolvBarHelperShared/SystemConfigurationDNSEngine.swift) (native `SCPreferences` DNS mutation)
- [`Sources/ResolvBarHelperShared/ProcessLookup.swift`](Sources/ResolvBarHelperShared/ProcessLookup.swift) (exact executable path & `_mdnsresponder` UID lookup)
- [`Sources/ResolvBarHelperShared/ResolvBarHelperProtocol.swift`](Sources/ResolvBarHelperShared/ResolvBarHelperProtocol.swift), [`ResolvBarConstants.swift`](Sources/ResolvBarHelperShared/ResolvBarConstants.swift), [`ResolvBarError.swift`](Sources/ResolvBarHelperShared/ResolvBarError.swift)

## Threat Model & Defenses

| Threat | Mitigation |
| --- | --- |
| **Unauthorized local process or non-admin user abusing the root XPC helper** | `ResolvBarHelper` validates its own code signature (`SecStaticCodeCheckValidity` with strict/all-arch flags) to read its Apple Team ID, verifies every incoming XPC caller belongs to the macOS `admin` group (`getgrouplist`), and enforces `NSXPCConnection.setCodeSigningRequirement` (`anchor apple generic and identifier "com.resolvbar.app" and certificate leaf[subject.OU] = "<TEAM_ID>"`) plus explicit `NSXPCInterface.setClasses` allowlists. Both client and helper fail closed if no valid Team ID is present. |
| **Command / shell injection** | ResolvBar never invokes `/bin/sh`, `osascript`, or `networksetup`. All DNS writes use Apple's native `SystemConfiguration` (`SCPreferences`) C API (reads use `SCDynamicStore` / `SCPreferences`). Cache flushing in the helper uses `libproc` (`proc_listallpids` + `proc_pidpath` + `PROC_PIDTBSDINFO`) to verify `/usr/sbin/mDNSResponder` owned by `_mdnsresponder` immediately before sending `SIGHUP`. Fallback mode runs `/usr/bin/dscacheutil -flushcache` directly via `Process` with an empty environment and null stdio. |
| **Malformed DNS inputs & Darwin `inet_pton` quirks** | `IPAddressValidator` strictly rejects `%` IPv6 zone suffixes (which Darwin `inet_pton` otherwise accepts unvalidated), rejects IPv4 leading zeros (preventing octal/decimal parser differentials), rejects embedded NUL/control characters, canonicalizes IPs via `inet_ntop`, bounds array counts and string lengths, validates RFC 1123 ASCII search domains prior to lowercasing, and validates `serviceID` before reaching `SCPreferences`. |
| **Root symlink / arbitrary file write attacks** | `ResolvBarHelper` is **100% stateless** and performs zero direct filesystem writes. User profiles, settings, and backups live exclusively in `~/Library/Application Support/ResolvBar/` (`0700` directory verified with `O_DIRECTORY \| O_NOFOLLOW`), written atomically via `openat(..., O_CREAT \| O_EXCL \| O_NOFOLLOW, 0o600)` + `fsync` + `renameat` (zero `0644` window). |
| **Supply-chain compromise** | `Package.swift` has **zero third-party dependencies**. Only Apple system frameworks are linked. |
| **Stale privileges after uninstall** | Settings → Security provides a one-click **Uninstall Helper** button calling `SMAppService.daemon.unregister()`. |

## Supported Versions

| Version | Supported |
| --- | --- |
| `1.x` | ✅ |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Instead, report security issues privately using GitHub Security Advisories (**Security → Advisories → Report a vulnerability**) with:
- A clear description of the vulnerability and potential impact
- Steps to reproduce or proof-of-concept
- Affected macOS version and ResolvBar version

We aim to acknowledge reports within 48 hours and provide a fix or mitigation plan promptly.
