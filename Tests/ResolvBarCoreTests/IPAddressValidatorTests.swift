import Testing
@testable import ResolvBarHelperShared

@Suite("IPAddressValidator")
struct IPAddressValidatorTests {
    @Test func acceptsValidIPv4AndIPv6() throws {
        #expect(IPAddressValidator.isValidIPv4("1.1.1.1"))
        #expect(IPAddressValidator.isValidIPv4("94.140.14.14"))
        #expect(IPAddressValidator.isValidIPv6("2606:4700:4700::1111"))
        #expect(IPAddressValidator.isValidIPv6("::1"))

        let cleaned = try IPAddressValidator.validateServers([" 1.1.1.1 ", "2606:4700:4700::1111"])
        #expect(cleaned == ["1.1.1.1", "2606:4700:4700::1111"])
    }

    @Test func rejectsMalformedAndInjectionInputs() {
        let badInputs = [
            "",
            "   ",
            "999.1.1.1",
            "1.1.1.1/24",
            "1.1.1.1:53",
            "1.1.1.1; rm -rf /",
            "1.1.1.1\n8.8.8.8",
            "1.1.1.1\r\n",
            "example.com",
            "2606:4700::zzzz"
        ]
        for bad in badInputs {
            #expect(!IPAddressValidator.isValidIP(bad))
            #expect(throws: ResolvBarError.self) {
                try IPAddressValidator.validateServers([bad])
            }
        }
    }

    @Test func validatesSearchDomains() throws {
        let valid = try IPAddressValidator.validateSearchDomains([" corp.local ", "lan", "sub-1.example.org"])
        #expect(valid == ["corp.local", "lan", "sub-1.example.org"])

        let invalid = ["bad domain;echo", "-leading.com", "trailing-.com", "a..b", "foo\nbar"]
        for bad in invalid {
            #expect(throws: ResolvBarError.self) {
                try IPAddressValidator.validateSearchDomains([bad])
            }
        }
    }

    @Test func validatesServiceIDs() throws {
        let validID = "A1B2C3D4-E5F6-7890-ABCD-EF1234567890"
        #expect(try IPAddressValidator.validateServiceID(validID) == validID)

        let invalidIDs = ["", "../etc/passwd", "id with spaces", "id;reboot", String(repeating: "a", count: 129)]
        for bad in invalidIDs {
            #expect(throws: ResolvBarError.self) {
                try IPAddressValidator.validateServiceID(bad)
            }
        }
    }

    @Test func rejectsDarwinIPv6ZoneInjectionAndIPv4LeadingZeros() throws {
        // Darwin inet_pton accepts arbitrary %zone suffixes and IPv4 leading zeros; validator must reject them.
        let darwinQuirks = [
            "fe80::1%en0;rm -rf /",
            "fe80::1%$(id)",
            "fe80::1%en0",
            "fe80::1%",
            "::1%foo",
            "010.0.0.1",
            "08.0.0.1",
            "001.1.1.1"
        ]
        for bad in darwinQuirks {
            #expect(!IPAddressValidator.isValidIP(bad))
            #expect(throws: ResolvBarError.self) {
                try IPAddressValidator.validateServers([bad])
            }
        }

        // Canonicalizes uncompressed IPv6 and rejects Kelvin sign U+212A in search domains.
        let canonical = try IPAddressValidator.validateServers(["2606:4700:4700:0000:0000:0000:0000:1111"])
        #expect(canonical == ["2606:4700:4700::1111"])

        #expect(throws: ResolvBarError.self) {
            try IPAddressValidator.validateSearchDomains(["\u{212A}orp.local"])
        }

        let tooMany = (1...33).map { "1.1.1.\($0)" }
        #expect(throws: ResolvBarError.self) {
            try IPAddressValidator.validateServers(tooMany)
        }
    }
}
