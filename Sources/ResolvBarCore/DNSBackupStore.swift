import ResolvBarHelperShared
import Foundation
import OSLog

public final class DNSBackupStore: Sendable {
    private static let logger = Logger(subsystem: "com.resolvbar.app", category: "DNSBackupStore")
    public let fileURL: URL

    public init(fileURL: URL = AppSupportPaths.backupFileURL) {
        self.fileURL = fileURL
    }

    public func allBackups() -> [DNSBackupRecord] {
        Array(loadDictionary().values).sorted { $0.capturedAt < $1.capturedAt }
    }

    public func backup(for serviceID: String) -> DNSBackupRecord? {
        loadDictionary()[serviceID]
    }

    @discardableResult
    public func recordIfAbsent(serviceID: String, serviceName: String, snapshot: DNSSnapshot) throws -> Bool {
        var records = loadDictionary()
        if records[serviceID] != nil {
            return false
        }
        records[serviceID] = DNSBackupRecord(
            serviceID: serviceID,
            serviceName: serviceName,
            originalDNS: snapshot
        )
        try saveDictionary(records)
        return true
    }

    public func removeBackup(for serviceID: String) throws {
        var records = loadDictionary()
        guard records.removeValue(forKey: serviceID) != nil else { return }
        try saveDictionary(records)
    }

    private func loadDictionary() -> [String: DNSBackupRecord] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return [:]
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode([String: DNSBackupRecord].self, from: data)
        } catch {
            Self.logger.error("Failed to decode backup store at \(self.fileURL.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return [:]
        }
    }

    private func saveDictionary(_ dict: [String: DNSBackupRecord]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(dict)
        try AppSupportPaths.writeAtomically(data, to: fileURL)
    }
}
