import ResolvbarHelperShared
import Foundation

public struct DNSProfile: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var ipv4Servers: [String]
    public var ipv6Servers: [String]
    public var searchDomains: [String]
    public var accentColorName: String
    public var isBuiltIn: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        ipv4Servers: [String],
        ipv6Servers: [String] = [],
        searchDomains: [String] = [],
        accentColorName: String = "blue",
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.ipv4Servers = ipv4Servers
        self.ipv6Servers = ipv6Servers
        self.searchDomains = searchDomains
        self.accentColorName = accentColorName
        self.isBuiltIn = isBuiltIn
    }

    public var allServers: [String] {
        ipv4Servers + ipv6Servers
    }

    public var primaryAddressSummary: String {
        let primary = ipv4Servers.isEmpty ? ipv6Servers : ipv4Servers
        return primary.prefix(2).joined(separator: ", ")
    }

    public static let cloudflareID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    public static let quad9ID = UUID(uuidString: "99999999-9999-4999-8999-999999999999")!
    public static let adGuardID = UUID(uuidString: "ADADADAD-ADAD-4DAD-8DAD-ADADADADADAD")!
    public static let googleID = UUID(uuidString: "88888888-8888-4888-8888-888888888888")!

    public static let builtInDefaults: [DNSProfile] = [
        DNSProfile(
            id: cloudflareID,
            name: "Cloudflare",
            ipv4Servers: ["1.1.1.1", "1.0.0.1"],
            ipv6Servers: ["2606:4700:4700::1111", "2606:4700:4700::1001"],
            accentColorName: "orange",
            isBuiltIn: true
        ),
        DNSProfile(
            id: quad9ID,
            name: "Quad9",
            ipv4Servers: ["9.9.9.9", "149.112.112.112"],
            ipv6Servers: ["2620:fe::fe", "2620:fe::9"],
            accentColorName: "indigo",
            isBuiltIn: true
        ),
        DNSProfile(
            id: adGuardID,
            name: "AdGuard DNS",
            ipv4Servers: ["94.140.14.14", "94.140.15.15"],
            ipv6Servers: ["2a10:50c0::ad1:ff", "2a10:50c0::ad2:ff"],
            accentColorName: "green",
            isBuiltIn: true
        ),
        DNSProfile(
            id: googleID,
            name: "Google Public DNS",
            ipv4Servers: ["8.8.8.8", "8.8.4.4"],
            ipv6Servers: ["2001:4860:4860::8888", "2001:4860:4860::8844"],
            accentColorName: "blue",
            isBuiltIn: true
        )
    ]
}

public enum DNSPresetCategory: String, Sendable, CaseIterable, Identifiable {
    case privacy
    case adblock
    case security
    case family

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .privacy: return L10n.tr("Privacy", fr: "Confidentialité")
        case .adblock: return L10n.tr("Ad-Blocking", fr: "Anti-pub")
        case .security: return L10n.tr("Security", fr: "Sécurité")
        case .family: return L10n.tr("Family", fr: "Famille")
        }
    }
}

public struct DNSPresetCatalogItem: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let subtitleEN: String
    public let subtitleFR: String
    public let category: DNSPresetCategory
    public let ipv4Servers: [String]
    public let ipv6Servers: [String]
    public let accentColorName: String

    public init(
        id: UUID,
        name: String,
        subtitleEN: String,
        subtitleFR: String,
        category: DNSPresetCategory,
        ipv4Servers: [String],
        ipv6Servers: [String],
        accentColorName: String
    ) {
        self.id = id
        self.name = name
        self.subtitleEN = subtitleEN
        self.subtitleFR = subtitleFR
        self.category = category
        self.ipv4Servers = ipv4Servers
        self.ipv6Servers = ipv6Servers
        self.accentColorName = accentColorName
    }

    public var subtitle: String {
        L10n.tr(subtitleEN, fr: subtitleFR)
    }

    public var primaryAddressSummary: String {
        let primary = ipv4Servers.isEmpty ? ipv6Servers : ipv4Servers
        return primary.prefix(2).joined(separator: ", ")
    }

    public func toProfile() -> DNSProfile {
        DNSProfile(
            id: id,
            name: name,
            ipv4Servers: ipv4Servers,
            ipv6Servers: ipv6Servers,
            accentColorName: accentColorName,
            isBuiltIn: false
        )
    }
}

public enum DNSPresetCatalog {
    public static let all: [DNSPresetCatalogItem] = [
        DNSPresetCatalogItem(
            id: UUID(uuidString: "11111112-1111-4111-8111-111111111112")!,
            name: "Cloudflare Security",
            subtitleEN: "Blocks malware domains (1.1.1.2)",
            subtitleFR: "Bloque les domaines malveillants (1.1.1.2)",
            category: .security,
            ipv4Servers: ["1.1.1.2", "1.0.0.2"],
            ipv6Servers: ["2606:4700:4700::1112", "2606:4700:4700::1002"],
            accentColorName: "orange"
        ),
        DNSPresetCatalogItem(
            id: UUID(uuidString: "11111113-1111-4111-8111-111111111113")!,
            name: "Cloudflare Family",
            subtitleEN: "Blocks malware & adult content (1.1.1.3)",
            subtitleFR: "Bloque malwares et contenus adultes (1.1.1.3)",
            category: .family,
            ipv4Servers: ["1.1.1.3", "1.0.0.3"],
            ipv6Servers: ["2606:4700:4700::1113", "2606:4700:4700::1003"],
            accentColorName: "orange"
        ),
        DNSPresetCatalogItem(
            id: UUID(uuidString: "A1111111-2222-4333-8444-555555555501")!,
            name: "Mullvad DNS",
            subtitleEN: "Strict no-logging privacy resolver",
            subtitleFR: "Résolveur confidentiel sans journaux",
            category: .privacy,
            ipv4Servers: ["194.242.2.2"],
            ipv6Servers: ["2a07:e340::2"],
            accentColorName: "teal"
        ),
        DNSPresetCatalogItem(
            id: UUID(uuidString: "A1111111-2222-4333-8444-555555555502")!,
            name: "Mullvad Base (Adblock)",
            subtitleEN: "Blocks ads, trackers & malware",
            subtitleFR: "Bloque pubs, traceurs et malwares",
            category: .adblock,
            ipv4Servers: ["194.242.2.4"],
            ipv6Servers: ["2a07:e340::4"],
            accentColorName: "teal"
        ),
        DNSPresetCatalogItem(
            id: UUID(uuidString: "A1111111-2222-4333-8444-555555555503")!,
            name: "Control D",
            subtitleEN: "Fast unfiltered privacy-first DNS",
            subtitleFR: "DNS rapide et confidentiel sans filtrage",
            category: .privacy,
            ipv4Servers: ["76.76.2.0", "76.76.10.0"],
            ipv6Servers: ["2606:1a40::", "2606:1a40:1::"],
            accentColorName: "purple"
        ),
        DNSPresetCatalogItem(
            id: UUID(uuidString: "A1111111-2222-4333-8444-555555555504")!,
            name: "Control D (Ads & Trackers)",
            subtitleEN: "Blocks ads, trackers & malware",
            subtitleFR: "Bloque pubs, traceurs et malwares",
            category: .adblock,
            ipv4Servers: ["76.76.2.2", "76.76.10.2"],
            ipv6Servers: ["2606:1a40::2", "2606:1a40:1::2"],
            accentColorName: "purple"
        ),
        DNSPresetCatalogItem(
            id: UUID(uuidString: "A1111111-2222-4333-8444-555555555505")!,
            name: "NextDNS",
            subtitleEN: "Public NextDNS anycast endpoints",
            subtitleFR: "Serveurs publics anycast NextDNS",
            category: .privacy,
            ipv4Servers: ["45.90.28.0", "45.90.30.0"],
            ipv6Servers: ["2a07:a8c0::", "2a07:a8c1::"],
            accentColorName: "blue"
        ),
        DNSPresetCatalogItem(
            id: UUID(uuidString: "A1111111-2222-4333-8444-555555555506")!,
            name: "OpenDNS",
            subtitleEN: "Cisco phishing & threat protection",
            subtitleFR: "Protection anti-phishing et menaces Cisco",
            category: .security,
            ipv4Servers: ["208.67.222.222", "208.67.220.220"],
            ipv6Servers: ["2620:119:35::35", "2620:119:53::53"],
            accentColorName: "indigo"
        ),
        DNSPresetCatalogItem(
            id: UUID(uuidString: "A1111111-2222-4333-8444-555555555507")!,
            name: "OpenDNS FamilyShield",
            subtitleEN: "Pre-configured adult & phishing filter",
            subtitleFR: "Filtre familial et anti-phishing préconfiguré",
            category: .family,
            ipv4Servers: ["208.67.222.123", "208.67.220.123"],
            ipv6Servers: ["2620:119:35::123", "2620:119:53::123"],
            accentColorName: "pink"
        ),
        DNSPresetCatalogItem(
            id: UUID(uuidString: "A1111111-2222-4333-8444-555555555508")!,
            name: "AdGuard Family",
            subtitleEN: "Blocks ads, trackers & adult content",
            subtitleFR: "Bloque pubs, traceurs et contenus adultes",
            category: .family,
            ipv4Servers: ["94.140.14.15", "94.140.15.16"],
            ipv6Servers: ["2a10:50c0::bad1:ff", "2a10:50c0::bad2:ff"],
            accentColorName: "green"
        ),
        DNSPresetCatalogItem(
            id: UUID(uuidString: "A1111111-2222-4333-8444-555555555509")!,
            name: "CleanBrowsing Security",
            subtitleEN: "Blocks phishing, spam & malicious domains",
            subtitleFR: "Bloque phishing, spam et domaines malveillants",
            category: .security,
            ipv4Servers: ["185.228.168.9", "185.228.169.9"],
            ipv6Servers: ["2a0d:2a00:1::2", "2a0d:2a00:2::2"],
            accentColorName: "blue"
        )
    ]
}

public struct DNSBackupRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { serviceID }
    public let serviceID: String
    public let serviceName: String
    public let originalDNS: DNSSnapshot
    public let capturedAt: Date

    public init(
        serviceID: String,
        serviceName: String,
        originalDNS: DNSSnapshot,
        capturedAt: Date = Date()
    ) {
        self.serviceID = serviceID
        self.serviceName = serviceName
        self.originalDNS = originalDNS
        self.capturedAt = capturedAt
    }
}

public enum PauseState: Sendable, Equatable {
    case inactive
    case paused(serviceIDs: [String], previousProfileID: UUID?, previousSnapshots: [String: DNSSnapshot], resumeAt: Date)
    case resumePendingAuth(serviceIDs: [String], previousProfileID: UUID?, previousSnapshots: [String: DNSSnapshot])

    public var isPausedOrPending: Bool {
        if case .inactive = self { return false }
        return true
    }
}

public struct LatencyResult: Sendable, Equatable {
    public let profileID: UUID
    public let milliseconds: Double?
    public let failed: Bool
    public let usedIPv6: Bool

    public init(profileID: UUID, milliseconds: Double?, failed: Bool = false, usedIPv6: Bool = false) {
        self.profileID = profileID
        self.milliseconds = milliseconds
        self.failed = failed
        self.usedIPv6 = usedIPv6
    }
}

public enum WiFiRuleTarget: Codable, Sendable, Equatable, Hashable {
    case automaticDHCP
    case profile(UUID)
}

public struct WiFiRule: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var ssid: String
    public var target: WiFiRuleTarget
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        ssid: String,
        target: WiFiRuleTarget,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.ssid = ssid
        self.target = target
        self.isEnabled = isEnabled
    }
}

public enum MenuBarDisplayStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case iconOnly
    case iconAndName

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .iconOnly: return L10n.tr("Icon Only", fr: "Icône seule")
        case .iconAndName: return L10n.tr("Icon & Active Profile", fr: "Icône et profil actif")
        }
    }
}

public struct AppSettings: Codable, Sendable, Equatable {
    public var pauseDurationMinutes: Int
    public var restoreOriginalDNSOnQuit: Bool
    public var menuBarDisplayStyle: MenuBarDisplayStyle
    public var preferredServiceID: String?
    public var wifiAutoSwitchEnabled: Bool
    public var wifiRules: [WiFiRule]
    public var defaultWiFiTarget: WiFiRuleTarget?
    public var checkForUpdatesAutomatically: Bool

    public init(
        pauseDurationMinutes: Int = 5,
        restoreOriginalDNSOnQuit: Bool = false,
        menuBarDisplayStyle: MenuBarDisplayStyle = .iconOnly,
        preferredServiceID: String? = nil,
        wifiAutoSwitchEnabled: Bool = false,
        wifiRules: [WiFiRule] = [],
        defaultWiFiTarget: WiFiRuleTarget? = nil,
        checkForUpdatesAutomatically: Bool = false
    ) {
        self.pauseDurationMinutes = pauseDurationMinutes
        self.restoreOriginalDNSOnQuit = restoreOriginalDNSOnQuit
        self.menuBarDisplayStyle = menuBarDisplayStyle
        self.preferredServiceID = preferredServiceID
        self.wifiAutoSwitchEnabled = wifiAutoSwitchEnabled
        self.wifiRules = wifiRules
        self.defaultWiFiTarget = defaultWiFiTarget
        self.checkForUpdatesAutomatically = checkForUpdatesAutomatically
    }

    private enum CodingKeys: String, CodingKey {
        case pauseDurationMinutes
        case restoreOriginalDNSOnQuit
        case menuBarDisplayStyle
        case preferredServiceID
        case wifiAutoSwitchEnabled
        case wifiRules
        case defaultWiFiTarget
        case checkForUpdatesAutomatically
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.pauseDurationMinutes = try container.decodeIfPresent(Int.self, forKey: .pauseDurationMinutes) ?? 5
        self.restoreOriginalDNSOnQuit = try container.decodeIfPresent(Bool.self, forKey: .restoreOriginalDNSOnQuit) ?? false
        self.menuBarDisplayStyle = try container.decodeIfPresent(MenuBarDisplayStyle.self, forKey: .menuBarDisplayStyle) ?? .iconOnly
        self.preferredServiceID = try container.decodeIfPresent(String.self, forKey: .preferredServiceID)
        self.wifiAutoSwitchEnabled = try container.decodeIfPresent(Bool.self, forKey: .wifiAutoSwitchEnabled) ?? false
        self.wifiRules = try container.decodeIfPresent([WiFiRule].self, forKey: .wifiRules) ?? []
        self.defaultWiFiTarget = try container.decodeIfPresent(WiFiRuleTarget.self, forKey: .defaultWiFiTarget)
        self.checkForUpdatesAutomatically = try container.decodeIfPresent(Bool.self, forKey: .checkForUpdatesAutomatically) ?? false
    }
}

public enum AppSupportPaths {
    public static func baseDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("Resolvbar", isDirectory: true)
    }

    public static var profilesFileURL: URL {
        baseDirectory().appendingPathComponent("profiles.json")
    }

    public static var backupFileURL: URL {
        baseDirectory().appendingPathComponent("dns-backup.json")
    }

    public static var settingsFileURL: URL {
        baseDirectory().appendingPathComponent("settings.json")
    }

    static func writeAtomically(_ data: Data, to fileURL: URL) throws {
        let dirURL = fileURL.deletingLastPathComponent()
        let fileName = fileURL.lastPathComponent
        try FileManager.default.createDirectory(
            at: dirURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        // Open parent directory without following symlinks and enforce 0700.
        let dirFD = open(dirURL.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard dirFD >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        defer { close(dirFD) }

        var dirStat = stat()
        guard fstat(dirFD, &dirStat) == 0, dirStat.st_uid == getuid() else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))
        }
        _ = fchmod(dirFD, 0o700)

        // Create temporary file with 0600 from inception (eliminates 0644 umask window and symlink TOCTOU).
        let tempName = ".\(fileName).tmp.\(UUID().uuidString)"
        let tmpFD = openat(dirFD, tempName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard tmpFD >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }

        var writeSucceeded = false
        defer {
            close(tmpFD)
            if !writeSucceeded {
                unlinkat(dirFD, tempName, 0)
            }
        }

        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var remaining = rawBuffer.count
            var offset = 0
            while remaining > 0 {
                let written = write(tmpFD, base.advanced(by: offset), remaining)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
                offset += written
                remaining -= written
            }
        }
        _ = fsync(tmpFD)

        guard renameat(dirFD, tempName, dirFD, fileName) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        writeSucceeded = true
    }
}
