import Foundation
import Security
import SystemConfiguration

public struct DNSSnapshot: Codable, Sendable, Equatable {
    public let servers: [String]
    public let searchDomains: [String]

    public init(servers: [String] = [], searchDomains: [String] = []) {
        self.servers = servers
        self.searchDomains = searchDomains
    }

    public var isEmpty: Bool {
        servers.isEmpty && searchDomains.isEmpty
    }
}

public struct NetworkServiceDescriptor: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let bsdName: String?
    public let interfaceType: String
    public let isPrimary: Bool
    public let isActive: Bool

    public init(
        id: String,
        name: String,
        bsdName: String?,
        interfaceType: String,
        isPrimary: Bool,
        isActive: Bool
    ) {
        self.id = id
        self.name = name
        self.bsdName = bsdName
        self.interfaceType = interfaceType
        self.isPrimary = isPrimary
        self.isActive = isActive
    }
}

public enum SystemConfigurationDNSEngine {
    public static func primaryServiceID() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "com.resolvbar.reader" as CFString, nil, nil) else {
            return nil
        }
        let ipv4Key = "State:/Network/Global/IPv4" as CFString
        if let dict = SCDynamicStoreCopyValue(store, ipv4Key) as? [String: Any],
           let serviceID = dict[kSCDynamicStorePropNetPrimaryService as String] as? String {
            return serviceID
        }
        let ipv6Key = "State:/Network/Global/IPv6" as CFString
        if let dict = SCDynamicStoreCopyValue(store, ipv6Key) as? [String: Any],
           let serviceID = dict[kSCDynamicStorePropNetPrimaryService as String] as? String {
            return serviceID
        }
        return nil
    }

    public static func listNetworkServices() -> [NetworkServiceDescriptor] {
        guard let prefs = SCPreferencesCreate(nil, "com.resolvbar.reader" as CFString, nil),
              let services = SCNetworkServiceCopyAll(prefs) as? [SCNetworkService] else {
            return []
        }

        let primaryID = primaryServiceID()
        let store = SCDynamicStoreCreate(nil, "com.resolvbar.reader" as CFString, nil, nil)

        var result: [NetworkServiceDescriptor] = []
        for service in services {
            guard SCNetworkServiceGetEnabled(service),
                  let serviceID = SCNetworkServiceGetServiceID(service) as String?,
                  let name = SCNetworkServiceGetName(service) as String? else {
                continue
            }

            let interface = SCNetworkServiceGetInterface(service)
            let bsdName = interface.flatMap { SCNetworkInterfaceGetBSDName($0) as String? }
            let interfaceType = interface.flatMap { SCNetworkInterfaceGetInterfaceType($0) as String? } ?? "Unknown"

            // Skip virtual/bridge-only interfaces without IPv4/IPv6 DNS support
            let hasDNSProtocol = SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeDNS) != nil
            guard hasDNSProtocol else { continue }

            var isActive = (serviceID == primaryID)
            if !isActive, let store {
                let ipv4StateKey = "State:/Network/Service/\(serviceID)/IPv4" as CFString
                let ipv6StateKey = "State:/Network/Service/\(serviceID)/IPv6" as CFString
                if SCDynamicStoreCopyValue(store, ipv4StateKey) != nil
                    || SCDynamicStoreCopyValue(store, ipv6StateKey) != nil {
                    isActive = true
                }
            }

            result.append(
                NetworkServiceDescriptor(
                    id: serviceID,
                    name: name,
                    bsdName: bsdName,
                    interfaceType: interfaceType,
                    isPrimary: serviceID == primaryID,
                    isActive: isActive
                )
            )
        }

        return result.sorted { lhs, rhs in
            if lhs.isPrimary != rhs.isPrimary { return lhs.isPrimary }
            if lhs.isActive != rhs.isActive { return lhs.isActive }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    public static func readConfiguredDNS(serviceID: String) -> DNSSnapshot {
        guard (try? IPAddressValidator.validateServiceID(serviceID)) != nil,
              let store = SCDynamicStoreCreate(nil, "com.resolvbar.reader" as CFString, nil, nil) else {
            return DNSSnapshot()
        }
        let key = "Setup:/Network/Service/\(serviceID)/DNS" as CFString
        return parseDNSDictionary(SCDynamicStoreCopyValue(store, key) as? [String: Any])
    }

    public static func readEffectiveDNS(serviceID: String) -> DNSSnapshot {
        guard (try? IPAddressValidator.validateServiceID(serviceID)) != nil,
              let store = SCDynamicStoreCreate(nil, "com.resolvbar.reader" as CFString, nil, nil) else {
            return DNSSnapshot()
        }
        let stateKey = "State:/Network/Service/\(serviceID)/DNS" as CFString
        let stateSnapshot = parseDNSDictionary(SCDynamicStoreCopyValue(store, stateKey) as? [String: Any])
        if !stateSnapshot.isEmpty {
            return stateSnapshot
        }
        return readConfiguredDNS(serviceID: serviceID)
    }

    public static func applyDNS(
        serviceID: String,
        servers: [String],
        searchDomains: [String],
        authorization: AuthorizationRef?
    ) throws(ResolvbarError) {
        let validID = try IPAddressValidator.validateServiceID(serviceID)
        let validServers = try IPAddressValidator.validateServers(servers)
        let validDomains = try IPAddressValidator.validateSearchDomains(searchDomains)

        if validServers.isEmpty && validDomains.isEmpty {
            try resetToDHCP(serviceID: validID, authorization: authorization)
            return
        }

        try mutateDNSProtocol(
            serviceID: validID,
            servers: validServers,
            searchDomains: validDomains,
            clearOverrides: false,
            authorization: authorization
        )
    }

    public static func resetToDHCP(
        serviceID: String,
        authorization: AuthorizationRef?
    ) throws(ResolvbarError) {
        let validID = try IPAddressValidator.validateServiceID(serviceID)
        try mutateDNSProtocol(
            serviceID: validID,
            servers: [],
            searchDomains: [],
            clearOverrides: true,
            authorization: authorization
        )
    }

    private static func mutateDNSProtocol(
        serviceID: String,
        servers: [String],
        searchDomains: [String],
        clearOverrides: Bool,
        authorization: AuthorizationRef?
    ) throws(ResolvbarError) {
        let prefsOpt: SCPreferences?
        if let authorization {
            prefsOpt = SCPreferencesCreateWithAuthorization(
                nil,
                "com.resolvbar.app" as CFString,
                nil,
                authorization
            )
        } else {
            prefsOpt = SCPreferencesCreate(nil, "com.resolvbar.helper" as CFString, nil)
        }

        guard let prefs = prefsOpt else {
            throw .systemConfigurationFailed(scErrorMessage("SCPreferencesCreate"))
        }

        guard SCPreferencesLock(prefs, true) else {
            throw .systemConfigurationFailed(scErrorMessage("SCPreferencesLock"))
        }
        defer { SCPreferencesUnlock(prefs) }

        guard let service = SCNetworkServiceCopy(prefs, serviceID as CFString) else {
            throw .serviceNotFound(serviceID)
        }

        var dnsProtocol = SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeDNS)
        if dnsProtocol == nil {
            guard SCNetworkServiceAddProtocolType(service, kSCNetworkProtocolTypeDNS) else {
                throw .systemConfigurationFailed(scErrorMessage("SCNetworkServiceAddProtocolType"))
            }
            dnsProtocol = SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeDNS)
        }

        guard let protocolRef = dnsProtocol else {
            throw .systemConfigurationFailed("Could not obtain DNS protocol for service \(serviceID)")
        }

        // Preserve unrelated DNS protocol keys (e.g., DomainName, SupplementalMatchDomains, Options).
        var updatedConfig = (SCNetworkProtocolGetConfiguration(protocolRef) as? [String: Any]) ?? [:]
        if clearOverrides {
            updatedConfig.removeValue(forKey: kSCPropNetDNSServerAddresses as String)
            updatedConfig.removeValue(forKey: kSCPropNetDNSSearchDomains as String)
        } else {
            if servers.isEmpty {
                updatedConfig.removeValue(forKey: kSCPropNetDNSServerAddresses as String)
            } else {
                updatedConfig[kSCPropNetDNSServerAddresses as String] = servers
            }
            if searchDomains.isEmpty {
                updatedConfig.removeValue(forKey: kSCPropNetDNSSearchDomains as String)
            } else {
                updatedConfig[kSCPropNetDNSSearchDomains as String] = searchDomains
            }
        }

        let finalConfiguration: CFDictionary? = updatedConfig.isEmpty ? nil : (updatedConfig as CFDictionary)
        guard SCNetworkProtocolSetConfiguration(protocolRef, finalConfiguration) else {
            throw .systemConfigurationFailed(scErrorMessage("SCNetworkProtocolSetConfiguration"))
        }

        guard SCPreferencesCommitChanges(prefs) else {
            throw .systemConfigurationFailed(scErrorMessage("SCPreferencesCommitChanges"))
        }

        guard SCPreferencesApplyChanges(prefs) else {
            throw .systemConfigurationFailed(scErrorMessage("SCPreferencesApplyChanges"))
        }
    }

    private static func parseDNSDictionary(_ dict: [String: Any]?) -> DNSSnapshot {
        guard let dict else { return DNSSnapshot() }
        let servers = dict[kSCPropNetDNSServerAddresses as String] as? [String] ?? []
        let domains = dict[kSCPropNetDNSSearchDomains as String] as? [String] ?? []
        return DNSSnapshot(servers: servers, searchDomains: domains)
    }

    private static func scErrorMessage(_ operation: String) -> String {
        let code = SCError()
        let desc = String(cString: SCErrorString(code))
        return "\(operation) failed (\(code)): \(desc)"
    }
}
