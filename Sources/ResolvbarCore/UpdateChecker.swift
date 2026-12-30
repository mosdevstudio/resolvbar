import Foundation

public struct AppUpdateInfo: Sendable, Equatable {
    public let version: String
    public let downloadURL: URL
    public let releasePageURL: URL

    public init(version: String, downloadURL: URL, releasePageURL: URL) {
        self.version = version
        self.downloadURL = downloadURL
        self.releasePageURL = releasePageURL
    }
}

public enum UpdateCheckOutcome: Sendable, Equatable {
    case updateAvailable(AppUpdateInfo)
    case upToDate
    case skipped
    case failed
}

/// Lightweight, read-only GitHub Releases update checker (zero telemetry, zero dependencies).
/// Never performs network calls unless explicitly requested by the user or opt-in auto-check is enabled.
public actor UpdateChecker {
    private let latestReleaseAPI = URL(string: "https://api.github.com/repos/mosdevstudio/resolvbar/releases/latest")!
    private let session: URLSession
    private var lastCheckedAt: Date?

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 10
        self.session = URLSession(configuration: config)
    }

    public func check(currentVersion: String, force: Bool = false) async -> UpdateCheckOutcome {
        if !force, let last = lastCheckedAt, Date().timeIntervalSince(last) < 24 * 3600 {
            return .skipped
        }
        lastCheckedAt = Date()

        var request = URLRequest(url: latestReleaseAPI)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Resolvbar/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  data.count <= 512_000 else {
                return .failed
            }
            if let update = Self.parseUpdate(from: data, currentVersion: currentVersion) {
                return .updateAvailable(update)
            }
            return .upToDate
        } catch {
            return .failed
        }
    }

    public static func parseUpdate(from data: Data, currentVersion: String) -> AppUpdateInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = root["tag_name"] as? String else {
            return nil
        }

        let remoteVersion = tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        guard isVersion(remoteVersion, newerThan: currentVersion) else {
            return nil
        }

        let htmlURLString = (root["html_url"] as? String) ?? "https://github.com/mosdevstudio/resolvbar/releases/latest"
        guard let releaseURL = URL(string: htmlURLString),
              releaseURL.scheme == "https",
              releaseURL.host == "github.com",
              releaseURL.path.hasPrefix("/mosdevstudio/resolvbar/") else {
            return nil
        }

        var dmgURL: URL = releaseURL
        if let assets = root["assets"] as? [[String: Any]] {
            for asset in assets {
                if let name = asset["name"] as? String,
                   name.lowercased().hasSuffix(".dmg"),
                   let raw = asset["browser_download_url"] as? String,
                   let url = URL(string: raw),
                   url.scheme == "https",
                   url.host == "github.com",
                   url.path.hasPrefix("/mosdevstudio/resolvbar/") {
                    dmgURL = url
                    break
                }
            }
        }

        return AppUpdateInfo(version: remoteVersion, downloadURL: dmgURL, releasePageURL: releaseURL)
    }

    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let a = candidate.split(separator: ".").compactMap { Int($0) }
        let b = current.split(separator: ".").compactMap { Int($0) }
        guard !a.isEmpty, !b.isEmpty else { return false }
        let maxCount = max(a.count, b.count)
        for i in 0..<maxCount {
            let va = i < a.count ? a[i] : 0
            let vb = i < b.count ? b[i] : 0
            if va != vb { return va > vb }
        }
        return false
    }
}
