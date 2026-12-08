import Foundation
import Testing
@testable import VeerCore
import VeerTestSupport

/// The health check compares each rule only with the earlier rules an index says could cover it, and
/// walks each exit's groups once. It must find exactly what comparing every pair finds.
struct HealthCheckPropertyTests {
    static let targets = ["DIRECT", "REJECT", "REJECT-DROP", "PASS", "Proxy", "Passing", "Nested", "Empty", "N1", "Missing"]

    static var domainRule: Gen<String> {
        let types = ["DOMAIN", "DOMAIN-SUFFIX", "DOMAIN-KEYWORD", "domain-suffix"]
        let payloads = ["example.com", "a.example.com", "b.a.example.com", "Example.COM", "com", "example", "ample.com",
                        "x_y.com", "*.example.com", "a.example.com.", "other.org", "a"]
        return Gen<String>.element(types).flatMap { type in Gen<String>.element(payloads).map { "\(type),\($0)" } }
    }

    static var cidrRule: Gen<String> {
        let networks = ["IP-CIDR,10.0.0.0/8", "IP-CIDR,10.1.0.0/16", "IP-CIDR,10.1.2.0/24", "IP-CIDR,0.0.0.0/0", "IP-CIDR,192.168.0.0/16",
                        "IP-CIDR6,2001:db8::/32", "IP-CIDR6,2001:db8:1::/48", "IP-CIDR6,::/0", "IP-CIDR,10.1.2.3/40"]
        return Gen<String>.element(networks)
    }

    static var otherRule: Gen<String> {
        Gen<String>.element(["GEOIP,CN", "DST-PORT,443", "PROCESS-NAME,curl", "RULE-SET,rs1", "RULE-SET,gone",
                             "AND,((DOMAIN,a.example.com),(DST-PORT,443))", "SRC-IP-CIDR,10.0.0.0/8"])
    }

    static var rule: Gen<String> {
        let matcher = Gen<String>.oneOf([domainRule, domainRule, cidrRule, otherRule])
        let flags = Gen<String>.element(["", "", "", ",no-resolve", ",src", ",No-Resolve"])
        let full = matcher.flatMap { matcher in
            Gen<String>.element(targets).flatMap { target in flags.map { "\(matcher),\(target)\($0)" } }
        }
        let match = Gen<String>.element(targets).map { "MATCH,\($0)" }
        return Gen<Int>.int(0 ... 19).flatMap { roll in
            switch roll {
            case 0: match
            case 1: Gen<String>.constant("DOMAIN")
            default: full
            }
        }
    }

    static var config: Gen<String> {
        rule.array(1 ... 40).map { rules in
            """
            proxies:
              - {name: N1, type: ss, server: 127.0.0.1, port: 1, cipher: aes-128-gcm, password: p}
            proxy-groups:
              - {name: Proxy, type: select, proxies: [N1, DIRECT]}
              - {name: Passing, type: select, proxies: [Nested, PASS]}
              - {name: Nested, type: select, proxies: [Proxy]}
              - {name: Empty, type: select, proxies: []}
            rule-providers:
              rs1: {type: http, behavior: domain, url: "https://example.invalid/rs1.yaml"}
            rules:
            \(rules.map { "  - \"\($0)\"" }.joined(separator: "\n"))

            """
        }
    }

    @Test func theIndexedCheckFindsWhatComparingEveryPairFinds() {
        var shadowed = 0, duplicates = 0, tcpOnly = 0
        let failure = Property.forAll(Self.config, count: 1000, shrink: Self.shrink) { yaml in
            let indexed = ConfigHealthCheck.run(yaml), exhaustive = ConfigHealthCheck.run(yaml, exhaustive: true)
            shadowed += indexed.count { $0.kind == .shadowedRule && $0.fixTitle == String(localized: "删除这条规则") }
            tcpOnly += indexed.count { $0.kind == .shadowedRule && $0.fixTitle != String(localized: "删除这条规则") }
            duplicates += indexed.count { $0.kind == .duplicateRule }
            guard indexed != exhaustive else { return nil }
            return "indexed \(indexed.map(\.id))\n  exhaustive \(exhaustive.map(\.id))"
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
        // The generated configs must reach every kind of cover, or the comparison proves little.
        #expect(shadowed > 200 && duplicates > 40 && tcpOnly > 50, "shadowed \(shadowed), duplicates \(duplicates), TCP only \(tcpOnly)")
    }

    /// Drops one rule line at a time.
    static func shrink(_ yaml: String) -> [String] {
        let lines = yaml.components(separatedBy: "\n")
        guard let start = lines.firstIndex(of: "rules:") else { return [] }
        let rules = Array(lines[(start + 1)...]).filter { !$0.isEmpty }
        guard rules.count > 1 else { return [] }
        return Property.dropOne(rules).map { (Array(lines[...start]) + $0).joined(separator: "\n") + "\n" }
    }
}
