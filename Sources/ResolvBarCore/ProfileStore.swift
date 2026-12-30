import Foundation
import OSLog

public final class ProfileStore: Sendable {
    private static let logger = Logger(subsystem: "com.resolvbar.app", category: "ProfileStore")
    public let fileURL: URL

    public init(fileURL: URL = AppSupportPaths.profilesFileURL) {
        self.fileURL = fileURL
    }

    public func load() -> [DNSProfile] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return DNSProfile.builtInDefaults
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            return try decoder.decode([DNSProfile].self, from: data)
        } catch {
            Self.logger.error("Failed to decode profiles at \(self.fileURL.path, privacy: .public): \(error.localizedDescription, privacy: .public). Falling back to defaults.")
            return DNSProfile.builtInDefaults
        }
    }

    public func save(_ profiles: [DNSProfile]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(profiles)
        try AppSupportPaths.writeAtomically(data, to: fileURL)
    }

    @discardableResult
    public func resetToDefaults() throws -> [DNSProfile] {
        let defaults = DNSProfile.builtInDefaults
        try save(defaults)
        return defaults
    }
}
