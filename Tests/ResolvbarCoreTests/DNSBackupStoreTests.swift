import Foundation
import Testing
@testable import ResolvbarCore
@testable import ResolvbarHelperShared

@Suite("DNSBackupStore")
struct DNSBackupStoreTests {
    private func makeTempURL() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("resolvbar-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("dns-backup.json")
    }

    @Test func recordsBackupOnceWithoutOverwritingExistingSnapshot() throws {
        let url = try makeTempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = DNSBackupStore(fileURL: url)
        let original = DNSSnapshot(servers: ["10.0.0.1"], searchDomains: ["corp.local"])
        let second = DNSSnapshot(servers: ["1.1.1.1"], searchDomains: [])

        let firstRecorded = try store.recordIfAbsent(serviceID: "SVC-1", serviceName: "Wi-Fi", snapshot: original)
        let secondRecorded = try store.recordIfAbsent(serviceID: "SVC-1", serviceName: "Wi-Fi", snapshot: second)

        #expect(firstRecorded == true)
        #expect(secondRecorded == false)
        #expect(store.backup(for: "SVC-1")?.originalDNS == original)

        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)
    }

    @Test func removesOnlyTargetServiceBackup() throws {
        let url = try makeTempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = DNSBackupStore(fileURL: url)
        _ = try store.recordIfAbsent(serviceID: "SVC-1", serviceName: "Wi-Fi", snapshot: DNSSnapshot())
        _ = try store.recordIfAbsent(serviceID: "SVC-2", serviceName: "Ethernet", snapshot: DNSSnapshot(servers: ["9.9.9.9"]))

        try store.removeBackup(for: "SVC-1")
        #expect(store.backup(for: "SVC-1") == nil)
        #expect(store.backup(for: "SVC-2")?.originalDNS.servers == ["9.9.9.9"])
    }

    @Test func recoversFromCorruptBackupJSON() throws {
        let url = try makeTempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        try Data("corrupted".utf8).write(to: url)
        let store = DNSBackupStore(fileURL: url)
        #expect(store.allBackups().isEmpty)
        #expect(store.backup(for: "SVC-1") == nil)
    }
}
