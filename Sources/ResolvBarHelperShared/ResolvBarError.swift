import Foundation

public enum ResolvBarError: LocalizedError, Sendable, Equatable {
    case invalidIPAddress(String)
    case invalidSearchDomain(String)
    case invalidServiceID(String)
    case serviceNotFound(String)
    case authorizationDenied
    case authorizationExpired
    case helperNotInstalled
    case helperUnavailable(String)
    case systemConfigurationFailed(String)
    case flushFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidIPAddress(let value):
            return "Invalid DNS IP address: \"\(value)\""
        case .invalidSearchDomain(let value):
            return "Invalid search domain: \"\(value)\""
        case .invalidServiceID(let value):
            return "Invalid network service identifier: \"\(value)\""
        case .serviceNotFound(let id):
            return "Network service not found: \(id)"
        case .authorizationDenied:
            return "Administrator authorization was denied or cancelled."
        case .authorizationExpired:
            return "Administrator authorization has expired. Click Resume to authenticate."
        case .helperNotInstalled:
            return "Privileged helper is not installed."
        case .helperUnavailable(let detail):
            return "Privileged helper unavailable: \(detail)"
        case .systemConfigurationFailed(let detail):
            return "macOS SystemConfiguration error: \(detail)"
        case .flushFailed(let detail):
            return "Failed to flush DNS cache: \(detail)"
        }
    }
}
