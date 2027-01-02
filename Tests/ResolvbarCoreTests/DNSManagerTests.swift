import ResolvbarHelperShared
import Foundation
import Testing
@testable import ResolvbarCore

actor MockDNSBackend: DNSPrivilegeBackend {
    var appliedCalls: [(serviceID: String, servers: [String], searchDomains: [String], allowInteraction: Bool)] = []
    var resetCalls: [(serviceID: String, allowInteraction: Bool)] = []
    var flushCount = 0
    var failSilentApplyWithExpired = false
    var nextApplyError: ResolvbarError?
    var currentSnapshots: [String: DNSSnapshot] = [:]

    var mockedMode: BackendMode = .authorizationFallback(reason: "Mock backend for tests")

    var mode: BackendMode {
        mockedMode
    }

    func setMode(_ newMode: BackendMode) {
        mockedMode = newMode
    }

    func seedSnapshot(_ snapshot: DNSSnapshot, for serviceID: String) {
        currentSnapshots[serviceID] = snapshot
    }

    func snapshot(for serviceID: String) -> DNSSnapshot {
        currentSnapshots[serviceID] ?? DNSSnapshot()
    }

    func applyDNS(
        serviceID: String,
        servers: [String],
        searchDomains: [String],
        allowInteraction: Bool
    ) async throws(ResolvbarError) {
        if let err = nextApplyError {
            nextApplyError = nil
            throw err
        }
        if !allowInteraction && failSilentApplyWithExpired {
            throw .authorizationExpired
        }
        appliedCalls.append((serviceID, servers, searchDomains, allowInteraction))
        currentSnapshots[serviceID] = DNSSnapshot(servers: servers, searchDomains: searchDomains)
    }

    func resetToDHCP(
        serviceID: String,
        allowInteraction: Bool
    ) async throws(ResolvbarError) {
        resetCalls.append((serviceID, allowInteraction))
        currentSnapshots[serviceID] = DNSSnapshot()
    }

    func flushDNSCache(allowInteraction: Bool) async throws(ResolvbarError) {
        flushCount += 1
    }

    func setFailSilentApplyWithExpired(_ value: Bool) {
        failSilentApplyWithExpired = value
    }

    func setNextApplyError(_ error: ResolvbarError?) {
        nextApplyError = error
    }
}

@Suite("DNSManager")
@MainActor
struct DNSManagerTests {
    private func makeFixture(initialDNS: DNSSnapshot = DNSSnapshot(servers: ["10.0.0.53"], searchDomains: ["corp.local"])) async throws -> (
        manager: DNSManager,
        backend: MockDNSBackend,
        backupStore: DNSBackupStore,
        tempDir: URL
    ) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("resolvbar-mgr-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let profileStore = ProfileStore(fileURL: dir.appendingPathComponent("profiles.json"))
        let backupStore = DNSBackupStore(fileURL: dir.appendingPathComponent("backup.json"))
        let settingsURL = dir.appendingPathComponent("settings.json")
        let backend = MockDNSBackend()
        await backend.seedSnapshot(initialDNS, for: "SVC-WIFI")

        let wifi = NetworkServiceDescriptor(
            id: "SVC-WIFI",
            name: "Wi-Fi",
            bsdName: "en0",
            interfaceType: "IEEE80211",
            isPrimary: true,
            isActive: true
        )

        let manager = DNSManager(
            backend: backend,
            profileStore: profileStore,
            backupStore: backupStore,
            settingsFileURL: settingsURL,
            serviceProvider: { [wifi] },
            configuredDNSReader: { _ in initialDNS },
            effectiveDNSReader: { _ in initialDNS },
            startNetworkMonitor: false
        )
        return (manager, backend, backupStore, dir)
    }

    @Test func preservesOriginalBackupAcrossSwitchesAndDHCP() async throws {
        let initial = DNSSnapshot(servers: ["10.0.0.53"], searchDomains: ["corp.local"])
        let (manager, backend, backupStore, dir) = try await makeFixture(initialDNS: initial)
        defer { try? FileManager.default.removeItem(at: dir) }

        let cloudflare = try #require(manager.profiles.first { $0.name == "Cloudflare" })
        let quad9 = try #require(manager.profiles.first { $0.name == "Quad9" })

        await manager.selectProfile(cloudflare)
        #expect(backupStore.backup(for: "SVC-WIFI")?.originalDNS == initial)
        #expect(manager.activeProfileID == cloudflare.id)

        await manager.selectProfile(quad9)
        // Backup must still be the original pre-Resolvbar snapshot
        #expect(backupStore.backup(for: "SVC-WIFI")?.originalDNS == initial)
        #expect(manager.activeProfileID == quad9.id)

        await manager.selectAutomaticDHCP()
        // DHCP clears DNS but keeps backup intact
        #expect(manager.activeProfileID == nil)
        #expect(backupStore.backup(for: "SVC-WIFI")?.originalDNS == initial)

        await manager.restoreOriginalBackup()
        let applied = await backend.appliedCalls
        #expect(applied.last?.servers == ["10.0.0.53"])
        #expect(applied.last?.searchDomains == ["corp.local"])
        #expect(backupStore.backup(for: "SVC-WIFI") == nil)
    }

    private func waitUntil(
        timeout: Duration = .seconds(3),
        condition: @MainActor () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !condition() && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    @Test func pauseExpiryHandlesExpiredAuthorizationGracefully() async throws {
        let (manager, backend, _, dir) = try await makeFixture(initialDNS: DNSSnapshot())
        defer { try? FileManager.default.removeItem(at: dir) }

        let cloudflare = try #require(manager.profiles.first { $0.name == "Cloudflare" })
        await manager.selectProfile(cloudflare)
        await backend.setFailSilentApplyWithExpired(true)

        await manager.pauseForCaptivePortal(durationSeconds: 0.05)
        #expect(manager.pauseState.isPausedOrPending)

        try await waitUntil {
            if case .resumePendingAuth = manager.pauseState { return true }
            return false
        }

        // Must transition to resumePendingAuth rather than throwing
        if case .resumePendingAuth(_, let profileID, _) = manager.pauseState {
            #expect(profileID == cloudflare.id)
        } else {
            Issue.record("Expected resumePendingAuth, got \(manager.pauseState)")
        }

        // Manual resume uses interactive auth and succeeds
        await manager.resumeFromPause()
        #expect(manager.pauseState == .inactive)
        #expect(manager.activeProfileID == cloudflare.id)
    }

    @Test func deletingActiveProfileClearsSelectionCleanly() async throws {
        let (manager, _, _, dir) = try await makeFixture(initialDNS: DNSSnapshot())
        defer { try? FileManager.default.removeItem(at: dir) }

        let custom = DNSProfile(name: "Custom", ipv4Servers: ["192.168.1.53"])
        manager.addProfile(custom)
        await manager.selectProfile(custom)
        #expect(manager.activeProfileID == custom.id)

        manager.deleteProfile(id: custom.id)
        #expect(manager.activeProfileID == nil)
        #expect(!manager.profiles.contains { $0.id == custom.id })
    }

    @Test func failedApplyDoesNotRecordBackupOrDestroyActivePause() async throws {
        let initial = DNSSnapshot(servers: ["10.0.0.53"])
        let (manager, backend, backupStore, dir) = try await makeFixture(initialDNS: initial)
        defer { try? FileManager.default.removeItem(at: dir) }

        let cloudflare = try #require(manager.profiles.first { $0.name == "Cloudflare" })
        await backend.setNextApplyError(.authorizationDenied)
        await manager.selectProfile(cloudflare)

        // Finding #6: failed first write must NOT leave a stale backup
        #expect(backupStore.backup(for: "SVC-WIFI") == nil)

        // Succeed once, then pause, then fail a profile switch -> pause must stay intact
        await manager.selectProfile(cloudflare)
        await manager.pauseForCaptivePortal(durationSeconds: 30)
        #expect(manager.pauseState.isPausedOrPending)

        await backend.setNextApplyError(.authorizationDenied)
        let quad9 = try #require(manager.profiles.first { $0.name == "Quad9" })
        await manager.selectProfile(quad9)
        if case .paused = manager.pauseState {
            // Expected: pause preserved when Touch ID was cancelled
        } else {
            Issue.record("Expected pauseState to remain .paused after failed apply, got \(manager.pauseState)")
        }
    }

    @Test func missingServiceOnPauseExpiryClearsPauseAndDismissWorks() async throws {
        let (manager, backend, _, dir) = try await makeFixture(initialDNS: DNSSnapshot())
        defer { try? FileManager.default.removeItem(at: dir) }

        let cloudflare = try #require(manager.profiles.first { $0.name == "Cloudflare" })
        await manager.selectProfile(cloudflare)
        await backend.setNextApplyError(.serviceNotFound("SVC-WIFI"))

        await manager.pauseForCaptivePortal(durationSeconds: 0.05)
        try await waitUntil { manager.pauseState == .inactive }

        // Finding #5: serviceNotFound clears pause cleanly instead of looping in resumePendingAuth
        #expect(manager.pauseState == .inactive)

        // Verify dismissPendingPause clears resumePendingAuth
        await manager.selectProfile(cloudflare)
        await backend.setFailSilentApplyWithExpired(true)
        await manager.pauseForCaptivePortal(durationSeconds: 0.05)
        try await waitUntil {
            if case .resumePendingAuth = manager.pauseState { return true }
            return false
        }
        if case .resumePendingAuth = manager.pauseState {
            manager.dismissPendingPause()
            #expect(manager.pauseState == .inactive)
        } else {
            Issue.record("Expected resumePendingAuth before dismiss")
        }
    }

    @Test func emptyServersRejectedAndPreferredInactiveInterfaceFallsBackToPrimary() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("resolvbar-mgr-iface-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let wifi = NetworkServiceDescriptor(id: "SVC-WIFI", name: "Wi-Fi", bsdName: "en0", interfaceType: "IEEE80211", isPrimary: true, isActive: true)
        let unpluggedEthernet = NetworkServiceDescriptor(id: "SVC-ETH", name: "Ethernet", bsdName: "en5", interfaceType: "Ethernet", isPrimary: false, isActive: false)

        let manager = DNSManager(
            backend: MockDNSBackend(),
            profileStore: ProfileStore(fileURL: dir.appendingPathComponent("profiles.json")),
            backupStore: DNSBackupStore(fileURL: dir.appendingPathComponent("backup.json")),
            settingsFileURL: dir.appendingPathComponent("settings.json"),
            serviceProvider: { [wifi, unpluggedEthernet] },
            configuredDNSReader: { _ in DNSSnapshot() },
            effectiveDNSReader: { _ in DNSSnapshot() },
            startNetworkMonitor: false
        )

        // Finding #10: preferred inactive interface falls back to primary
        manager.settings.preferredServiceID = "SVC-ETH"
        manager.refreshNetworkState()
        #expect(manager.selectedServiceID == "SVC-WIFI")

        // Finding #9: empty profile servers rejected cleanly
        let empty = DNSProfile(name: "Empty", ipv4Servers: [], ipv6Servers: [])
        await manager.selectProfile(empty)
        #expect(manager.lastError != nil)
        #expect(manager.activeProfileID == nil)
    }

    @Test func allActiveInterfacesAppliesAndResetsAcrossAllActiveServicesAndUpdatesTooltip() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("resolvbar-all-active-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let wifi = NetworkServiceDescriptor(id: "SVC-WIFI", name: "Wi-Fi", bsdName: "en0", interfaceType: "IEEE80211", isPrimary: true, isActive: true)
        let usbLan = NetworkServiceDescriptor(id: "SVC-USB", name: "USB LAN", bsdName: "en5", interfaceType: "Ethernet", isPrimary: false, isActive: true)
        let inactive = NetworkServiceDescriptor(id: "SVC-OFF", name: "Thunderbolt", bsdName: "en6", interfaceType: "Ethernet", isPrimary: false, isActive: false)

        let backend = MockDNSBackend()
        let backupStore = DNSBackupStore(fileURL: dir.appendingPathComponent("backup.json"))
        let manager = DNSManager(
            backend: backend,
            profileStore: ProfileStore(fileURL: dir.appendingPathComponent("profiles.json")),
            backupStore: backupStore,
            settingsFileURL: dir.appendingPathComponent("settings.json"),
            serviceProvider: { [wifi, usbLan, inactive] },
            configuredDNSReader: { _ in DNSSnapshot() },
            effectiveDNSReader: { _ in DNSSnapshot() },
            startNetworkMonitor: false
        )

        manager.selectNetworkService(DNSManager.allActiveInterfacesID)
        #expect(manager.isAllActiveInterfacesSelected)

        let cloudflare = try #require(manager.profiles.first { $0.name == "Cloudflare" })
        await manager.selectProfile(cloudflare)

        let appliedIDs = await backend.appliedCalls.map(\.serviceID)
        #expect(appliedIDs == ["SVC-WIFI", "SVC-USB"])
        #expect(backupStore.backup(for: "SVC-WIFI") != nil)
        #expect(backupStore.backup(for: "SVC-USB") != nil)
        #expect(backupStore.backup(for: "SVC-OFF") == nil)

        // Rich tooltip includes active profile, interface scope, and DNS IPs
        #expect(manager.menuBarTooltip.contains("Cloudflare"))
        #expect(manager.menuBarTooltip.contains("1.1.1.1"))
        #expect(manager.menuBarTooltip.contains(manager.selectedInterfaceDisplayName))

        await manager.selectAutomaticDHCP()
        let resetIDs = await backend.resetCalls.map(\.serviceID)
        #expect(resetIDs == ["SVC-WIFI", "SVC-USB"])
    }

    @Test func transientErrorDuringPauseResumePreservesSnapshotAndQuitRestoresAllBackups() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dnswitch-audit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let wifi = NetworkServiceDescriptor(id: "SVC-WIFI", name: "Wi-Fi", bsdName: "en0", interfaceType: "IEEE80211", isPrimary: true, isActive: true)
        let usb = NetworkServiceDescriptor(id: "SVC-USB", name: "USB LAN", bsdName: "en5", interfaceType: "Ethernet", isPrimary: false, isActive: true)
        let backend = MockDNSBackend()
        let backupStore = DNSBackupStore(fileURL: dir.appendingPathComponent("backup.json"))
        let manager = DNSManager(
            backend: backend,
            profileStore: ProfileStore(fileURL: dir.appendingPathComponent("profiles.json")),
            backupStore: backupStore,
            settingsFileURL: dir.appendingPathComponent("settings.json"),
            serviceProvider: { [wifi, usb] },
            configuredDNSReader: { _ in DNSSnapshot(servers: ["10.0.0.1"]) },
            effectiveDNSReader: { _ in DNSSnapshot(servers: ["10.0.0.1"]) },
            startNetworkMonitor: false
        )

        let cloudflare = try #require(manager.profiles.first { $0.name == "Cloudflare" })
        // Apply on Wi-Fi, then switch selection to USB LAN
        await manager.selectProfile(cloudflare)
        await backend.setNextApplyError(.helperUnavailable("restarting"))
        await manager.pauseForCaptivePortal(durationSeconds: 0.05)
        try await waitUntil {
            if case .resumePendingAuth = manager.pauseState { return true }
            return false
        }

        // Transient helperUnavailable must preserve resumePendingAuth rather than dropping snapshot
        if case .resumePendingAuth = manager.pauseState {
            // Expected
        } else {
            Issue.record("Expected resumePendingAuth on transient helperUnavailable, got \(manager.pauseState)")
        }

        // Switch UI selection to USB LAN and quit with restoreOriginalDNSOnQuit = true -> Wi-Fi backup must still be restored!
        manager.selectNetworkService("SVC-USB")
        manager.settings.restoreOriginalDNSOnQuit = true
        await manager.handleApplicationWillTerminate()
        #expect(backupStore.backup(for: "SVC-WIFI") == nil)
    }

    @Test func wifiRulesAutoSwitchInHelperModeAndSuggestInFallbackMode() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("resolvbar-wifi-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let wifi = NetworkServiceDescriptor(id: "SVC-WIFI", name: "Wi-Fi", bsdName: "en0", interfaceType: "IEEE80211", isPrimary: true, isActive: true)
        let backend = MockDNSBackend()
        @MainActor final class SSIDBox {
            var value: String? = "Home-WiFi"
        }
        let ssidBox = SSIDBox()

        let manager = DNSManager(
            backend: backend,
            profileStore: ProfileStore(fileURL: dir.appendingPathComponent("profiles.json")),
            backupStore: DNSBackupStore(fileURL: dir.appendingPathComponent("backup.json")),
            settingsFileURL: dir.appendingPathComponent("settings.json"),
            serviceProvider: { [wifi] },
            configuredDNSReader: { _ in DNSSnapshot() },
            effectiveDNSReader: { _ in DNSSnapshot() },
            ssidProvider: { ssidBox.value },
            startNetworkMonitor: false
        )

        // Opt-in by default
        #expect(manager.settings.wifiAutoSwitchEnabled == false)

        let cloudflare = try #require(manager.profiles.first { $0.name == "Cloudflare" })
        let quad9 = try #require(manager.profiles.first { $0.name == "Quad9" })
        manager.settings.wifiAutoSwitchEnabled = true
        manager.settings.wifiRules = [WiFiRule(ssid: "Home-WiFi", target: .profile(cloudflare.id))]
        manager.settings.defaultWiFiTarget = .profile(quad9.id)

        // Fallback mode: surfaces non-intrusive 1-click suggestion without triggering background Touch ID prompt
        manager.refreshSSIDState()
        await manager.evaluateWiFiRuleIfNeeded(force: true)
        #expect(manager.pendingWiFiRuleSuggestion?.ssid == "Home-WiFi")
        #expect(manager.pendingWiFiRuleSuggestion?.target == .profile(cloudflare.id))
        #expect(await backend.appliedCalls.isEmpty)

        // User clicks Apply -> applies Cloudflare
        await manager.applyPendingWiFiSuggestion()
        #expect(manager.activeProfileID == cloudflare.id)
        #expect(manager.pendingWiFiRuleSuggestion == nil)

        // Privileged helper mode: auto-switches silently to "Everywhere else" fallback on unknown Wi-Fi
        await backend.setMode(.privilegedHelper(version: "1.2.0"))
        await manager.refreshBackendMode()
        ssidBox.value = "Cafe-Guest"
        manager.refreshSSIDState()
        await manager.evaluateWiFiRuleIfNeeded(force: false)
        #expect(manager.activeProfileID == quad9.id)
        #expect(manager.pendingWiFiRuleSuggestion == nil)
    }

    @Test func detectsBlockedCustomDNSAndClearsOnPause() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("resolvbar-reach-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let wifi = NetworkServiceDescriptor(id: "SVC-WIFI", name: "Wi-Fi", bsdName: "en0", interfaceType: "IEEE80211", isPrimary: true, isActive: true)
        let backend = MockDNSBackend()
        let manager = DNSManager(
            backend: backend,
            profileStore: ProfileStore(fileURL: dir.appendingPathComponent("profiles.json")),
            backupStore: DNSBackupStore(fileURL: dir.appendingPathComponent("backup.json")),
            settingsFileURL: dir.appendingPathComponent("settings.json"),
            serviceProvider: { [wifi] },
            configuredDNSReader: { _ in DNSSnapshot() },
            effectiveDNSReader: { _ in DNSSnapshot() },
            reachabilityProbe: { _ in false },
            startNetworkMonitor: false
        )

        let cloudflare = try #require(manager.profiles.first { $0.name == "Cloudflare" })
        await manager.selectProfile(cloudflare)
        await manager.checkActiveDNSReachability()
        #expect(manager.isCustomDNSUnreachable == true)

        await manager.pauseForCaptivePortal(durationSeconds: 300)
        #expect(manager.isCustomDNSUnreachable == false)
    }

    @Test func decodesLegacySettingsJSONWithoutNewFields() throws {
        let legacyJSON = #"{"pauseDurationMinutes":10,"restoreOriginalDNSOnQuit":true,"menuBarDisplayStyle":"iconAndName"}"#
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
        #expect(decoded.pauseDurationMinutes == 10)
        #expect(decoded.restoreOriginalDNSOnQuit == true)
        #expect(decoded.menuBarDisplayStyle == .iconAndName)
        #expect(decoded.wifiAutoSwitchEnabled == false)
        #expect(decoded.wifiRules.isEmpty)
        #expect(decoded.defaultWiFiTarget == nil)
        #expect(decoded.checkForUpdatesAutomatically == false)
    }
}

@Suite("UpdateChecker")
struct UpdateCheckerTests {
    @Test func comparesSemanticVersions() {
        #expect(UpdateChecker.isVersion("1.2.1", newerThan: "1.2.0"))
        #expect(UpdateChecker.isVersion("1.10.0", newerThan: "1.2.0"))
        #expect(UpdateChecker.isVersion("2.0.0", newerThan: "1.9.9"))
        #expect(!UpdateChecker.isVersion("1.2.0", newerThan: "1.2.0"))
        #expect(!UpdateChecker.isVersion("1.1.9", newerThan: "1.2.0"))
    }

    @Test func validatesGitHubURLsStrictly() {
        let validJSON = """
        {
          "tag_name": "v1.3.0",
          "html_url": "https://github.com/mosdevstudio/resolvbar/releases/tag/v1.3.0",
          "assets": [
            {
              "name": "Resolvbar-1.3.0.dmg",
              "browser_download_url": "https://github.com/mosdevstudio/resolvbar/releases/download/v1.3.0/Resolvbar-1.3.0.dmg"
            }
          ]
        }
        """
        let parsed = UpdateChecker.parseUpdate(from: Data(validJSON.utf8), currentVersion: "1.2.0")
        #expect(parsed?.version == "1.3.0")
        #expect(parsed?.downloadURL.absoluteString.hasSuffix("Resolvbar-1.3.0.dmg") == true)

        let spoofedJSON = """
        {
          "tag_name": "v1.3.0",
          "html_url": "https://evil.example/mosdevstudio/resolvbar/releases/tag/v1.3.0"
        }
        """
        #expect(UpdateChecker.parseUpdate(from: Data(spoofedJSON.utf8), currentVersion: "1.2.0") == nil)
    }

    @Test func launchAtLoginFallbackWritesAndRemovesPlist() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("resolvbar-login-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let plistURL = dir.appendingPathComponent("com.resolvbar.app.launchatlogin.plist")
        try LaunchAtLoginManager.setEnabled(true, agentURL: plistURL, executablePath: "/usr/bin/true")
        #expect(FileManager.default.fileExists(atPath: plistURL.path))

        let data = try Data(contentsOf: plistURL)
        let dict = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(dict["RunAtLoad"] as? Bool == true)
        #expect(dict["ProgramArguments"] as? [String] == ["/usr/bin/true"])
        #expect(dict["AssociatedBundleIdentifiers"] as? [String] == [ResolvbarConstants.appBundleID])

        try LaunchAtLoginManager.setEnabled(false, agentURL: plistURL)
        #expect(!FileManager.default.fileExists(atPath: plistURL.path))
    }
}
