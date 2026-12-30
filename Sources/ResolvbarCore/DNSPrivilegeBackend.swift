import ResolvbarHelperShared
import Foundation
import Security
import ServiceManagement

public enum BackendMode: Sendable, Equatable {
    case privilegedHelper(version: String)
    case helperRequiresApproval
    case authorizationFallback(reason: String)

    public var isPrivilegedHelper: Bool {
        if case .privilegedHelper = self { return true }
        return false
    }
}

public protocol DNSPrivilegeBackend: Sendable {
    var mode: BackendMode { get async }

    func applyDNS(
        serviceID: String,
        servers: [String],
        searchDomains: [String],
        allowInteraction: Bool
    ) async throws(ResolvbarError)

    func resetToDHCP(
        serviceID: String,
        allowInteraction: Bool
    ) async throws(ResolvbarError)

    func flushDNSCache(allowInteraction: Bool) async throws(ResolvbarError)
}

public enum CodeSigningInspector {
    /// Returns the Apple Team ID from the current executable's code signature,
    /// or `nil` if the binary is unsigned or ad-hoc signed.
    public static func currentTeamID() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let secCode = code else {
            return nil
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(secCode, [], &staticCode) == errSecSuccess, let sCode = staticCode else {
            return nil
        }
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        guard SecStaticCodeCheckValidity(sCode, flags, nil) == errSecSuccess else {
            return nil
        }
        var infoCF: CFDictionary?
        guard SecCodeCopySigningInformation(sCode, SecCSFlags(rawValue: kSecCSSigningInformation), &infoCF) == errSecSuccess,
              let info = infoCF as? [String: Any],
              let teamID = info[kSecCodeInfoTeamIdentifier as String] as? String,
              !teamID.isEmpty,
              teamID.count <= 32,
              teamID.unicodeScalars.allSatisfy({ ($0 >= "A" && $0 <= "Z") || ($0 >= "0" && $0 <= "9") }) else {
            return nil
        }
        return teamID
    }
}

public enum HelperRegistrationManager {
    public static func daemonService() -> SMAppService {
        SMAppService.daemon(plistName: ResolvbarConstants.launchDaemonPlistName)
    }

    public static func status() -> SMAppService.Status {
        daemonService().status
    }

    public static func register() throws {
        try daemonService().register()
    }

    public static func unregister() async throws {
        try await daemonService().unregister()
    }
}

public actor HybridDNSBackend: DNSPrivilegeBackend {
    private let helperBackend: PrivilegedHelperBackend
    private let authBackend: AuthorizationBackend

    public init(
        helperBackend: PrivilegedHelperBackend = PrivilegedHelperBackend(),
        authBackend: AuthorizationBackend = AuthorizationBackend()
    ) {
        self.helperBackend = helperBackend
        self.authBackend = authBackend
    }

    public var mode: BackendMode {
        get async {
            guard CodeSigningInspector.currentTeamID() != nil else {
                return .authorizationFallback(reason: "Unsigned / ad-hoc build (Touch ID / Admin mode)")
            }
            switch HelperRegistrationManager.status() {
            case .enabled:
                if let version = await helperBackend.pingVersion() {
                    return .privilegedHelper(version: version)
                }
                return .authorizationFallback(reason: "Helper registered but unreachable — using Touch ID fallback")
            case .requiresApproval:
                return .helperRequiresApproval
            default:
                return .authorizationFallback(reason: "Privileged helper not enabled yet")
            }
        }
    }

    public func applyDNS(
        serviceID: String,
        servers: [String],
        searchDomains: [String],
        allowInteraction: Bool
    ) async throws(ResolvbarError) {
        if await shouldUseHelper() {
            try await helperBackend.applyDNS(
                serviceID: serviceID,
                servers: servers,
                searchDomains: searchDomains,
                allowInteraction: allowInteraction
            )
        } else {
            try await authBackend.applyDNS(
                serviceID: serviceID,
                servers: servers,
                searchDomains: searchDomains,
                allowInteraction: allowInteraction
            )
        }
    }

    public func resetToDHCP(
        serviceID: String,
        allowInteraction: Bool
    ) async throws(ResolvbarError) {
        if await shouldUseHelper() {
            try await helperBackend.resetToDHCP(serviceID: serviceID, allowInteraction: allowInteraction)
        } else {
            try await authBackend.resetToDHCP(serviceID: serviceID, allowInteraction: allowInteraction)
        }
    }

    public func flushDNSCache(allowInteraction: Bool) async throws(ResolvbarError) {
        if await shouldUseHelper() {
            try await helperBackend.flushDNSCache(allowInteraction: allowInteraction)
        } else {
            try await authBackend.flushDNSCache(allowInteraction: allowInteraction)
        }
    }

    private func shouldUseHelper() async -> Bool {
        if case .privilegedHelper = await mode {
            return true
        }
        return false
    }
}
