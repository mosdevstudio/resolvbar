import Foundation
import ResolvbarHelperShared
import ServiceManagement

/// Manages "Launch at Login" cleanly:
/// 1. Tries Apple's native `SMAppService.mainApp` first (works seamlessly on signed builds in `/Applications`).
/// 2. Falls back to a standard user LaunchAgent plist (`~/Library/LaunchAgents/com.resolvbar.app.launchatlogin.plist`)
///    when `SMAppService.mainApp` returns `Operation not permitted` on ad-hoc signed builds.
public enum LaunchAtLoginManager {
    private static let agentLabel = "com.resolvbar.app.launchatlogin"

    public static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    public static var isEnabled: Bool {
        if SMAppService.mainApp.status == .enabled {
            return true
        }
        return FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    public static func setEnabled(_ enabled: Bool, agentURL: URL? = nil, executablePath: String? = nil) throws {
        let plistURL = agentURL ?? launchAgentURL

        if enabled {
            // 1. Try native SMAppService first when running from a real app bundle
            if agentURL == nil {
                do {
                    try SMAppService.mainApp.register()
                    if SMAppService.mainApp.status == .enabled {
                        try? FileManager.default.removeItem(at: plistURL)
                        return
                    }
                } catch {
                    // Fall through to user LaunchAgent fallback (e.g. ad-hoc signed build -> EPERM)
                }
            }

            // 2. User LaunchAgent fallback (no root, no shell, 0600 permissions)
            let execPath = executablePath ?? Bundle.main.executablePath ?? ""
            guard !execPath.isEmpty, FileManager.default.isExecutableFile(atPath: execPath) else {
                throw NSError(
                    domain: "com.resolvbar.launchatlogin",
                    code: 1,
                    userInfo: [
                        NSLocalizedDescriptionKey: L10n.tr(
                            "Move Resolvbar.app to /Applications before enabling Launch at Login.",
                            fr: "Déplacez Resolvbar.app dans /Applications avant d'activer le lancement au démarrage."
                        )
                    ]
                )
            }

            let plist: [String: Any] = [
                "Label": agentLabel,
                "AssociatedBundleIdentifiers": [ResolvbarConstants.appBundleID],
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": false,
                "ProcessType": "Interactive"
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try FileManager.default.createDirectory(
                at: plistURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: plistURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: plistURL.path)
        } else {
            if agentURL == nil && SMAppService.mainApp.status != .notRegistered {
                try? SMAppService.mainApp.unregister()
            }
            if FileManager.default.fileExists(atPath: plistURL.path) {
                try FileManager.default.removeItem(at: plistURL)
            }
        }
    }
}
