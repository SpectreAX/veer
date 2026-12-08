import Foundation
import Testing
@testable import VeerCore
import VeerTestSupport

/// What leaves the Mac with an attachment: no secret from a random mix of links and configs, while an
/// ordinary web link keeps its host.
struct PrivacyPropertyTests {
    /// A piece of pasted text: what must not be sent, what must be, and a saved subscription host.
    struct Piece: CustomStringConvertible {
        var text: String
        var secrets: [String] = []
        var kept: [String] = []
        var saved: String?

        var description: String { text }
    }

    static let words = ["docs", "page", "menu", "issues", "12", "wiki", "subway", "linked", "substack", "news", "a-b"]
    /// What sits between pieces, including Chinese glued to a link, as pasted prose often has it.
    static let separators = [" ", "\n", " (", "), ", "。", "，", "打开", "节点", "\t", "; ", "：", "订阅"]

    static func cased(_ word: String) -> Gen<String> {
        Gen<Int>.int(0 ... 2).map { $0 == 0 ? word : $0 == 1 ? word.uppercased() : word.prefix(1).uppercased() + word.dropFirst() }
    }

    static var id: Gen<String> { Gen<Int>.int(0x1000 ... 0xFFFF).map { String($0, radix: 16) } }

    static var path: Gen<String> { Gen<String>.element(words).array(0 ... 3).map { $0.map { "/" + $0 }.joined() } }

    static var piece: Gen<Piece> {
        let segments = Array(AttachmentSanitizer.subscriptionSegments).sorted()
        let parameters = Array(AttachmentSanitizer.secretParameters).sorted()
        return id.flatMap { id in
            Gen<Piece>.oneOf([
                // A proxy login.
                Gen<Int>.int(0 ... 3).flatMap { form in path.map { path in
                    let login = form == 0 ? "USR\(id)" : "USR\(id):PW\(id)"
                    return Piece(text: "http\(form == 2 ? "" : "s")://\(login)@lg\(id).secret.invalid\(form == 3 ? ":8080" : "")\(path)",
                                 secrets: ["USR\(id)", "PW\(id)", "lg\(id).secret"])
                } },
                // A subscription path.
                Gen<String>.element(segments).flatMap(cased).flatMap { segment in
                    Gen<Int>.int(0 ... 7).map { bits in
                        let prefix = bits & 1 == 1 ? "/api/v1/client" : ""
                        let tail = (bits & 2 == 2 ? "/" : "") + (bits & 4 == 4 ? "?target=clash&url=x" : "")
                        return Piece(text: "https://sb\(id).secret.invalid\(prefix)/\(segment)\(tail)", secrets: ["sb\(id).secret"])
                    }
                },
                // A secret in the query or the fragment.
                Gen<String>.element(parameters).flatMap(cased).flatMap { name in
                    Gen<Int>.int(0 ... 3).flatMap { bits in path.map { path in
                        let mark = bits & 1 == 1 ? "#" : "?"
                        let other = bits & 2 == 2 ? "id=3&" : ""
                        return Piece(text: "https://tk\(id).secret.invalid\(path)\(mark)\(other)\(name)=TOK\(id)", secrets: ["tk\(id).secret", "TOK\(id)"])
                    } }
                },
                // A panel's `/link/<token>`.
                Gen<Bool>.element([true, false]).map { query in
                    Piece(text: "https://ln\(id).secret.invalid/link/TOK\(id)\(query ? "?clash=1" : "")", secrets: ["ln\(id).secret", "TOK\(id)"])
                },
                // A link to a saved subscription's host, or a host under it.
                Gen<Int>.int(0 ... 3).flatMap { bits in path.map { path in
                    let host = "sv\(id).saved.invalid"
                    return Piece(text: "https://\(bits & 1 == 1 ? "cdn." : "")\(bits & 2 == 2 ? host.uppercased() : host)\(path)",
                                 secrets: ["sv\(id).saved", "SV\(id.uppercased()).SAVED"], saved: host)
                } },
                // A share link.
                Gen<String>.element(["trojan", "vless", "ss", "hysteria2", "socks5"]).map { scheme in
                    Piece(text: "\(scheme)://PW\(id)@sh\(id).secret.invalid:443#node", secrets: ["PW\(id)", "sh\(id).secret"])
                },
                // An ordinary web link, which keeps its host.
                Gen<Int>.int(0 ... 3).flatMap { bits in path.map { path in
                    let host = "w\(id).example.org"
                    return Piece(text: "https://\(host)\(path)\(bits & 1 == 1 ? "?q=\(id)" : "")\(bits & 2 == 2 ? "#top" : "")", kept: [host])
                } },
            ])
        }
    }

    @Test func secretLinksLeakNothingAndOrdinaryLinksKeepTheirHost() {
        let gen = Gen<String>.element(Self.separators).flatMap { before in Self.piece.map { (before, $0) } }.array(1 ... 6)
        let failure = Property.forAll(gen, shrink: Property.dropOne) { pieces in
            let text = pieces.map { $0.0 + $0.1.text }.joined() + "。"
            let hosts = Set(pieces.compactMap(\.1.saved).map { $0.uppercased() })
            let sent = AttachmentSanitizer.clean(text, subscriptionHosts: hosts).text
            for secret in pieces.flatMap(\.1.secrets) where sent.contains(secret) { return "sends \(secret): \(sent)" }
            for host in pieces.flatMap(\.1.kept) where !sent.contains(host) { return "loses \(host): \(sent)" }
            return nil
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }

    /// A line of a config, with the names other sections refer to and a secret beyond the usual ones.
    struct Placement {
        var section: String
        var line: String
        var member: String?
        var provider: String?
        var ruleSet: String?
        var secret: String?
    }

    /// Where a config keeps a secret: a server, a password, a UUID, a token in a provider link, an
    /// SNI or Host header, a hosts entry, a DoH link, a username.
    static let placements: [@Sendable (String) -> Placement] = [
        { Placement(section: "proxies", line: "  - {name: N-\($0), type: ss, server: srv-\($0).secret.invalid, port: 8388, cipher: aes-256-gcm, "
                + "password: PW\($0)}", member: "N-\($0)") },
        { Placement(section: "proxies", line: "  - {name: V-\($0), type: vless, server: \(address("198.51.100", $0)), port: 443, "
                + "uuid: 22222222-2222-2222-2222-\($0)00000000, tls: true, servername: sni-\($0).secret.invalid}",
                member: "V-\($0)", secret: address("198.51.100", $0)) },
        { Placement(section: "proxies", line: "  - {name: T-\($0), type: trojan, server: tj-\($0).secret.invalid, port: 443, password: PW\($0), "
                + "sni: sni-\($0).secret.invalid, ws-opts: {headers: {Host: host-\($0).secret.invalid}}}", member: "T-\($0)") },
        { Placement(section: "proxy-providers", line: "  P\($0): {type: http, url: 'https://panel.secret.invalid/api/sub?token=TOK\($0)', "
                + "path: ./p\($0).yaml, interval: 3600}", provider: "P\($0)") },
        { Placement(section: "rule-providers", line: "  R\($0): {type: http, behavior: domain, url: 'https://rules.secret.invalid/r.yaml?token=TOK\($0)', "
                + "path: ./r\($0).yaml}", ruleSet: "R\($0)") },
        { Placement(section: "hosts", line: "  home-\($0).secret.invalid: \(address("192.0.2", $0))", secret: address("192.0.2", $0)) },
        { Placement(section: "dns-ns", line: "    - https://doh-\($0).secret.invalid/dns-query?key=TOK\($0)") },
        { Placement(section: "proxies", line: "  - {name: \"srv-\($0).secret.invalid\", type: http, server: srv-\($0).secret.invalid, port: 8080, "
                + "username: USER\($0), password: PW\($0)}", member: "srv-\($0).secret.invalid") },
    ]

    /// An address in a documentation range, its last part taken from `id`.
    static func address(_ prefix: String, _ id: String) -> String { "\(prefix).\(Int(id.suffix(2), radix: 16) ?? 9)" }

    /// A config built from `picks`, and what it must not send.
    static func config(_ picks: [(Int, String)]) -> (yaml: String, secrets: Set<String>) {
        var sections: [String: [String]] = [:], secrets: Set<String> = []
        var members: [String] = [], providers: [String] = [], ruleSets: [String] = []
        for (kind, id) in picks {
            let placed = placements[kind](id)
            sections[placed.section, default: []].append(placed.line)
            secrets.formUnion(["srv-\(id)", "PW\(id)", "TOK\(id)", "sni-\(id)", "host-\(id)", "home-\(id)", "doh-\(id)", "USER\(id)", "\(id)00000000"])
            secrets.formUnion([placed.secret].compactMap { $0 })
            members += [placed.member].compactMap { $0 }
            providers += [placed.provider].compactMap { $0 }
            ruleSets += [placed.ruleSet].compactMap { $0 }
        }
        var yaml = "mode: rule\n"
        for section in ["proxies", "proxy-providers", "rule-providers", "hosts"] {
            if let lines = sections[section] { yaml += "\(section):\n" + lines.joined(separator: "\n") + "\n" }
        }
        if let lines = sections["dns-ns"] { yaml += "dns:\n  enable: true\n  nameserver:\n" + lines.joined(separator: "\n") + "\n" }
        yaml += "proxy-groups:\n  - {name: Proxy, type: select, proxies: [DIRECT\(members.map { ", \"\($0)\"" }.joined())]"
            + (providers.isEmpty ? "" : ", use: [\(providers.joined(separator: ", "))]") + "}\n"
        yaml += "rules:\n" + ruleSets.map { "  - RULE-SET,\($0),Proxy\n" }.joined() + "  - MATCH,Proxy\n"
        return (yaml, secrets)
    }

    @Test func anonymizedConfigsAndAttachedConfigsLeakNoSecret() {
        let pick = Gen<Int>.int(0 ... Self.placements.count - 1).flatMap { kind in Self.id.map { (kind, $0) } }
        var parsed = 0
        let failure = Property.forAll(pick.array(1 ... 6), shrink: Property.dropOne) { picks in
            let (yaml, secrets) = Self.config(picks)
            guard let document = try? ConfigDocument.parse(yaml) else { return "does not parse:\n\(yaml)" }
            parsed += 1
            let anonymized = AnonymizedConfig.make(document: document, regions: [:]).yaml
            let attached = AttachmentSanitizer.clean(yaml).text
            for secret in secrets.sorted() {
                if anonymized.contains(secret) { return "the anonymized view sends \(secret)" }
                if attached.contains(secret) { return "the attachment sends \(secret)" }
            }
            return nil
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
        #expect(parsed == Property.cases(200))
    }
}
