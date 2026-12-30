import ResolvbarCore
import ResolvbarHelperShared
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var manager: DNSManager

    var body: some View {
        TabView {
            ProfilesSettingsView(manager: manager)
                .tabItem {
                    Label(L10n.tr("Profiles", fr: "Profils"), systemImage: "list.bullet.rectangle")
                }

            WiFiRulesSettingsView(manager: manager)
                .tabItem {
                    Label("Wi-Fi", systemImage: "wifi")
                }

            GeneralSettingsTab(manager: manager)
                .tabItem {
                    Label(L10n.tr("General", fr: "Général"), systemImage: "gearshape")
                }

            SecuritySettingsTab(manager: manager)
                .tabItem {
                    Label(L10n.tr("Security", fr: "Sécurité"), systemImage: "lock.shield")
                }

            AboutSettingsTab(manager: manager)
                .tabItem {
                    Label(L10n.tr("About", fr: "À propos"), systemImage: "info.circle")
                }
        }
        .frame(width: 560, height: 440)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var manager: DNSManager
    @State private var launchAtLogin = LaunchAtLoginManager.isEnabled
    @State private var launchError: String?

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin },
            set: { enabled in
                do {
                    try LaunchAtLoginManager.setEnabled(enabled)
                    launchError = nil
                    launchAtLogin = LaunchAtLoginManager.isEnabled
                } catch {
                    launchError = error.localizedDescription
                    launchAtLogin = LaunchAtLoginManager.isEnabled
                }
            }
        )
    }

    var body: some View {
        Form {
            Section(L10n.tr("Startup", fr: "Démarrage")) {
                Toggle(L10n.tr("Launch Resolvbar at login", fr: "Lancer Resolvbar au démarrage"), isOn: launchAtLoginBinding)

                if let launchError {
                    Text(launchError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section(L10n.tr("Behavior", fr: "Comportement")) {
                Picker(L10n.tr("Captive Portal Pause Duration", fr: "Durée de pause portail captif"), selection: $manager.settings.pauseDurationMinutes) {
                    Text(L10n.tr("2 minutes", fr: "2 minutes")).tag(2)
                    Text(L10n.tr("5 minutes", fr: "5 minutes")).tag(5)
                    Text(L10n.tr("10 minutes", fr: "10 minutes")).tag(10)
                    Text(L10n.tr("15 minutes", fr: "15 minutes")).tag(15)
                }

                Toggle(L10n.tr("Restore original DNS when quitting Resolvbar", fr: "Restaurer le DNS d'origine en quittant Resolvbar"), isOn: $manager.settings.restoreOriginalDNSOnQuit)

                Picker(L10n.tr("Menu Bar Style", fr: "Style de la barre des menus"), selection: $manager.settings.menuBarDisplayStyle) {
                    ForEach(MenuBarDisplayStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
        .onAppear {
            launchAtLogin = LaunchAtLoginManager.isEnabled
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launchAtLogin = LaunchAtLoginManager.isEnabled
        }
    }
}

private struct SecuritySettingsTab: View {
    @Bindable var manager: DNSManager

    var body: some View {
        Form {
            Section(L10n.tr("Privilege Backend", fr: "Mode de privilèges")) {
                HStack(spacing: 10) {
                    Image(systemName: manager.backendMode.isPrivilegedHelper ? "checkmark.shield.fill" : "touchid")
                        .font(.title2)
                        .foregroundStyle(manager.backendMode.isPrivilegedHelper ? .green : .orange)

                    VStack(alignment: .leading, spacing: 2) {
                        switch manager.backendMode {
                        case .privilegedHelper(let version):
                            Text(L10n.tr("Privileged Helper Active (v\(version))", fr: "Helper privilégié actif (v\(version))"))
                                .font(.body.weight(.semibold))
                            Text(L10n.tr("Zero-prompt switching via SMAppService + signed XPC.", fr: "Basculement sans mot de passe via SMAppService + XPC signé."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        case .helperRequiresApproval:
                            Text(L10n.tr("Helper Awaiting Approval", fr: "Helper en attente d'autorisation"))
                                .font(.body.weight(.semibold))
                            Text(L10n.tr("Enable Resolvbar in System Settings → General → Login Items & Extensions.", fr: "Activez Resolvbar dans Réglages Système → Général → Ouverture et extensions."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        case .authorizationFallback(let reason):
                            Text(L10n.tr("Touch ID / Admin Mode", fr: "Mode Touch ID / Admin"))
                                .font(.body.weight(.semibold))
                            Text(reason)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if CodeSigningInspector.currentTeamID() == nil {
                    Text(L10n.tr(
                        "This build is ad-hoc signed. To enable zero-prompt switching with the privileged helper, sign Resolvbar.app with a free Apple Development certificate in Xcode (see README).",
                        fr: "Cette build est signée ad-hoc. Pour activer le basculement sans mot de passe avec le helper privilégié, signez Resolvbar.app avec un certificat Apple Development gratuit dans Xcode (voir README)."
                    ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    HStack {
                        Button(L10n.tr("Install / Enable Helper", fr: "Installer / Activer le helper")) {
                            Task { await manager.installHelper() }
                        }
                        .disabled(manager.backendMode.isPrivilegedHelper || manager.backendMode == .helperRequiresApproval)

                        if manager.backendMode == .helperRequiresApproval {
                            Button(L10n.tr("Open Login Items…", fr: "Ouvrir Ouverture…")) {
                                SMAppService.openSystemSettingsLoginItems()
                            }
                        }

                        Button(L10n.tr("Uninstall Helper", fr: "Désinstaller le helper"), role: .destructive) {
                            Task { await manager.uninstallHelper() }
                        }
                        .disabled(HelperRegistrationManager.status() == .notRegistered)
                    }
                }

                if let error = manager.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if let toast = manager.statusToast {
                    Text(toast)
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            Section(L10n.tr("Safe Recovery", fr: "Restauration sûre")) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("Original DNS Backup", fr: "Sauvegarde DNS d'origine"))
                            .font(.body.weight(.medium))
                        Text(manager.hasBackupForSelectedService
                             ? L10n.tr("Pre-Resolvbar configuration is safely stored locally (0600).", fr: "Votre configuration d'avant Resolvbar est sauvegardée localement (0600).")
                             : L10n.tr("No backup recorded yet for the current network service.", fr: "Aucune sauvegarde enregistrée pour l'interface actuelle."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L10n.tr("Restore Original DNS", fr: "Restaurer le DNS d'origine")) {
                        Task { await manager.restoreOriginalBackup() }
                    }
                    .disabled(!manager.hasBackupForSelectedService || manager.isApplying)
                }
            }

            Section(L10n.tr("Security Guarantees", fr: "Garanties de sécurité")) {
                Label(L10n.tr("Zero shell execution — native SystemConfiguration API only", fr: "Zéro commande shell — API native SystemConfiguration uniquement"), systemImage: "checkmark.circle")
                    .font(.caption)
                Label(L10n.tr("Stateless root helper with XPC Team ID & admin-group verification", fr: "Helper root stateless avec vérification XPC Team ID et groupe admin"), systemImage: "checkmark.circle")
                    .font(.caption)
                Label(L10n.tr("Zero telemetry, zero third-party dependencies", fr: "Zéro télémétrie, zéro dépendance tierce"), systemImage: "checkmark.circle")
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
        .padding(8)
        .task {
            await manager.refreshBackendMode()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await manager.refreshBackendMode() }
        }
    }
}

private struct AboutSettingsTab: View {
    @Bindable var manager: DNSManager

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 64, height: 64)

            VStack(spacing: 4) {
                Text("Resolvbar")
                    .font(.title2.weight(.bold))
                Text("Version \(ResolvbarConstants.appVersion) · MIT License")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(L10n.tr(
                "Fast, lightweight macOS menu bar DNS switcher built in pure Swift 6 with zero third-party dependencies.",
                fr: "Switcher DNS macOS rapide et léger pour la barre des menus, écrit en pur Swift 6 sans dépendance tierce."
            ))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Button {
                        Task { await manager.checkForUpdates(force: true) }
                    } label: {
                        HStack(spacing: 6) {
                            if manager.isCheckingForUpdates {
                                ProgressView().controlSize(.mini)
                            }
                            Text(L10n.tr("Check for Updates", fr: "Vérifier les mises à jour"))
                        }
                    }
                    .controlSize(.small)
                    .disabled(manager.isCheckingForUpdates)

                    if let update = manager.availableUpdate {
                        Link(
                            L10n.tr("Download v\(update.version)", fr: "Télécharger v\(update.version)"),
                            destination: update.releasePageURL
                        )
                        .font(.caption.weight(.semibold))
                    } else if let status = manager.lastUpdateCheckStatus {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(
                    L10n.tr("Check automatically on launch (GitHub Releases)", fr: "Vérifier automatiquement au lancement (GitHub Releases)"),
                    isOn: $manager.settings.checkForUpdatesAutomatically
                )
                .font(.caption)
                .toggleStyle(.checkbox)
                .foregroundStyle(.secondary)
            }
            .padding(.top, 2)

            Divider().frame(maxWidth: 340)

            HStack(spacing: 16) {
                Link("GitHub", destination: URL(string: "https://github.com/mosdevstudio/resolvbar")!)
                Link(L10n.tr("Security", fr: "Sécurité"), destination: URL(string: "https://github.com/mosdevstudio/resolvbar/blob/main/SECURITY.md")!)
                Link(L10n.tr("Support on Ko-fi", fr: "Soutenir sur Ko-fi"), destination: URL(string: "https://ko-fi.com/mosdevstudio")!)
            }
            .font(.caption.weight(.medium))

            Text(L10n.tr(
                "Zero telemetry · Native SystemConfiguration API · Open Source (MIT)",
                fr: "Zéro télémétrie · API native SystemConfiguration · Open Source (MIT)"
            ))
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()
        }
        .padding(.top, 22)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
