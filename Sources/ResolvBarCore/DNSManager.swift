import AppKit
import Foundation
import Observation
import OSLog
import ResolvBarHelperShared
import ServiceManagement

@MainActor
@Observable
public final class DNSManager {
    private static let logger = Logger(subsystem: "com.resolvbar.app", category: "DNSManager")
    public static let allActiveInterfacesID = "__ALL_ACTIVE__"

    public private(set) var services: [NetworkServiceDescriptor] = []
    public var selectedServiceID: String?
    public private(set) var profiles: [DNSProfile] = []
    public private(set) var activeProfileID: UUID?
    public private(set) var configuredDNS: DNSSnapshot = DNSSnapshot()
    public private(set) var effectiveDNS: DNSSnapshot = DNSSnapshot()
    public private(set) var pauseState: PauseState = .inactive
    public private(set) var latencies: [UUID: LatencyResult] = [:]
    public private(set) var isBenchmarking: Bool = false
    public private(set) var isApplying: Bool = false
    public private(set) var backendMode: BackendMode = .authorizationFallback(reason: "Checking…")
    public private(set) var hasBackupForSelectedService: Bool = false
    public var settings: AppSettings {
        didSet { saveSettings() }
    }
    public var lastError: String?
    public var statusToast: String?

    private let backend: any DNSPrivilegeBackend
    private let profileStore: ProfileStore
    private let backupStore: DNSBackupStore
    private let settingsFileURL: URL
    private let serviceProvider: @Sendable () -> [NetworkServiceDescriptor]
    private let configuredDNSReader: @Sendable (String) -> DNSSnapshot
    private let effectiveDNSReader: @Sendable (String) -> DNSSnapshot
    private let latencyTester: DNSLatencyTester
    private var networkMonitor: NetworkMonitor?
    private var wakeObserver: (any NSObjectProtocol)?
    private var pauseTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    public init(
        backend: any DNSPrivilegeBackend = HybridDNSBackend(),
        profileStore: ProfileStore = ProfileStore(),
        backupStore: DNSBackupStore = DNSBackupStore(),
        settingsFileURL: URL = AppSupportPaths.settingsFileURL,
        serviceProvider: @escaping @Sendable () -> [NetworkServiceDescriptor] = SystemConfigurationDNSEngine.listNetworkServices,
        configuredDNSReader: @escaping @Sendable (String) -> DNSSnapshot = SystemConfigurationDNSEngine.readConfiguredDNS,
        effectiveDNSReader: @escaping @Sendable (String) -> DNSSnapshot = SystemConfigurationDNSEngine.readEffectiveDNS,
        latencyTester: DNSLatencyTester = DNSLatencyTester(),
        startNetworkMonitor: Bool = true
    ) {
        self.backend = backend
        self.profileStore = profileStore
        self.backupStore = backupStore
        self.settingsFileURL = settingsFileURL
        self.serviceProvider = serviceProvider
        self.configuredDNSReader = configuredDNSReader
        self.effectiveDNSReader = effectiveDNSReader
        self.latencyTester = latencyTester
        self.settings = Self.loadSettings(from: settingsFileURL)
        self.profiles = profileStore.load()

        refreshNetworkState()

        Task {
            await refreshBackendMode()
        }

        if startNetworkMonitor {
            let monitor = NetworkMonitor { [weak self] in
                Task { @MainActor [weak self] in
                    self?.refreshNetworkState()
                }
            }
            monitor.start()
            self.networkMonitor = monitor

            self.wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.reconcilePauseAfterWake()
                }
            }
        }
    }

    public var isAllActiveInterfacesSelected: Bool {
        selectedServiceID == Self.allActiveInterfacesID
    }

    public var targetServices: [NetworkServiceDescriptor] {
        if isAllActiveInterfacesSelected {
            let active = services.filter(\.isActive)
            return active.isEmpty ? services : active
        }
        if let single = selectedService {
            return [single]
        }
        return []
    }

    public var selectedService: NetworkServiceDescriptor? {
        guard let selectedServiceID, selectedServiceID != Self.allActiveInterfacesID else {
            return services.first(where: \.isPrimary) ?? services.first
        }
        return services.first { $0.id == selectedServiceID } ?? services.first
    }

    public var selectedInterfaceDisplayName: String {
        if isAllActiveInterfacesSelected {
            let count = targetServices.count
            return L10n.tr("All (\(count))", fr: "Tout (\(count))")
        }
        return selectedService?.name ?? L10n.tr("No Network", fr: "Aucun réseau")
    }

    public var menuBarTooltip: String {
        let status: String
        switch pauseState {
        case .paused:
            status = L10n.tr("Paused (Captive Portal)", fr: "En pause (Portail captif)")
        case .resumePendingAuth:
            status = L10n.tr("Pause Ended — Resume Needed", fr: "Pause terminée — Reprise requise")
        case .inactive:
            if let active = activeProfile {
                status = active.name
            } else {
                status = isUsingCustomDNS
                    ? L10n.tr("Custom DNS", fr: "DNS personnalisé")
                    : L10n.tr("Automatic (DHCP)", fr: "Automatique (DHCP)")
            }
        }

        let servers = configuredDNS.servers.isEmpty ? effectiveDNS.servers : configuredDNS.servers
        let dnsLine = servers.isEmpty
            ? L10n.tr("Automatic (DHCP)", fr: "Automatique (DHCP)")
            : servers.joined(separator: ", ")
        return "ResolvBar — \(status)\n\(L10n.tr("Interface", fr: "Interface")): \(selectedInterfaceDisplayName)\nDNS: \(dnsLine)"
    }

    public var activeProfile: DNSProfile? {
        guard let activeProfileID else { return nil }
        return profiles.first { $0.id == activeProfileID }
    }

    public var isUsingCustomDNS: Bool {
        !configuredDNS.servers.isEmpty
    }

    // MARK: - Refresh

    public func refreshNetworkState() {
        let discovered = serviceProvider()
        self.services = discovered

        if settings.preferredServiceID == Self.allActiveInterfacesID {
            selectedServiceID = Self.allActiveInterfacesID
        } else if let preferred = settings.preferredServiceID,
           discovered.contains(where: { $0.id == preferred && $0.isActive }) {
            selectedServiceID = preferred
        } else if selectedServiceID == Self.allActiveInterfacesID {
            selectedServiceID = Self.allActiveInterfacesID
        } else if let current = selectedServiceID,
                  discovered.contains(where: { $0.id == current && $0.isActive }) {
            selectedServiceID = current
        } else {
            selectedServiceID = discovered.first(where: \.isPrimary)?.id ?? discovered.first?.id
        }

        // Clear pause state if none of the paused services still exist
        switch pauseState {
        case .paused(let pausedIDs, _, _, _), .resumePendingAuth(let pausedIDs, _, _):
            let stillPresent = pausedIDs.contains { id in discovered.contains { $0.id == id } }
            if !stillPresent {
                cancelPauseTimer()
                pauseState = .inactive
            }
        case .inactive:
            break
        }

        refreshDNSForSelectedService()
    }

    public func selectNetworkService(_ serviceID: String) {
        guard serviceID == Self.allActiveInterfacesID || services.contains(where: { $0.id == serviceID }) else { return }
        selectedServiceID = serviceID
        settings.preferredServiceID = serviceID
        refreshDNSForSelectedService()
    }

    public func refreshBackendMode() async {
        backendMode = await backend.mode
    }

    private func refreshDNSForSelectedService() {
        let targets = targetServices
        guard let primaryTarget = targets.first else {
            configuredDNS = DNSSnapshot()
            effectiveDNS = DNSSnapshot()
            activeProfileID = nil
            hasBackupForSelectedService = false
            return
        }
        configuredDNS = configuredDNSReader(primaryTarget.id)
        effectiveDNS = effectiveDNSReader(primaryTarget.id)
        activeProfileID = matchProfile(for: configuredDNS)?.id
        hasBackupForSelectedService = targets.contains { backupStore.backup(for: $0.id) != nil }
    }

    private func matchProfile(for snapshot: DNSSnapshot) -> DNSProfile? {
        guard !snapshot.servers.isEmpty else { return nil }
        return profiles.first { profile in
            profile.allServers == snapshot.servers && profile.searchDomains == snapshot.searchDomains
        }
    }

    // MARK: - DNS Actions

    public func selectProfile(_ profile: DNSProfile) async {
        guard !isApplying else { return }
        let targets = targetServices
        guard !targets.isEmpty else {
            lastError = "No active network interface detected."
            return
        }

        let validatedServers: [String]
        let validatedDomains: [String]
        do {
            validatedServers = try IPAddressValidator.validateServers(profile.allServers)
            validatedDomains = try IPAddressValidator.validateSearchDomains(profile.searchDomains)
        } catch {
            lastError = error.localizedDescription
            return
        }

        guard !validatedServers.isEmpty else {
            lastError = "Profile \"\(profile.name)\" has no valid DNS servers."
            return
        }

        lastError = nil
        isApplying = true
        defer { isApplying = false }

        do {
            for service in targets {
                let currentBeforeWrite = configuredDNSReader(service.id)
                try await backend.applyDNS(
                    serviceID: service.id,
                    servers: validatedServers,
                    searchDomains: validatedDomains,
                    allowInteraction: true
                )
                _ = try? backupStore.recordIfAbsent(
                    serviceID: service.id,
                    serviceName: service.name,
                    snapshot: currentBeforeWrite
                )
            }
            cancelPauseTimer()
            pauseState = .inactive
            configuredDNS = DNSSnapshot(servers: validatedServers, searchDomains: validatedDomains)
            effectiveDNS = configuredDNS
            activeProfileID = profile.id
            hasBackupForSelectedService = targets.contains { backupStore.backup(for: $0.id) != nil }
            let suffix = targets.count > 1 ? " (\(targets.count) interfaces)" : ""
            showToast(L10n.tr("Switched to \(profile.name)\(suffix)", fr: "Activé : \(profile.name)\(suffix)"))
        } catch {
            refreshDNSForSelectedService()
            lastError = error.localizedDescription
        }
    }

    public func selectAutomaticDHCP() async {
        guard !isApplying else { return }
        let targets = targetServices
        guard !targets.isEmpty else {
            lastError = "No active network interface detected."
            return
        }

        lastError = nil
        isApplying = true
        defer { isApplying = false }

        do {
            for service in targets {
                try await backend.resetToDHCP(serviceID: service.id, allowInteraction: true)
            }
            cancelPauseTimer()
            pauseState = .inactive
            configuredDNS = DNSSnapshot()
            effectiveDNS = targets.first.map { effectiveDNSReader($0.id) } ?? DNSSnapshot()
            activeProfileID = nil
            hasBackupForSelectedService = targets.contains { backupStore.backup(for: $0.id) != nil }
            let suffix = targets.count > 1 ? " (\(targets.count) interfaces)" : ""
            showToast(L10n.tr("Switched to Automatic (DHCP)\(suffix)", fr: "Mode Automatique (DHCP)\(suffix)"))
        } catch {
            refreshDNSForSelectedService()
            lastError = error.localizedDescription
        }
    }

    public func restoreOriginalBackup() async {
        guard !isApplying else { return }
        let targets = targetServices
        let records = targets.compactMap { backupStore.backup(for: $0.id) }
        guard !records.isEmpty else {
            showToast("No original DNS backup found")
            return
        }

        lastError = nil
        isApplying = true
        defer { isApplying = false }

        do {
            for record in records {
                if record.originalDNS.isEmpty {
                    try await backend.resetToDHCP(serviceID: record.serviceID, allowInteraction: true)
                } else {
                    try await backend.applyDNS(
                        serviceID: record.serviceID,
                        servers: record.originalDNS.servers,
                        searchDomains: record.originalDNS.searchDomains,
                        allowInteraction: true
                    )
                }
                try backupStore.removeBackup(for: record.serviceID)
            }
            cancelPauseTimer()
            pauseState = .inactive
            if let firstRecord = records.first {
                configuredDNS = firstRecord.originalDNS
                effectiveDNS = firstRecord.originalDNS.isEmpty
                    ? effectiveDNSReader(firstRecord.serviceID)
                    : firstRecord.originalDNS
            }
            activeProfileID = matchProfile(for: configuredDNS)?.id
            hasBackupForSelectedService = targets.contains { backupStore.backup(for: $0.id) != nil }
            showToast(L10n.tr("Restored original DNS settings", fr: "DNS d'origine restauré"))
        } catch {
            refreshDNSForSelectedService()
            lastError = error.localizedDescription
        }
    }

    public func restoreAllOriginalBackups() async {
        let records = backupStore.allBackups()
        guard !records.isEmpty else { return }

        lastError = nil
        isApplying = true
        defer { isApplying = false }

        for record in records {
            do {
                if record.originalDNS.isEmpty {
                    try await backend.resetToDHCP(serviceID: record.serviceID, allowInteraction: true)
                } else {
                    try await backend.applyDNS(
                        serviceID: record.serviceID,
                        servers: record.originalDNS.servers,
                        searchDomains: record.originalDNS.searchDomains,
                        allowInteraction: true
                    )
                }
                try? backupStore.removeBackup(for: record.serviceID)
            } catch {
                lastError = error.localizedDescription
            }
        }
        cancelPauseTimer()
        pauseState = .inactive
        refreshDNSForSelectedService()
    }

    // MARK: - Captive Portal Pause

    public func pauseForCaptivePortal(durationSeconds: TimeInterval? = nil) async {
        guard !isApplying else { return }
        let targets = targetServices
        guard !targets.isEmpty else { return }
        let seconds = durationSeconds ?? TimeInterval(max(1, settings.pauseDurationMinutes) * 60)
        let previousProfileID = activeProfileID

        var previousSnapshots: [String: DNSSnapshot] = [:]
        for service in targets {
            let snap = service.id == targets.first?.id && !configuredDNS.isEmpty
                ? configuredDNS
                : configuredDNSReader(service.id)
            if !snap.isEmpty {
                previousSnapshots[service.id] = snap
            }
        }
        guard !previousSnapshots.isEmpty else { return }

        lastError = nil
        isApplying = true
        defer { isApplying = false }

        let pausedIDs = Array(previousSnapshots.keys)
        do {
            for serviceID in pausedIDs {
                try await backend.resetToDHCP(serviceID: serviceID, allowInteraction: true)
            }
            configuredDNS = DNSSnapshot()
            effectiveDNS = targets.first.map { effectiveDNSReader($0.id) } ?? DNSSnapshot()
            activeProfileID = nil

            let resumeAt = Date().addingTimeInterval(seconds)
            pauseState = .paused(
                serviceIDs: pausedIDs,
                previousProfileID: previousProfileID,
                previousSnapshots: previousSnapshots,
                resumeAt: resumeAt
            )
            schedulePauseResume(after: seconds)
            showToast(L10n.tr("DNS paused for captive portal", fr: "DNS en pause (portail captif)"))
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func extendPause(minutes: Int = 5) {
        guard case .paused(let serviceIDs, let prevProfileID, let prevSnapshots, let resumeAt) = pauseState else {
            return
        }
        let newResumeAt = max(Date(), resumeAt).addingTimeInterval(TimeInterval(minutes * 60))
        pauseState = .paused(
            serviceIDs: serviceIDs,
            previousProfileID: prevProfileID,
            previousSnapshots: prevSnapshots,
            resumeAt: newResumeAt
        )
        let remaining = max(1, newResumeAt.timeIntervalSinceNow)
        schedulePauseResume(after: remaining)
    }

    public func dismissPendingPause() {
        cancelPauseTimer()
        pauseState = .inactive
        lastError = nil
    }

    public func resumeFromPause() async {
        guard !isApplying else { return }
        let target: (serviceIDs: [String], profileID: UUID?, snapshots: [String: DNSSnapshot])?
        switch pauseState {
        case .paused(let serviceIDs, let profileID, let snapshots, _):
            target = (serviceIDs, profileID, snapshots)
        case .resumePendingAuth(let serviceIDs, let profileID, let snapshots):
            target = (serviceIDs, profileID, snapshots)
        case .inactive:
            target = nil
        }

        guard let target else { return }
        cancelPauseTimer()
        await applyPauseRestoration(
            serviceIDs: target.serviceIDs,
            profileID: target.profileID,
            snapshots: target.snapshots,
            allowInteraction: true
        )
    }

    public func reconcilePauseAfterWake() async {
        guard case .paused(_, _, _, let resumeAt) = pauseState else { return }
        let remaining = resumeAt.timeIntervalSinceNow
        if remaining <= 0 {
            cancelPauseTimer()
            await handlePauseTimerExpired()
        } else {
            schedulePauseResume(after: remaining)
        }
    }

    private func schedulePauseResume(after seconds: TimeInterval) {
        cancelPauseTimer()
        pauseTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(seconds))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            await self.handlePauseTimerExpired()
        }
    }

    private func handlePauseTimerExpired() async {
        if isApplying {
            // Retry shortly after in-flight mutation finishes rather than dropping timer expiry.
            schedulePauseResume(after: 1.0)
            return
        }
        guard case .paused(let serviceIDs, let profileID, let snapshots, _) = pauseState else {
            return
        }
        await applyPauseRestoration(
            serviceIDs: serviceIDs,
            profileID: profileID,
            snapshots: snapshots,
            allowInteraction: false
        )
    }

    private func applyPauseRestoration(
        serviceIDs: [String],
        profileID: UUID?,
        snapshots: [String: DNSSnapshot],
        allowInteraction: Bool
    ) async {
        lastError = nil
        isApplying = true
        defer { isApplying = false }

        do {
            for serviceID in serviceIDs {
                guard let snapshot = snapshots[serviceID], !snapshot.isEmpty else { continue }
                try await backend.applyDNS(
                    serviceID: serviceID,
                    servers: snapshot.servers,
                    searchDomains: snapshot.searchDomains,
                    allowInteraction: allowInteraction
                )
            }
            pauseState = .inactive
            if let primaryID = targetServices.first?.id, let restored = snapshots[primaryID] {
                configuredDNS = restored
                effectiveDNS = restored
                activeProfileID = profileID.flatMap { id in profiles.contains(where: { $0.id == id }) ? id : nil }
                    ?? matchProfile(for: restored)?.id
            } else {
                refreshDNSForSelectedService()
            }
            showToast(L10n.tr("Custom DNS resumed", fr: "DNS personnalisé réactivé"))
        } catch .authorizationExpired where !allowInteraction {
            pauseState = .resumePendingAuth(
                serviceIDs: serviceIDs,
                previousProfileID: profileID,
                previousSnapshots: snapshots
            )
        } catch .authorizationDenied, .helperUnavailable, .systemConfigurationFailed {
            // Preserve pre-pause snapshot on auth denial or transient wake/helper errors so user can retry.
            pauseState = .resumePendingAuth(
                serviceIDs: serviceIDs,
                previousProfileID: profileID,
                previousSnapshots: snapshots
            )
        } catch .serviceNotFound {
            pauseState = .inactive
            refreshDNSForSelectedService()
            lastError = "Previously paused network interface is no longer available."
        } catch {
            pauseState = .resumePendingAuth(
                serviceIDs: serviceIDs,
                previousProfileID: profileID,
                previousSnapshots: snapshots
            )
            lastError = error.localizedDescription
        }
    }

    private func cancelPauseTimer() {
        pauseTask?.cancel()
        pauseTask = nil
    }

    // MARK: - Diagnostics

    public func runSpeedTest() async {
        guard !isBenchmarking else { return }
        isBenchmarking = true
        latencies = [:]
        defer { isBenchmarking = false }

        let currentProfiles = profiles
        let tester = latencyTester
        await withTaskGroup(of: LatencyResult.self) { group in
            for profile in currentProfiles {
                guard let targetIP = profile.ipv4Servers.first ?? profile.ipv6Servers.first else {
                    continue
                }
                let profileID = profile.id
                group.addTask {
                    let ms = await tester.measureLatency(serverIP: targetIP)
                    return LatencyResult(profileID: profileID, milliseconds: ms, failed: ms == nil)
                }
            }
            for await result in group {
                if profiles.contains(where: { $0.id == result.profileID }) {
                    latencies[result.profileID] = result
                }
            }
        }
        showToast(L10n.tr("Speed test complete", fr: "Test de latence terminé"))
    }

    public func flushDNSCache() async {
        lastError = nil
        do {
            try await backend.flushDNSCache(allowInteraction: true)
            showToast(L10n.tr("DNS cache flushed", fr: "Cache DNS vidé"))
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Profile Management

    public func addProfile(_ profile: DNSProfile) {
        profiles.append(profile)
        persistProfiles()
    }

    public func updateProfile(_ profile: DNSProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        let serversChanged = profiles[index].allServers != profile.allServers
        profiles[index] = profile
        if serversChanged {
            latencies.removeValue(forKey: profile.id)
        }
        persistProfiles()
        refreshDNSForSelectedService()
    }

    public func duplicateProfile(_ profile: DNSProfile) {
        let copy = DNSProfile(
            name: "\(profile.name) Copy",
            ipv4Servers: profile.ipv4Servers,
            ipv6Servers: profile.ipv6Servers,
            searchDomains: profile.searchDomains,
            accentColorName: profile.accentColorName,
            isBuiltIn: false
        )
        profiles.append(copy)
        persistProfiles()
    }

    public func deleteProfile(id: UUID) {
        profiles.removeAll { $0.id == id }
        if activeProfileID == id {
            activeProfileID = nil
        }
        latencies.removeValue(forKey: id)
        persistProfiles()
    }

    public func moveProfiles(from source: IndexSet, to destination: Int) {
        let moving = source.sorted().map { profiles[$0] }
        let removedBeforeDestination = source.filter { $0 < destination }.count
        for index in source.sorted(by: >) {
            profiles.remove(at: index)
        }
        let insertionIndex = max(0, min(destination - removedBeforeDestination, profiles.count))
        profiles.insert(contentsOf: moving, at: insertionIndex)
        persistProfiles()
    }

    public func resetBuiltInProfiles() {
        do {
            profiles = try profileStore.resetToDefaults()
            refreshDNSForSelectedService()
            showToast("Reset to default DNS profiles")
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func persistProfiles() {
        do {
            try profileStore.save(profiles)
        } catch {
            lastError = "Failed to save profiles: \(error.localizedDescription)"
        }
    }

    // MARK: - Helper Lifecycle

    public func installHelper() async {
        lastError = nil
        do {
            try HelperRegistrationManager.register()
            await refreshBackendMode()
            switch backendMode {
            case .privilegedHelper:
                showToast(L10n.tr("Privileged helper enabled", fr: "Helper privilégié activé"))
            case .helperRequiresApproval:
                showToast(L10n.tr("Approve ResolvBar in System Settings → Login Items", fr: "Autorisez ResolvBar dans Réglages Système → Ouverture"))
            case .authorizationFallback:
                showToast(L10n.tr("Helper registered", fr: "Helper enregistré"))
            }
        } catch {
            lastError = "Could not enable helper: \(error.localizedDescription)"
        }
    }

    public func uninstallHelper() async {
        lastError = nil
        do {
            try await HelperRegistrationManager.unregister()
            await refreshBackendMode()
            showToast(L10n.tr("Privileged helper uninstalled", fr: "Helper privilégié désinstallé"))
        } catch {
            lastError = "Could not uninstall helper: \(error.localizedDescription)"
        }
    }

    public func handleApplicationWillTerminate() async {
        cancelPauseTimer()
        networkMonitor?.stop()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if settings.restoreOriginalDNSOnQuit {
            await restoreAllOriginalBackups()
        }
    }

    // MARK: - Helpers

    private func showToast(_ message: String) {
        toastTask?.cancel()
        statusToast = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard let self, !Task.isCancelled else { return }
            self.statusToast = nil
        }
    }

    private static func loadSettings(from url: URL) -> AppSettings {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return AppSettings()
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(AppSettings.self, from: data)
        } catch {
            Self.logger.error("Failed to decode settings: \(error.localizedDescription, privacy: .public)")
            return AppSettings()
        }
    }

    private func saveSettings() {
        do {
            let data = try JSONEncoder().encode(settings)
            try AppSupportPaths.writeAtomically(data, to: settingsFileURL)
        } catch {
            Self.logger.error("Failed to save settings: \(error.localizedDescription, privacy: .public)")
        }
    }
}
