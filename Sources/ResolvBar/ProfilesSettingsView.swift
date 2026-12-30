import ResolvBarCore
import ResolvBarHelperShared
import SwiftUI

struct ProfilesSettingsView: View {
    @Bindable var manager: DNSManager
    @State private var editingProfile: DNSProfile?
    @State private var isAddingNew = false
    @State private var selectedID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.tr("DNS Profiles", fr: "Profils DNS"))
                    .font(.headline)
                Spacer()
                Button(L10n.tr("Reset Defaults", fr: "Réinitialiser")) {
                    manager.resetBuiltInProfiles()
                }
                .controlSize(.small)

                Button {
                    isAddingNew = true
                } label: {
                    Label(L10n.tr("Add Profile", fr: "Ajouter"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            List(selection: $selectedID) {
                ForEach(manager.profiles) { profile in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(ProfileAccentColor.color(for: profile.accentColorName))
                            .frame(width: 9, height: 9)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(profile.name)
                                    .font(.body.weight(.medium))
                                if profile.isBuiltIn {
                                    Text(L10n.tr("Built-in", fr: "Intégré"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.secondary.opacity(0.12), in: Capsule())
                                }
                            }
                            Text(profile.allServers.joined(separator: ", "))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        Button {
                            editingProfile = profile
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.borderless)
                        .help("Edit Profile")

                        Button {
                            manager.duplicateProfile(profile)
                        } label: {
                            Image(systemName: "plus.square.on.square")
                        }
                        .buttonStyle(.borderless)
                        .help("Duplicate Profile")

                        Button(role: .destructive) {
                            manager.deleteProfile(id: profile.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Delete Profile")
                    }
                    .padding(.vertical, 2)
                }
                .onMove { source, destination in
                    manager.moveProfiles(from: source, to: destination)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .padding(20)
        .sheet(isPresented: $isAddingNew) {
            ProfileEditorSheet(existing: nil) { newProfile in
                manager.addProfile(newProfile)
            }
        }
        .sheet(item: $editingProfile) { profile in
            ProfileEditorSheet(existing: profile) { updated in
                manager.updateProfile(updated)
            }
        }
    }
}

private struct ProfileEditorSheet: View {
    let existing: DNSProfile?
    let onSave: (DNSProfile) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var ipv4Text: String
    @State private var ipv6Text: String
    @State private var searchDomainsText: String
    @State private var accentColorName: String
    @State private var validationError: String?

    init(existing: DNSProfile?, onSave: @escaping (DNSProfile) -> Void) {
        self.existing = existing
        self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _ipv4Text = State(initialValue: existing?.ipv4Servers.joined(separator: ", ") ?? "")
        _ipv6Text = State(initialValue: existing?.ipv6Servers.joined(separator: ", ") ?? "")
        _searchDomainsText = State(initialValue: existing?.searchDomains.joined(separator: ", ") ?? "")
        _accentColorName = State(initialValue: existing?.accentColorName ?? "blue")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(existing == nil
                 ? L10n.tr("New DNS Profile", fr: "Nouveau profil DNS")
                 : L10n.tr("Edit DNS Profile", fr: "Modifier le profil DNS"))
                .font(.headline)

            Form {
                TextField(L10n.tr("Name", fr: "Nom"), text: $name, prompt: Text("e.g. Cloudflare, Homelab"))

                TextField(L10n.tr("IPv4 Servers", fr: "Serveurs IPv4"), text: $ipv4Text, prompt: Text("1.1.1.1, 1.0.0.1"))
                    .font(.system(.body, design: .monospaced))

                TextField(L10n.tr("IPv6 Servers (optional)", fr: "Serveurs IPv6 (optionnel)"), text: $ipv6Text, prompt: Text("2606:4700:4700::1111"))
                    .font(.system(.body, design: .monospaced))

                TextField(L10n.tr("Search Domains (optional)", fr: "Domaines de recherche (optionnel)"), text: $searchDomainsText, prompt: Text("home.arpa, corp.local"))
                    .font(.system(.body, design: .monospaced))

                HStack(spacing: 8) {
                    Text(L10n.tr("Accent", fr: "Couleur"))
                    Spacer()
                    ForEach(ProfileAccentColor.allNames, id: \.self) { colorName in
                        Button {
                            accentColorName = colorName
                        } label: {
                            Circle()
                                .fill(ProfileAccentColor.color(for: colorName))
                                .frame(width: 16, height: 16)
                                .overlay(
                                    Circle()
                                        .stroke(Color.primary, lineWidth: accentColorName == colorName ? 2 : 0)
                                        .padding(-2)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .formStyle(.grouped)

            if let validationError {
                Label(validationError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button(L10n.tr("Cancel", fr: "Annuler")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.tr("Save", fr: "Enregistrer")) { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            validationError = "Profile name cannot be empty."
            return
        }

        let rawIPv4 = parseList(ipv4Text)
        let rawIPv6 = parseList(ipv6Text)
        let rawDomains = parseList(searchDomainsText)

        for ip in rawIPv4 where !IPAddressValidator.isValidIPv4(ip) {
            validationError = "Invalid IPv4 address: \(ip)"
            return
        }
        for ip in rawIPv6 where !IPAddressValidator.isValidIPv6(ip) {
            validationError = "Invalid IPv6 address: \(ip)"
            return
        }
        guard !rawIPv4.isEmpty || !rawIPv6.isEmpty else {
            validationError = "Provide at least one IPv4 or IPv6 DNS server."
            return
        }

        let validatedIPv4: [String]
        let validatedIPv6: [String]
        let validatedDomains: [String]
        do {
            validatedIPv4 = try IPAddressValidator.validateServers(rawIPv4)
            validatedIPv6 = try IPAddressValidator.validateServers(rawIPv6)
            validatedDomains = try IPAddressValidator.validateSearchDomains(rawDomains)
        } catch {
            validationError = error.localizedDescription
            return
        }

        let profile = DNSProfile(
            id: existing?.id ?? UUID(),
            name: trimmedName,
            ipv4Servers: validatedIPv4,
            ipv6Servers: validatedIPv6,
            searchDomains: validatedDomains,
            accentColorName: accentColorName,
            isBuiltIn: existing?.isBuiltIn ?? false
        )
        onSave(profile)
        dismiss()
    }

    private func parseList(_ text: String) -> [String] {
        text
            .components(separatedBy: CharacterSet(charactersIn: ",\n "))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
