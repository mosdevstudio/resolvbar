import ResolvBarHelperShared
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

    public init(profileID: UUID, milliseconds: Double?, failed: Bool = false) {
        self.profileID = profileID
        self.milliseconds = milliseconds
        self.failed = failed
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

    public init(
        pauseDurationMinutes: Int = 5,
        restoreOriginalDNSOnQuit: Bool = false,
        menuBarDisplayStyle: MenuBarDisplayStyle = .iconOnly,
        preferredServiceID: String? = nil
    ) {
        self.pauseDurationMinutes = pauseDurationMinutes
        self.restoreOriginalDNSOnQuit = restoreOriginalDNSOnQuit
        self.menuBarDisplayStyle = menuBarDisplayStyle
        self.preferredServiceID = preferredServiceID
    }
}

public enum AppSupportPaths {
    public static func baseDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("ResolvBar", isDirectory: true)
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
