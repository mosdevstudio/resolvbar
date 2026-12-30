import Darwin
import Foundation
import OSLog
import ResolvbarHelperShared
import Security

/// Minimal, stateless privileged LaunchDaemon for Resolvbar.
///
/// Security invariants:
/// 1. Zero shell execution (`posix_spawn`, `/bin/sh`, `networksetup` are never used).
/// 2. Zero filesystem writes (all backups and profiles live in the unprivileged user app).
/// 3. Cryptographic XPC caller validation via `NSXPCConnection.setCodeSigningRequirement`
///    locked to this helper's own Apple Team ID and `com.resolvbar.app`, plus macOS `admin` group check.
final class HelperDelegate: NSObject, NSXPCListenerDelegate, ResolvbarHelperProtocol, @unchecked Sendable {
    private static let mDNSResponderPath = "/usr/sbin/mDNSResponder"
    private let logger = Logger(subsystem: ResolvbarConstants.helperBundleID, category: "Helper")
    private let requiredTeamID: String?

    override init() {
        self.requiredTeamID = Self.resolveOwnTeamID()
        super.init()
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        guard let teamID = requiredTeamID, Self.isValidTeamID(teamID) else {
            logger.error("Rejecting XPC connection: helper is not signed with a valid Apple Team ID.")
            return false
        }

        guard Self.isAdminUser(uid: newConnection.effectiveUserIdentifier) else {
            logger.error("Rejecting XPC connection: caller UID \(newConnection.effectiveUserIdentifier) is not in the admin group.")
            return false
        }

        let requirement = "anchor apple generic and identifier \"\(ResolvbarConstants.appBundleID)\" and certificate leaf[subject.OU] = \"\(teamID)\""
        newConnection.setCodeSigningRequirement(requirement)

        let interface = NSXPCInterface(with: ResolvbarHelperProtocol.self)
        let stringArrayClasses = NSSet(array: [NSArray.self, NSString.self]) as! Set<AnyHashable>
        interface.setClasses(
            stringArrayClasses,
            for: #selector(ResolvbarHelperProtocol.applyDNS(serviceID:servers:searchDomains:reply:)),
            argumentIndex: 1,
            ofReply: false
        )
        interface.setClasses(
            stringArrayClasses,
            for: #selector(ResolvbarHelperProtocol.applyDNS(serviceID:servers:searchDomains:reply:)),
            argumentIndex: 2,
            ofReply: false
        )
        newConnection.exportedInterface = interface
        newConnection.exportedObject = self
        newConnection.resume()
        return true
    }

    func applyDNS(
        serviceID: String,
        servers: [String],
        searchDomains: [String],
        reply: @escaping @Sendable (String?) -> Void
    ) {
        do {
            try SystemConfigurationDNSEngine.applyDNS(
                serviceID: serviceID,
                servers: servers,
                searchDomains: searchDomains,
                authorization: nil
            )
            reply(nil)
        } catch {
            logger.error("applyDNS failed: \(error.localizedDescription, privacy: .public)")
            reply(error.localizedDescription)
        }
    }

    func resetToDHCP(
        serviceID: String,
        reply: @escaping @Sendable (String?) -> Void
    ) {
        do {
            try SystemConfigurationDNSEngine.resetToDHCP(
                serviceID: serviceID,
                authorization: nil
            )
            reply(nil)
        } catch {
            logger.error("resetToDHCP failed: \(error.localizedDescription, privacy: .public)")
            reply(error.localizedDescription)
        }
    }

    func flushDNSCache(reply: @escaping @Sendable (String?) -> Void) {
        // Pure Darwin/libproc signal to verified /usr/sbin/mDNSResponder owned by _mdnsresponder.
        let expectedUID = ProcessLookup.uid(forUsername: "_mdnsresponder")
        let pids = ProcessLookup.findPIDs(
            exactExecutablePath: Self.mDNSResponderPath,
            expectedUID: expectedUID
        )
        guard !pids.isEmpty else {
            reply("mDNSResponder process not found.")
            return
        }
        var lastErrno: Int32 = 0
        var signaledAny = false
        for pid in pids {
            // Re-verify path and UID immediately before signaling to minimize PID-reuse window.
            guard ProcessLookup.verifyProcess(
                pid: pid,
                exactExecutablePath: Self.mDNSResponderPath,
                expectedUID: expectedUID
            ) else { continue }

            if kill(pid, SIGHUP) == 0 {
                signaledAny = true
            } else {
                lastErrno = errno
            }
        }
        if signaledAny {
            reply(nil)
        } else {
            reply("Failed to signal mDNSResponder (errno \(lastErrno)).")
        }
    }

    func getVersion(reply: @escaping @Sendable (String) -> Void) {
        reply(ResolvbarConstants.helperVersion)
    }

    private static func isAdminUser(uid: uid_t) -> Bool {
        if uid == 0 { return true }
        guard let adminGroup = "admin".withCString({ getgrnam($0) }),
              let pw = getpwuid(uid),
              let username = pw.pointee.pw_name else {
            return false
        }
        let adminGID = Int32(adminGroup.pointee.gr_gid)
        let baseGID = Int32(pw.pointee.pw_gid)
        if baseGID == adminGID { return true }

        var count: Int32 = 32
        var groups = [Int32](repeating: 0, count: Int(count))
        let result = getgrouplist(username, baseGID, &groups, &count)
        if result == -1 && count > 0 {
            groups = [Int32](repeating: 0, count: Int(count))
            _ = getgrouplist(username, baseGID, &groups, &count)
        }
        let validCount = max(0, min(Int(count), groups.count))
        return groups.prefix(validCount).contains(adminGID)
    }

    private static func resolveOwnTeamID() -> String? {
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
              isValidTeamID(teamID) else {
            return nil
        }
        return teamID
    }

    private static func isValidTeamID(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= 32 else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            (scalar >= "A" && scalar <= "Z") || (scalar >= "0" && scalar <= "9")
        }
    }
}

let delegate = HelperDelegate()
let listener = NSXPCListener(machServiceName: ResolvbarConstants.machServiceName)
listener.delegate = delegate
listener.resume()
RunLoop.current.run()
