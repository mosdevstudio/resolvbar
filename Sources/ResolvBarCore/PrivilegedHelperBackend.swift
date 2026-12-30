import ResolvBarHelperShared
import Foundation

public final class PrivilegedHelperBackend: DNSPrivilegeBackend, Sendable {
    public init() {}

    public var mode: BackendMode {
        get async {
            if let version = await pingVersion() {
                return .privilegedHelper(version: version)
            }
            return .authorizationFallback(reason: "Privileged helper not reachable")
        }
    }

    public func pingVersion() async -> String? {
        guard let connection = makeConnection() else { return nil }
        return await withCheckedContinuation { continuation in
            let gate = XPCContinuationGate<String?>(continuation: continuation, connection: connection)
            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in
                gate.resume(returning: nil)
            } as? ResolvBarHelperProtocol

            guard let proxy else {
                gate.resume(returning: nil)
                return
            }

            proxy.getVersion { version in
                gate.resume(returning: version)
            }
        }
    }

    public func applyDNS(
        serviceID: String,
        servers: [String],
        searchDomains: [String],
        allowInteraction: Bool
    ) async throws(ResolvBarError) {
        let validID = try IPAddressValidator.validateServiceID(serviceID)
        let validServers = try IPAddressValidator.validateServers(servers)
        let validDomains = try IPAddressValidator.validateSearchDomains(searchDomains)

        try await callHelper { proxy, finish in
            proxy.applyDNS(serviceID: validID, servers: validServers, searchDomains: validDomains) { errorMessage in
                finish(errorMessage)
            }
        }
    }

    public func resetToDHCP(
        serviceID: String,
        allowInteraction: Bool
    ) async throws(ResolvBarError) {
        let validID = try IPAddressValidator.validateServiceID(serviceID)

        try await callHelper { proxy, finish in
            proxy.resetToDHCP(serviceID: validID) { errorMessage in
                finish(errorMessage)
            }
        }
    }

    public func flushDNSCache(allowInteraction: Bool) async throws(ResolvBarError) {
        try await callHelper { proxy, finish in
            proxy.flushDNSCache { errorMessage in
                finish(errorMessage)
            }
        }
    }

    private func makeConnection() -> NSXPCConnection? {
        guard let teamID = CodeSigningInspector.currentTeamID() else {
            return nil
        }
        let connection = NSXPCConnection(machServiceName: ResolvBarConstants.machServiceName, options: .privileged)
        let requirement = "anchor apple generic and identifier \"\(ResolvBarConstants.helperBundleID)\" and certificate leaf[subject.OU] = \"\(teamID)\""
        connection.setCodeSigningRequirement(requirement)
        connection.remoteObjectInterface = NSXPCInterface(with: ResolvBarHelperProtocol.self)
        connection.resume()
        return connection
    }

    private func callHelper(
        _ invoke: @escaping @Sendable (ResolvBarHelperProtocol, @escaping @Sendable (String?) -> Void) -> Void
    ) async throws(ResolvBarError) {
        guard let connection = makeConnection() else {
            throw .helperUnavailable("App is not signed with a valid Apple Team ID.")
        }
        let result: Result<Void, ResolvBarError> = await withCheckedContinuation { continuation in
            let gate = XPCContinuationGate<Result<Void, ResolvBarError>>(continuation: continuation, connection: connection)
            let proxy = connection.remoteObjectProxyWithErrorHandler { error in
                gate.resume(returning: .failure(.helperUnavailable(error.localizedDescription)))
            } as? ResolvBarHelperProtocol

            guard let proxy else {
                gate.resume(returning: .failure(.helperNotInstalled))
                return
            }

            invoke(proxy) { errorMessage in
                if let errorMessage {
                    gate.resume(returning: .failure(.systemConfigurationFailed(errorMessage)))
                } else {
                    gate.resume(returning: .success(()))
                }
            }
        }
        try result.get()
    }
}

/// Ensures a `CheckedContinuation` is resumed and its `NSXPCConnection` invalidated at most once.
private final class XPCContinuationGate<T: Sendable>: @unchecked Sendable {
    // Safety invariant: `lock` exclusively guards `continuation` and `connection`.
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?
    private var connection: NSXPCConnection?

    init(continuation: CheckedContinuation<T, Never>, connection: NSXPCConnection) {
        self.continuation = continuation
        self.connection = connection
    }

    func resume(returning value: T) {
        lock.lock()
        let cont = continuation
        let conn = connection
        continuation = nil
        connection = nil
        lock.unlock()
        conn?.invalidate()
        cont?.resume(returning: value)
    }
}
