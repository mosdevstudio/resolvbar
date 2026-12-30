import AppKit
import ResolvbarCore
import ResolvbarHelperShared
import SwiftUI

struct MenuBarPopoverView: View {
    @Bindable var manager: DNSManager
    @Environment(\.openSettings) private var openSettings
    @State private var isHoveringInterfacePicker = false
    @State private var hoveredHint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
            Divider().opacity(0.55)

            // Fixed-height action slot prevents MenuBarExtra window height changes
            // (which cause macOS Liquid Glass NSPanel corner-mask glitches on resize).
            ZStack {
                if manager.pauseState.isPausedOrPending {
                    pauseBannerSection
                } else if manager.isUsingCustomDNS {
                    captivePortalActionRow
                } else {
                    dhcpInfoRow
                }
            }
            .frame(height: 50)
            Divider().opacity(0.55)

            profilesSection

            Divider().opacity(0.55)
            footerSection

            Divider().opacity(0.45)
            inlineStatusBar
                .frame(height: 30)
        }
        .frame(width: 320, alignment: .top)
        .onAppear {
            manager.refreshNetworkState()
            manager.scheduleReachabilityCheck()
            Task {
                await manager.refreshBackendMode()
                if manager.settings.wifiAutoSwitchEnabled {
                    manager.refreshSSIDState()
                    await manager.evaluateWiFiRuleIfNeeded(force: false)
                }
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: manager.isUsingCustomDNS ? "globe" : "network")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(statusColor)
                    Text("Resolvbar")
                        .font(.system(size: 13.5, weight: .semibold))
                }

                Spacer()

                statusBadge
            }

            HStack(spacing: 8) {
                if manager.services.count > 1 {
                    Menu {
                        Button {
                            manager.selectNetworkService(DNSManager.allActiveInterfacesID)
                        } label: {
                            HStack {
                                Text(L10n.tr("All Active Interfaces", fr: "Toutes les interfaces"))
                                if manager.isAllActiveInterfacesSelected {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }

                        Divider()

                        ForEach(manager.services) { service in
                            Button {
                                manager.selectNetworkService(service.id)
                            } label: {
                                HStack {
                                    Text(service.name)
                                    if !manager.isAllActiveInterfacesSelected && service.id == manager.selectedService?.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: manager.isAllActiveInterfacesSelected ? "rectangle.stack" : interfaceIcon(for: manager.selectedService))
                                .font(.system(size: 10.5, weight: .medium))
                            Text(manager.selectedInterfaceDisplayName)
                                .font(.system(size: 11.5, weight: .medium))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Color.primary.opacity(isHoveringInterfacePicker ? 0.12 : 0.07),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(manager.isApplying)
                    .onHover { isHoveringInterfacePicker = $0 }
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: interfaceIcon(for: manager.selectedService))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text(manager.selectedService?.name ?? L10n.tr("No Network", fr: "Aucun réseau"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                Text(currentDNSSummary)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var statusBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)
            Text(statusTitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(statusColor)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(statusColor.opacity(0.15), in: Capsule())
        .overlay(
            Capsule()
                .stroke(statusColor.opacity(0.24), lineWidth: 0.75)
        )
    }

    private var statusColor: Color {
        switch manager.pauseState {
        case .paused: return .orange
        case .resumePendingAuth: return .red
        case .inactive: return manager.isUsingCustomDNS ? .green : .secondary
        }
    }

    private var statusTitle: String {
        switch manager.pauseState {
        case .paused: return L10n.tr("Paused", fr: "En pause")
        case .resumePendingAuth: return L10n.tr("Resume Needed", fr: "Reprise requise")
        case .inactive: return manager.isUsingCustomDNS ? L10n.tr("Custom DNS", fr: "DNS perso") : "DHCP"
        }
    }

    private var currentDNSSummary: String {
        let servers = manager.configuredDNS.servers.isEmpty
            ? manager.effectiveDNS.servers
            : manager.configuredDNS.servers
        if servers.isEmpty {
            return L10n.tr("Automatic (DHCP)", fr: "Automatique (DHCP)")
        }
        return servers.prefix(2).joined(separator: ", ")
    }

    // MARK: - Captive Portal Action Slot (Fixed 50pt)

    private var dhcpInfoRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "network")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Text(L10n.tr("Using automatic network DNS (DHCP)", fr: "DNS automatique du réseau (DHCP)"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var captivePortalActionRow: some View {
        let unreachable = manager.isCustomDNSUnreachable
        return Button {
            Task { await manager.pauseForCaptivePortal() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: unreachable ? "exclamationmark.triangle.fill" : "wifi.exclamationmark")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.orange)
                Text(unreachable
                     ? L10n.tr(
                         "DNS unreachable — Pause \(manager.settings.pauseDurationMinutes) min",
                         fr: "DNS injoignable — Pause \(manager.settings.pauseDurationMinutes) min"
                     )
                     : L10n.tr(
                         "Pause DNS · \(manager.settings.pauseDurationMinutes) min",
                         fr: "Pause DNS · \(manager.settings.pauseDurationMinutes) min"
                     ))
                    .font(.system(size: 12, weight: unreachable ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "pause.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(unreachable ? .orange : .secondary)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(unreachable ? Color.orange.opacity(0.11) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(PopoverRowButtonStyle(isSelected: false, verticalInset: unreachable ? 0 : 4))
        .disabled(manager.isApplying)
        .help(L10n.tr("Temporarily switch to DHCP (e.g. hotel/café Wi-Fi portals)", fr: "Basculer temporairement en DHCP (ex. portail Wi-Fi d'hôtel/café)"))
        .onHover { hovering in
            hoveredHint = hovering
                ? (unreachable
                   ? L10n.tr("Port 53 appears blocked — pause custom DNS to use Wi-Fi", fr: "Le port 53 semble bloqué — mettre en pause pour débloquer le Wi-Fi")
                   : L10n.tr("Temporarily use DHCP for captive Wi-Fi portals", fr: "Passer temporairement en DHCP (portail Wi-Fi)"))
                : nil
        }
    }

    @ViewBuilder
    private var pauseBannerSection: some View {
        switch manager.pauseState {
        case .paused(let serviceIDs, _, _, let resumeAt):
            let pausedTitle: String = {
                if serviceIDs.count > 1 {
                    return L10n.tr("Paused · \(serviceIDs.count) Interfaces", fr: "En pause · \(serviceIDs.count) interfaces")
                }
                if let first = serviceIDs.first, let name = manager.services.first(where: { $0.id == first })?.name {
                    return L10n.tr("Paused · \(name)", fr: "En pause · \(name)")
                }
                return L10n.tr("Captive Portal Pause", fr: "Pause portail captif")
            }()
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int(resumeAt.timeIntervalSince(context.date)))
                let minutes = remaining / 60
                let seconds = remaining % 60
                HStack(spacing: 8) {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(pausedTitle)
                            .font(.system(size: 12, weight: .semibold))
                        Text(String(format: L10n.tr("Resumes in %d:%02d", fr: "Reprise dans %d:%02d"), minutes, seconds))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("+5m") {
                        manager.extendPause(minutes: 5)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(L10n.tr("Resume", fr: "Reprendre")) {
                        Task { await manager.resumeFromPause() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.orange.opacity(0.09))
            }

        case .resumePendingAuth(_, let profileID, _):
            let name = profileID.flatMap { id in manager.profiles.first { $0.id == id }?.name } ?? L10n.tr("Custom DNS", fr: "DNS personnalisé")
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.tr("Pause Ended", fr: "Pause terminée"))
                        .font(.system(size: 12, weight: .semibold))
                    Text(L10n.tr("Resume \(name) or stay on DHCP", fr: "Reprendre \(name) ou rester en DHCP"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(L10n.tr("Dismiss", fr: "Ignorer")) {
                    manager.dismissPendingPause()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(L10n.tr("Resume", fr: "Reprendre")) {
                    Task { await manager.resumeFromPause() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.red.opacity(0.09))

        case .inactive:
            EmptyView()
        }
    }

    // MARK: - Profiles List

    private var profilesSection: some View {
        let isDHCPActive = !manager.isUsingCustomDNS && !manager.pauseState.isPausedOrPending

        return VStack(alignment: .leading, spacing: 2) {
            Button {
                Task { await manager.selectAutomaticDHCP() }
            } label: {
                HStack(spacing: 10) {
                    Circle()
                        .fill(Color.secondary.opacity(0.5))
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.tr("Automatic (DHCP)", fr: "Automatique (DHCP)"))
                            .font(.system(size: 13, weight: isDHCPActive ? .semibold : .medium))
                        Text(L10n.tr("Use network-provided DNS", fr: "Utiliser le DNS fourni par le réseau"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isDHCPActive {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(PopoverRowButtonStyle(isSelected: isDHCPActive))
            .disabled(manager.isApplying)

            Divider().padding(.horizontal, 14).padding(.vertical, 3).opacity(0.5)

            if manager.profiles.isEmpty {
                Text(L10n.tr("No custom profiles — add one in Settings.", fr: "Aucun profil personnalisé — ajoutez-en un dans Réglages."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 16)
            } else if manager.profiles.count <= 6 {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(manager.profiles) { profile in
                        profileRow(profile)
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(manager.profiles) { profile in
                            profileRow(profile)
                        }
                    }
                }
                .frame(height: 264)
            }
        }
        .padding(.vertical, 6)
    }

    private func profileRow(_ profile: DNSProfile) -> some View {
        let isActive = manager.activeProfileID == profile.id
        let latency = manager.latencies[profile.id]

        return Button {
            Task { await manager.selectProfile(profile) }
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(ProfileAccentColor.color(for: profile.accentColorName))
                    .frame(width: 8, height: 8)

                VStack(alignment: .leading, spacing: 1) {
                    Text(profile.name)
                        .font(.system(size: 13, weight: isActive ? .semibold : .medium))
                    Text(profile.primaryAddressSummary)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                if let latency {
                    latencyPill(latency)
                }

                if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.green)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(PopoverRowButtonStyle(isSelected: isActive))
        .disabled(manager.isApplying)
    }

    @ViewBuilder
    private func latencyPill(_ result: LatencyResult) -> some View {
        if let ms = result.milliseconds {
            let color: Color = ms < 25 ? .green : (ms < 80 ? .orange : .red)
            HStack(spacing: 4) {
                Circle()
                    .fill(color)
                    .frame(width: 5, height: 5)
                Text(result.usedIPv6
                     ? "\(Int(ms.rounded())) ms · v6"
                     : "\(Int(ms.rounded())) ms")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.16), in: Capsule())
        } else {
            HStack(spacing: 4) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 5, height: 5)
                Text("Timeout")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Color.red.opacity(0.16), in: Capsule())
        }
    }

    // MARK: - Footer & Fixed Inline Status Bar (30pt)

    private var footerSection: some View {
        HStack(spacing: 4) {
            Button {
                Task { await manager.runSpeedTest() }
            } label: {
                HStack(spacing: 5) {
                    if manager.isBenchmarking {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                            .font(.system(size: 11.5))
                    }
                    Text(L10n.tr("Speed", fr: "Vitesse"))
                        .font(.system(size: 11.5, weight: .medium))
                }
            }
            .buttonStyle(PopoverFooterButtonStyle())
            .disabled(manager.isBenchmarking)
            .help(L10n.tr("Measure DNS latency across all profiles", fr: "Mesurer la latence DNS de tous les profils"))
            .onHover { hovering in
                hoveredHint = hovering ? L10n.tr("Measure DNS latency across all profiles", fr: "Mesurer la latence DNS de tous les profils") : nil
            }

            Button {
                Task { await manager.flushDNSCache() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 11.5))
                    Text(L10n.tr("Flush", fr: "Vider"))
                        .font(.system(size: 11.5, weight: .medium))
                }
            }
            .buttonStyle(PopoverFooterButtonStyle())
            .disabled(manager.isApplying)
            .help(L10n.tr("Clear macOS DNS cache to apply changes immediately", fr: "Vider le cache DNS macOS pour appliquer immédiatement"))
            .onHover { hovering in
                hoveredHint = hovering ? L10n.tr("Clear macOS DNS cache immediately", fr: "Vider le cache DNS macOS immédiatement") : nil
            }

            Spacer()

            Button {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12.5))
            }
            .buttonStyle(PopoverFooterButtonStyle())
            .keyboardShortcut(",", modifiers: .command)
            .help(L10n.tr("Settings (⌘,)", fr: "Réglages (⌘,)"))
            .onHover { hovering in
                hoveredHint = hovering ? L10n.tr("Open Settings (⌘,)", fr: "Ouvrir les Réglages (⌘,)") : nil
            }

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 12.5))
            }
            .buttonStyle(PopoverFooterButtonStyle())
            .keyboardShortcut("q", modifiers: .command)
            .help(L10n.tr("Quit Resolvbar (⌘Q)", fr: "Quitter Resolvbar (⌘Q)"))
            .onHover { hovering in
                hoveredHint = hovering ? L10n.tr("Quit Resolvbar (⌘Q)", fr: "Quitter Resolvbar (⌘Q)") : nil
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    @ViewBuilder
    private var inlineStatusBar: some View {
        if let error = manager.lastError {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
                    .font(.system(size: 11))
                Text(error)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Button {
                    manager.lastError = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.red.opacity(0.11))
        } else if let toast = manager.statusToast {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 11))
                Text(toast)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.green.opacity(0.10))
        } else if let hoveredHint {
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 10.5))
                Text(hoveredHint)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.primary.opacity(0.035))
        } else if let suggestion = manager.pendingWiFiRuleSuggestion {
            HStack(spacing: 6) {
                Image(systemName: "wifi")
                    .foregroundStyle(.blue)
                    .font(.system(size: 10.5))
                Text("\(suggestion.ssid) → \(manager.targetDisplayName(suggestion.target))")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Button(L10n.tr("Apply", fr: "Activer")) {
                    Task { await manager.applyPendingWiFiSuggestion() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
                .disabled(manager.isApplying)
                Button {
                    manager.dismissPendingWiFiSuggestion()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.blue.opacity(0.09))
        } else if let fastest = manager.fastestBenchmarkProfile,
                  fastest.profile.id != manager.activeProfileID {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 10))
                Text(L10n.tr(
                    "Fastest: \(fastest.profile.name) (\(Int(fastest.milliseconds.rounded())) ms)",
                    fr: "Plus rapide : \(fastest.profile.name) (\(Int(fastest.milliseconds.rounded())) ms)"
                ))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Button(L10n.tr("Use", fr: "Activer")) {
                    Task { await manager.selectFastestProfile() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
                .disabled(manager.isApplying)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.green.opacity(0.09))
        } else {
            HStack(spacing: 6) {
                Circle()
                    .fill(manager.backendMode.isPrivilegedHelper ? Color.green : Color.secondary.opacity(0.5))
                    .frame(width: 5.5, height: 5.5)
                Text(manager.backendMode.isPrivilegedHelper
                     ? L10n.tr("Privileged Helper Active", fr: "Helper privilégié actif")
                     : L10n.tr("Touch ID / Admin Mode", fr: "Mode Touch ID / Admin"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("v\(ResolvbarConstants.appVersion)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.primary.opacity(0.025))
        }
    }

    private func interfaceIcon(for service: NetworkServiceDescriptor?) -> String {
        guard let type = service?.interfaceType else { return "network" }
        if type == "IEEE80211" { return "wifi" }
        return "cable.connector"
    }
}

enum ProfileAccentColor {
    static let allNames = ["blue", "orange", "indigo", "green", "purple", "pink", "teal"]

    static func color(for name: String) -> Color {
        switch name {
        case "orange": return .orange
        case "indigo": return .indigo
        case "green": return .green
        case "purple": return .purple
        case "pink": return .pink
        case "teal": return .teal
        default: return .blue
        }
    }
}

struct PopoverRowButtonStyle: ButtonStyle {
    let isSelected: Bool
    var verticalInset: CGFloat = 0

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? 1.0 : 0.5)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(backgroundColor(isPressed: configuration.isPressed))
                    .padding(.horizontal, 6)
                    .padding(.vertical, verticalInset)
            )
            .onHover { isHovering = $0 }
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        if isPressed {
            return Color.primary.opacity(0.15)
        }
        if isSelected {
            return Color.primary.opacity(isHovering ? 0.12 : 0.08)
        }
        return isHovering ? Color.primary.opacity(0.07) : Color.clear
    }
}

struct PopoverFooterButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isHovering && isEnabled ? .primary : .secondary)
            .opacity(isEnabled ? 1.0 : 0.45)
            .frame(height: 26)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? Color.primary.opacity(0.14)
                            : (isHovering && isEnabled ? Color.primary.opacity(0.08) : Color.clear)
                    )
            )
            .onHover { isHovering = $0 }
    }
}
