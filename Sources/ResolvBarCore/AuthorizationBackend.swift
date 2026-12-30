import Foundation
import ResolvBarHelperShared
import Security

public actor AuthorizationBackend: DNSPrivilegeBackend {
    private final class AuthorizationHandle: @unchecked Sendable {
        // Safety invariant: owned exclusively by `AuthorizationBackend` actor; freed once in `deinit`.
        let ref: AuthorizationRef
        init(_ ref: AuthorizationRef) { self.ref = ref }
        deinit { AuthorizationFree(ref, []) }
    }

    private static let networkRightName = "system.services.systemconfiguration.network"
    private var cachedAuth: AuthorizationHandle?

    public init() {}

    public var mode: BackendMode {
        .authorizationFallback(reason: "Touch ID / Administrator authorization mode")
    }

    public func applyDNS(
        serviceID: String,
        servers: [String],
        searchDomains: [String],
        allowInteraction: Bool
    ) async throws(ResolvBarError) {
        // Validate inputs BEFORE prompting for administrator authorization.
        let validID = try IPAddressValidator.validateServiceID(serviceID)
        let validServers = try IPAddressValidator.validateServers(servers)
        let validDomains = try IPAddressValidator.validateSearchDomains(searchDomains)

        let handle = try acquireAuthorization(allowInteraction: allowInteraction)
        try SystemConfigurationDNSEngine.applyDNS(
            serviceID: validID,
            servers: validServers,
            searchDomains: validDomains,
            authorization: handle.ref
        )
    }

    public func resetToDHCP(
        serviceID: String,
        allowInteraction: Bool
    ) async throws(ResolvBarError) {
        let validID = try IPAddressValidator.validateServiceID(serviceID)
        let handle = try acquireAuthorization(allowInteraction: allowInteraction)
        try SystemConfigurationDNSEngine.resetToDHCP(
            serviceID: validID,
            authorization: handle.ref
        )
    }

    public func flushDNSCache(allowInteraction: Bool) async throws(ResolvBarError) {
        // `/usr/bin/dscacheutil -flushcache` runs asynchronously without root, shell, or inherited env.
        let result: Result<Void, ResolvBarError> = await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/dscacheutil")
            process.arguments = ["-flushcache"]
            process.environment = [:]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 {
                    continuation.resume(returning: .success(()))
                } else {
                    continuation.resume(returning: .failure(.flushFailed("dscacheutil exited with code \(proc.terminationStatus)")))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: .failure(.flushFailed(error.localizedDescription)))
            }
        }
        try result.get()
    }

    private func acquireAuthorization(allowInteraction: Bool) throws(ResolvBarError) -> AuthorizationHandle {
        do {
            return try acquireAuthorizationOnce(allowInteraction: allowInteraction)
        } catch .authorizationDenied where cachedAuth == nil {
            throw .authorizationDenied
        }
    }

    private func acquireAuthorizationOnce(allowInteraction: Bool) throws(ResolvBarError) -> AuthorizationHandle {
        let handle: AuthorizationHandle
        if let existing = cachedAuth {
            handle = existing
        } else {
            var newAuth: AuthorizationRef?
            let createStatus = AuthorizationCreate(nil, nil, [], &newAuth)
            guard createStatus == errAuthorizationSuccess, let created = newAuth else {
                throw .authorizationDenied
            }
            let createdHandle = AuthorizationHandle(created)
            cachedAuth = createdHandle
            handle = createdHandle
        }

        var flags: AuthorizationFlags = [.extendRights]
        if allowInteraction {
            flags.insert(.interactionAllowed)
        }

        let status: OSStatus = Self.networkRightName.withCString { rightCStr in
            var item = AuthorizationItem(
                name: rightCStr,
                valueLength: 0,
                value: nil,
                flags: 0
            )
            return withUnsafeMutablePointer(to: &item) { itemPtr in
                var rights = AuthorizationRights(count: 1, items: itemPtr)
                return AuthorizationCopyRights(handle.ref, &rights, nil, flags, nil)
            }
        }

        switch status {
        case errAuthorizationSuccess:
            return handle
        case errAuthorizationInvalidRef, errAuthorizationInternal:
            // Invalidate dead handle so the next attempt creates a fresh AuthorizationRef.
            cachedAuth = nil
            throw .authorizationExpired
        case errAuthorizationInteractionNotAllowed:
            throw .authorizationExpired
        case errAuthorizationCanceled, errAuthorizationDenied:
            throw .authorizationDenied
        default:
            throw .authorizationDenied
        }
    }
}
