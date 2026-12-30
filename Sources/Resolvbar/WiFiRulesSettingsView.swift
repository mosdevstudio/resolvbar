import AppKit
import ResolvbarCore
import SwiftUI

struct WiFiRulesSettingsView: View {
    @Bindable var manager: DNSManager
    @State private var newSSID = ""
    @State private var newTarget: WiFiRuleTarget = .automaticDHCP
    @State private var isAddingRule = false

    private var autoSwitchBinding: Binding<Bool> {
        Binding(
            get: { manager.settings.wifiAutoSwitchEnabled },
            set: { manager.setWiFiAutoSwitchEnabled($0) }
        )
    }

    private var defaultTargetBinding: Binding<String> {
        Binding(
            get: {
                switch manager.settings.defaultWiFiTarget {
                case nil: return "__NONE__"
                case .automaticDHCP: return "__DHCP__"
                case .profile(let id): return id.uuidString
                }
            },
            set: { value in
                switch value {
                case "__NONE__":
                    manager.settings.defaultWiFiTarget = nil
                case "__DHCP__":
                    manager.settings.defaultWiFiTarget = .automaticDHCP
                default:
                    if let uuid = UUID(uuidString: value) {
                        manager.settings.defaultWiFiTarget = .profile(uuid)
                    }
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("Wi-Fi Auto-Switch", fr: "Règles par Wi-Fi"))
                        .font(.headline)
                    Text(L10n.tr(
                        "100% opt-in. Location access is only requested when enabled, strictly to read the local Wi-Fi SSID.",
                        fr: "100 % optionnel. La localisation n'est demandée que si activé, uniquement pour lire le nom du Wi-Fi localement."
                    ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: autoSwitchBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            if manager.settings.wifiAutoSwitchEnabled {
                if manager.locationAuthState != .authorized {
                    HStack(spacing: 10) {
                        Image(systemName: "location.slash.fill")
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.tr("Location permission required by macOS to read Wi-Fi names", fr: "Permission Localisation requise par macOS pour lire le nom du Wi-Fi"))
                                .font(.caption.weight(.semibold))
                            Text(L10n.tr("Resolvbar never tracks or sends your location.", fr: "Resolvbar ne suit ni n'envoie jamais votre position."))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if manager.locationAuthState == .notDetermined {
                            Button(L10n.tr("Allow", fr: "Autoriser")) {
                                manager.requestWiFiLocationPermission()
                            }
                            .controlSize(.small)
                        } else {
                            Button(L10n.tr("Open Settings…", fr: "Ouvrir Réglages…")) {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                }

                HStack(spacing: 8) {
                    if let ssid = manager.currentSSID {
                        Label(
                            L10n.tr("Current Wi-Fi: \(ssid)", fr: "Wi-Fi actuel : \(ssid)"),
                            systemImage: "wifi"
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    } else {
                        Label(
                            L10n.tr("No Wi-Fi SSID detected", fr: "Aucun SSID Wi-Fi détecté"),
                            systemImage: "wifi.slash"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        newSSID = manager.currentSSID ?? ""
                        if let firstProfile = manager.profiles.first {
                            newTarget = .profile(firstProfile.id)
                        } else {
                            newTarget = .automaticDHCP
                        }
                        isAddingRule = true
                    } label: {
                        Label(L10n.tr("Add Rule", fr: "Ajouter une règle"), systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if manager.settings.wifiRules.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "wifi")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Text(L10n.tr("No Wi-Fi rules yet", fr: "Aucune règle Wi-Fi"))
                            .font(.callout.weight(.medium))
                        Text(L10n.tr(
                            "Example: Home → Pi-hole, Office → Internal DNS, Everywhere else → Cloudflare.",
                            fr: "Exemple : Maison → Pi-hole, Bureau → DNS interne, Partout ailleurs → Cloudflare."
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
                } else {
                    List {
                        ForEach(manager.settings.wifiRules) { rule in
                            HStack(spacing: 10) {
                                Image(systemName: "wifi")
                                    .foregroundStyle(rule.isEnabled ? .blue : .secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(rule.ssid)
                                        .font(.body.weight(.medium))
                                    Text(manager.targetDisplayName(rule.target))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { rule.isEnabled },
                                    set: { _ in manager.toggleWiFiRule(id: rule.id) }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)

                                Button(role: .destructive) {
                                    manager.deleteWiFiRule(id: rule.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .listStyle(.inset(alternatesRowBackgrounds: true))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                }

                HStack {
                    Text(L10n.tr("Everywhere else", fr: "Partout ailleurs"))
                        .font(.callout.weight(.medium))
                    Spacer()
                    Picker("", selection: defaultTargetBinding) {
                        Text(L10n.tr("Do nothing", fr: "Ne rien faire")).tag("__NONE__")
                        Text(L10n.tr("Automatic (DHCP)", fr: "Automatique (DHCP)")).tag("__DHCP__")
                        Divider()
                        ForEach(manager.profiles) { profile in
                            Text(profile.name).tag(profile.id.uuidString)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 200)
                }

                if !manager.backendMode.isPrivilegedHelper {
                    Text(L10n.tr(
                        "In Touch ID mode, matching rules appear as a 1-click prompt in the menu bar. Sign with a free Apple Development certificate for silent auto-switching.",
                        fr: "En mode Touch ID, les règles correspondantes s'affichent en 1 clic dans le menu. Signez avec un certificat Apple Development gratuit pour un basculement silencieux."
                    ))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "wifi.circle")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text(L10n.tr("Wi-Fi Auto-Switch is Off", fr: "Les règles Wi-Fi sont désactivées"))
                        .font(.callout.weight(.semibold))
                    Text(L10n.tr(
                        "Enable to automatically match DNS profiles to specific Wi-Fi networks (e.g. Home → Pi-hole, Office → Corporate DNS, Elsewhere → Cloudflare).",
                        fr: "Activez cette option pour associer automatiquement un profil DNS à chaque réseau Wi-Fi (ex. Maison → Pi-hole, Bureau → DNS interne, Ailleurs → Cloudflare)."
                    ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(20)
        .onAppear {
            if manager.settings.wifiAutoSwitchEnabled {
                manager.refreshSSIDState()
            }
        }
        .sheet(isPresented: $isAddingRule) {
            AddWiFiRuleSheet(
                profiles: manager.profiles,
                initialSSID: newSSID,
                initialTarget: newTarget
            ) { ssid, target in
                manager.addWiFiRule(ssid: ssid, target: target)
            }
        }
    }
}

private struct AddWiFiRuleSheet: View {
    let profiles: [DNSProfile]
    let onSave: (String, WiFiRuleTarget) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var ssid: String
    @State private var selectedTag: String

    init(profiles: [DNSProfile], initialSSID: String, initialTarget: WiFiRuleTarget, onSave: @escaping (String, WiFiRuleTarget) -> Void) {
        self.profiles = profiles
        self.onSave = onSave
        _ssid = State(initialValue: initialSSID)
        switch initialTarget {
        case .automaticDHCP:
            _selectedTag = State(initialValue: "__DHCP__")
        case .profile(let id):
            _selectedTag = State(initialValue: id.uuidString)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.tr("New Wi-Fi Rule", fr: "Nouvelle règle Wi-Fi"))
                .font(.headline)

            Form {
                TextField(L10n.tr("Wi-Fi Name (SSID)", fr: "Nom du Wi-Fi (SSID)"), text: $ssid, prompt: Text("e.g. Home-WiFi"))

                Picker(L10n.tr("DNS Profile", fr: "Profil DNS"), selection: $selectedTag) {
                    Text(L10n.tr("Automatic (DHCP)", fr: "Automatique (DHCP)")).tag("__DHCP__")
                    Divider()
                    ForEach(profiles) { profile in
                        Text(profile.name).tag(profile.id.uuidString)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button(L10n.tr("Cancel", fr: "Annuler")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.tr("Save", fr: "Enregistrer")) {
                    let target: WiFiRuleTarget
                    if selectedTag == "__DHCP__" {
                        target = .automaticDHCP
                    } else if let uuid = UUID(uuidString: selectedTag) {
                        target = .profile(uuid)
                    } else {
                        target = .automaticDHCP
                    }
                    onSave(ssid, target)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(ssid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}
