import Foundation
import Testing
@testable import ResolvbarCore
import ResolvbarHelperShared

@Suite("ProfileStore")
struct ProfileStoreTests {
    private func makeTempURL() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("resolvbar-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("profiles.json")
    }

    @Test func returnsBuiltInDefaultsWhenMissing() throws {
        let url = try makeTempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = ProfileStore(fileURL: url)
        let profiles = store.load()
        #expect(profiles.count == 4)
        #expect(profiles.map(\.name) == ["Cloudflare", "Quad9", "AdGuard DNS", "Google Public DNS"])
    }

    @Test func savesReloadsAndEnforces0600Permissions() throws {
        let url = try makeTempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = ProfileStore(fileURL: url)
        let custom = DNSProfile(
            name: "Homelab",
            ipv4Servers: ["192.168.1.2"],
            ipv6Servers: [],
            searchDomains: ["home.arpa"],
            accentColorName: "purple",
            isBuiltIn: false
        )
        try store.save([custom])

        let reloaded = store.load()
        #expect(reloaded == [custom])

        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let perms = attrs[.posixPermissions] as? Int
        #expect(perms == 0o600)
    }

    @Test func recoversSafelyFromCorruptJSON() throws {
        let url = try makeTempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        try Data("{not valid json".utf8).write(to: url)
        let store = ProfileStore(fileURL: url)
        let profiles = store.load()
        #expect(profiles == DNSProfile.builtInDefaults)
    }

    @Test func resetsToBuiltInDefaults() throws {
        let url = try makeTempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = ProfileStore(fileURL: url)
        try store.save([])
        #expect(store.load().isEmpty)

        let reset = try store.resetToDefaults()
        #expect(reset == DNSProfile.builtInDefaults)
        #expect(store.load() == DNSProfile.builtInDefaults)
    }

    @Test func presetCatalogEntriesAreValidAndUnique() throws {
        let allIDs = Set(DNSPresetCatalog.all.map(\.id))
        #expect(allIDs.count == DNSPresetCatalog.all.count)
        #expect(DNSPresetCatalog.all.count >= 10)

        for item in DNSPresetCatalog.all {
            let v4 = try IPAddressValidator.validateServers(item.ipv4Servers)
            let v6 = try IPAddressValidator.validateServers(item.ipv6Servers)
            #expect(v4 == item.ipv4Servers)
            #expect(v6 == item.ipv6Servers)
            #expect(!item.name.isEmpty)
        }
    }
}
