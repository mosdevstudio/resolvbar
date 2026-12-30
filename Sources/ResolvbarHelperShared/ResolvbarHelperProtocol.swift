import Foundation

@objc(ResolvbarHelperProtocol)
public protocol ResolvbarHelperProtocol {
    func applyDNS(
        serviceID: String,
        servers: [String],
        searchDomains: [String],
        reply: @escaping @Sendable (String?) -> Void
    )

    func resetToDHCP(
        serviceID: String,
        reply: @escaping @Sendable (String?) -> Void
    )

    func flushDNSCache(
        reply: @escaping @Sendable (String?) -> Void
    )

    func getVersion(
        reply: @escaping @Sendable (String) -> Void
    )
}
