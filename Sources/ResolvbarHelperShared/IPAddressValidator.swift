import Darwin
import Foundation

public enum IPAddressValidator {
    public static let maxServerCount = 32
    public static let maxSearchDomainCount = 32
    public static let maxIPLength = 45

    private static let controlCharacters = CharacterSet.controlCharacters.union(.newlines)

    public static func isValidIPv4(_ address: String) -> Bool {
        canonicalIPv4(address) != nil
    }

    public static func isValidIPv6(_ address: String) -> Bool {
        canonicalIPv6(address) != nil
    }

    public static func isValidIP(_ address: String) -> Bool {
        canonicalIP(address) != nil
    }

    /// Validates and canonicalizes an IPv4 address via `inet_pton` + `inet_ntop`.
    /// Rejects leading zeros (preventing octal/decimal parser differentials), NUL bytes, and non-ASCII.
    public static func canonicalIPv4(_ address: String) -> String? {
        guard !address.isEmpty,
              address.count <= 15,
              !address.utf8.contains(0),
              address.rangeOfCharacter(from: controlCharacters) == nil,
              address.unicodeScalars.allSatisfy({ ($0 >= "0" && $0 <= "9") || $0 == "." }) else {
            return nil
        }

        let octets = address.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return nil }
        for octet in octets {
            guard !octet.isEmpty, octet.count <= 3 else { return nil }
            if octet.count > 1 && octet.first == "0" {
                return nil
            }
        }

        var addr = in_addr()
        let ok = address.withCString { cStr in
            inet_pton(AF_INET, cStr, &addr) == 1
        }
        guard ok else { return nil }

        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else {
            return nil
        }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// Validates and canonicalizes an IPv6 address via `inet_pton` + `inet_ntop`.
    /// Explicitly rejects `%` zone suffixes (which Darwin `inet_pton` otherwise accepts unvalidated).
    public static func canonicalIPv6(_ address: String) -> String? {
        guard !address.isEmpty,
              address.count <= maxIPLength,
              !address.utf8.contains(0),
              !address.contains("%"),
              address.rangeOfCharacter(from: controlCharacters) == nil,
              address.unicodeScalars.allSatisfy({
                  ($0 >= "0" && $0 <= "9")
                      || ($0 >= "a" && $0 <= "f")
                      || ($0 >= "A" && $0 <= "F")
                      || $0 == ":"
                      || $0 == "."
              }) else {
            return nil
        }

        var addr = in6_addr()
        let ok = address.withCString { cStr in
            inet_pton(AF_INET6, cStr, &addr) == 1
        }
        guard ok else { return nil }

        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(AF_INET6, &addr, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil else {
            return nil
        }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    public static func canonicalIP(_ address: String) -> String? {
        canonicalIPv4(address) ?? canonicalIPv6(address)
    }

    public static func validateServers(_ servers: [String]) throws(ResolvbarError) -> [String] {
        guard servers.count <= maxServerCount else {
            throw .invalidIPAddress("Too many DNS servers (max \(maxServerCount))")
        }
        var seen = Set<String>()
        var cleaned: [String] = []
        cleaned.reserveCapacity(servers.count)

        for raw in servers {
            guard !raw.utf8.contains(0),
                  raw.rangeOfCharacter(from: controlCharacters) == nil else {
                throw .invalidIPAddress(raw)
            }
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard let canonical = canonicalIP(trimmed) else {
                throw .invalidIPAddress(raw)
            }
            if seen.insert(canonical).inserted {
                cleaned.append(canonical)
            }
        }
        return cleaned
    }

    public static func validateSearchDomains(_ domains: [String]) throws(ResolvbarError) -> [String] {
        guard domains.count <= maxSearchDomainCount else {
            throw .invalidSearchDomain("Too many search domains (max \(maxSearchDomainCount))")
        }
        var seen = Set<String>()
        var cleaned: [String] = []
        cleaned.reserveCapacity(domains.count)

        for raw in domains {
            guard !raw.utf8.contains(0),
                  raw.rangeOfCharacter(from: controlCharacters) == nil else {
                throw .invalidSearchDomain(raw)
            }
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            // Validate ASCII scalars BEFORE lowercasing to prevent Unicode confusable folding (e.g., U+212A Kelvin sign).
            guard isValidASCIIDomain(trimmed) else {
                throw .invalidSearchDomain(raw)
            }
            let normalized = trimmed.lowercased()
            if seen.insert(normalized).inserted {
                cleaned.append(normalized)
            }
        }
        return cleaned
    }

    public static func validateServiceID(_ serviceID: String) throws(ResolvbarError) -> String {
        guard !serviceID.isEmpty,
              serviceID.count <= 128,
              !serviceID.utf8.contains(0) else {
            throw .invalidServiceID(serviceID)
        }
        for scalar in serviceID.unicodeScalars {
            let isAlphaNum = (scalar >= "A" && scalar <= "Z")
                || (scalar >= "a" && scalar <= "z")
                || (scalar >= "0" && scalar <= "9")
            let isAllowedPunct = scalar == "-" || scalar == "_"
            guard isAlphaNum || isAllowedPunct else {
                throw .invalidServiceID(serviceID)
            }
        }
        return serviceID
    }

    /// Strict RFC 1123 ASCII hostname validation.
    private static func isValidASCIIDomain(_ domain: String) -> Bool {
        guard !domain.isEmpty, domain.count <= 253 else {
            return false
        }
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard !labels.isEmpty else { return false }

        for label in labels {
            guard !label.isEmpty, label.count <= 63 else { return false }
            guard label.first != "-", label.last != "-" else { return false }
            for scalar in label.unicodeScalars {
                let valid = (scalar >= "a" && scalar <= "z")
                    || (scalar >= "A" && scalar <= "Z")
                    || (scalar >= "0" && scalar <= "9")
                    || scalar == "-"
                if !valid { return false }
            }
        }
        return true
    }
}
