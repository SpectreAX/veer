import Foundation
import Testing
@testable import VeerCore
import VeerTestSupport
import Yams

/// Share links and the configs made from them (audit 3.1 #1–#3, invariants 7–9).
struct ImportPropertyTests {
    /// Well-formed links of every scheme, with optional fields, aliases and percent-encoding.
    static var link: Gen<String> {
        let names = ["A", "A", "A-01", "香港 01", "🇭🇰 HK", "剩余流量：1 GB", "x", "", " ", "DIRECT", "节点选择", "Japan 02", "a+b", "50%"]
        let name = Gen<String>.element(names).map { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "n" }
        let host = Gen<Int>.int(0 ... 4).map { "n\($0).example.invalid" }
        let port = Gen<Int>.int(1 ... 65535)
        let pick = Gen<Int>.int(0 ... 1023)
        let uuid = "22222222-2222-2222-2222-222222222222"
        return Gen<Int>.int(0 ... 8).flatMap { scheme in
            name.flatMap { name in host.flatMap { host in port.flatMap { port in pick.map { bits in
                let sni = bits & 1 == 1 ? "&sni=s.example.invalid" : ""
                let alpn = bits & 2 == 2 ? "&alpn=h2%2Chttp%2F1.1" : ""
                let insecure = bits & 4 == 4 ? "&allowInsecure=1" : ""
                let ws = bits & 8 == 8 ? "&type=ws&host=w.example.invalid&path=%2Fws" : ""
                switch scheme {
                case 0: return "trojan://pw@\(host):\(port)?security=tls\(sni)\(alpn)\(insecure)\(ws)#\(name)"
                case 1: return "vless://\(uuid)@\(host):\(port)?encryption=none&security=tls\(sni)\(ws)#\(name)"
                case 2: return "ss://YWVzLTI1Ni1nY206cHc@\(host):\(port)#\(name)"
                case 3: return "hysteria2://pw@\(host):\(port)?obfs=salamander&obfs-password=x\(sni)\(insecure)#\(name)"
                case 4: return "tuic://\(uuid):pw@\(host):\(port)?congestion_control=bbr&alpn=h3\(sni)#\(name)"
                case 5:
                    let json = #"{"ps":"V","add":"\#(host)","port":"\#(port)","id":"\#(uuid)","#
                        + #""net":"\#(bits & 8 == 8 ? "ws" : "tcp")","tls":"\#(bits & 1 == 1 ? "tls" : "")"}"#
                    return "vmess://" + Data(json.utf8).base64EncodedString()
                case 6: return "anytls://pw@\(host):\(port)?\(sni.dropFirst())#\(name)"
                case 7: return "socks5://u:p@\(host):\(port)#\(name)"
                default: return "http://u:p@\(host):\(port)#\(name)"
                }
            } } } }
        }
    }

    static func value(_ key: String, in proxy: [(String, YAMLValue)]) -> YAMLValue? {
        proxy.first { $0.0 == key }?.1
    }

    /// Whatever port a link carries, a node's port is 1–65535, or the link is refused.
    @Test func everyNodePortIsInRange() {
        let ports = ["0", "1", "443", "65535", "65536", "70000", "-1", "99999999999999999999", "", "08", "+443", " 443", "0x1bb"]
        let links: [(String) -> String] = [
            { "trojan://pw@tj.example.invalid:\($0)?sni=a#T" },
            { "ss://YWVzLTI1Ni1nY206cHc@ss.example.invalid:\($0)#S" },
            { "vless://22222222-2222-2222-2222-222222222222@vl.example.invalid:\($0)?security=tls#V" },
            { "hysteria2://pw@hy.example.invalid:\($0)?sni=a#H" },
            {
                "vmess://" + Data(#"{"ps":"M","add":"vm.example.invalid","port":"\#($0)","id":"11111111-1111-1111-1111-111111111111"}"#.utf8)
                    .base64EncodedString()
            },
        ]
        let cases = Gen<Int>.int(0 ... links.count - 1).flatMap { kind in Gen<String>.element(ports).map { links[kind]($0) } }
        let failure = Property.forAll(cases) { link in
            for proxy in ShareLinkParser.parse(link).proxies {
                guard case let .int(port)? = Self.value("port", in: proxy), (1 ... 65535).contains(port) else {
                    return "port \(String(describing: Self.value("port", in: proxy)))"
                }
            }
            return nil
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }

    /// Damaged links parse or are refused, never trap, and every node has what the core needs.
    @Test func damagedLinksNeverTrapAndNodesAreComplete() {
        let noise = Array("%@:/?#&=;+ 0aZ\u{0}é😀[]")
        let damaged = Self.link.flatMap { link in
            Gen<Int>.int(0 ... 2).flatMap { edit in Gen<Int>.int(0 ... 10000).flatMap { at in Gen<Character>.element(noise).map { char in
                var chars = Array(link)
                let index = at % chars.count
                switch edit {
                case 0: chars.remove(at: index)
                case 1: chars.insert(char, at: index)
                default: chars[index] = char
                }
                return String(chars)
            } } }
        }
        let failure = Property.forAll(damaged, count: 1000, shrink: Property.dropOneCharacter) { link in
            for proxy in ShareLinkParser.parse(link).proxies {
                let keys = proxy.map(\.0)
                for key in ["name", "type", "server", "port"] where !keys.contains(key) { return "missing \(key)" }
                if Set(keys).count != keys.count { return "a key twice: \(keys)" }
                if case let .string(server)? = Self.value("server", in: proxy), server.isEmpty { return "empty server" }
            }
            return nil
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }

    /// An imported link list has unique node names, the count it reports, groups that name only
    /// what exists, no node named like a group, and imports again to the same nodes.
    @Test func importedLinksMakeAConsistentConfigThatImportsAgain() {
        let lists = Self.link.array(1 ... 12).map { $0.joined(separator: "\n") }
        let shrink: (String) -> [String] = { text in
            Property.dropOne(text.components(separatedBy: "\n")).filter { !$0.isEmpty }.map { $0.joined(separator: "\n") }
        }
        let failure = Property.forAll(lists, shrink: shrink) { text in
            guard let result = try? ConfigImporter.normalize(text) else {
                // Refused only when every node is a usage or expiry notice, which the importer drops.
                let names = ShareLinkParser.parse(text).proxies.compactMap { proxy -> String? in
                    if case let .string(name)? = Self.value("name", in: proxy) { return name } else { return nil }
                }
                return names.allSatisfy(NodeCleanup.isInfoNode) ? nil : "refused"
            }
            guard let root = (try? Yams.load(yaml: result.text)) as? [String: Any] else { return "not a mapping" }
            let proxies = (root["proxies"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            if Set(proxies).count != proxies.count { return "a name twice: \(proxies)" }
            if proxies.count != result.nodeCount { return "nodeCount \(result.nodeCount), nodes \(proxies.count)" }
            let groups = root["proxy-groups"] as? [[String: Any]] ?? []
            let groupNames = groups.compactMap { $0["name"] as? String }
            let known = Set(proxies + groupNames + ["DIRECT", "REJECT", "REJECT-DROP", "PASS", "COMPATIBLE"])
            for group in groups {
                for member in group["proxies"] as? [String] ?? [] where !known.contains(member) { return "group names \(member)" }
            }
            if !Set(groupNames).isDisjoint(with: proxies) { return "a node named like a group" }
            guard let again = try? ConfigImporter.normalize(result.text) else { return "the result is refused" }
            let names = ((try? Yams.load(yaml: again.text)) as? [String: Any])?["proxies"] as? [[String: Any]] ?? []
            return names.compactMap { $0["name"] as? String } == proxies ? nil : "imports again as other nodes"
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }

    /// Every imported link list passes `mihomo -t`. Few cases: each one starts the core.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["VEER_MIHOMO_BIN"] != nil))
    func importedLinksPassMihomo() async throws {
        var rng = SplitMix64(seed: Property.seed)
        let lists = Self.link.array(1 ... 6)
        let validator = MihomoValidator()
        for index in 0 ..< Property.cases(20) {
            let links = lists.run(&rng)
            let text = try ConfigImporter.normalize(links.joined(separator: "\n")).text
            let check = await validator.validate(text)
            #expect(check.status == .passed, "case \(index), seed \(Property.seed): \(check.message) \(check.detail ?? "")\n\(links.joined(separator: "\n"))")
            if check.status != .passed { return }
        }
    }
}

/// Parsers and small helpers that take any input (invariants 6, 10–12).
struct ParserPropertyTests {
    /// Random and damaged DNS responses parse or throw; they never trap.
    @Test func dnsResponsesParseOrThrow() {
        var answer = DNSWire.query("example.com", type: .ipv4, id: 7, dnssec: true)
        answer[2] |= 0x80
        answer[7] = 1
        answer += [0xC0, 0x0C, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 93, 184, 216, 34]
        let byte = Gen<Int>.int(0 ... 255).map { UInt8($0) }
        let damaged = Gen<Int>.int(0 ... 10000).array(1 ... 6).flatMap { places in byte.array(6 ... 6).flatMap { values in
            Gen<Int>.int(0 ... 8).map { cut in
                var bytes = answer
                for (place, value) in zip(places, values) { bytes[place % bytes.count] = value }
                bytes.removeLast(min(cut, bytes.count))
                return bytes
            }
        } }
        let random = byte.array(0 ... 80)
        var parsed = 0
        let failure = Property.forAll(Gen<[UInt8]>.oneOf([damaged, random]), count: 2000) { bytes in
            if (try? DNSWire.parse(bytes)) != nil { parsed += 1 }
            return nil
        }
        #expect(failure == nil)
        #expect(parsed > 0, "no generated response parsed")
    }

    /// A diff keeps both texts: unchanged and removed lines give the old one, unchanged and added the new.
    @Test func aDiffReproducesBothTexts() {
        let text = Gen<String>.element(["a", "b", "c", "", "a"]).array(0 ... 30).map { $0.joined(separator: "\n") }
        let pairs = text.flatMap { old in text.map { (old, $0) } }
        let failure = Property.forAll(pairs) { old, new in
            let lines = LineDiff.diff(old, new)
            if lines.filter({ $0.kind != .added }).map(\.text) != LineDiff.split(old) { return "the old side differs" }
            if lines.filter({ $0.kind != .removed }).map(\.text) != LineDiff.split(new) { return "the new side differs" }
            return nil
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }

    @Test func uniquedKeepsTheFirstOfEachInOrder() {
        let failure = Property.forAll(Gen<Int>.int(0 ... 5).array(0 ... 20), shrink: Property.dropOne) { values in
            var seen = Set<Int>()
            let firsts = values.filter { seen.insert($0).inserted }
            return values.uniqued() == firsts ? nil : "uniqued \(values.uniqued())"
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }

    /// The fast locator places a name where the one-expression-per-place reference does.
    @Test func theLocatorAgreesWithItsReference() {
        let english = Locale(identifier: "en"), chinese = Locale(identifier: "zh-Hans")
        var fragments = [" ", "-", "|", "_", "[", "]", "01", "IPLC", "中转", "专线", "x2", "0.5x", "BGP", "→", "🇦", "🇺", "us", "uk", "hk"]
        for place in NodeLocator.places {
            fragments += [place.code, place.flag, place.code.lowercased()]
            fragments += [english, chinese].compactMap { $0.localizedString(forRegionCode: place.code) }
        }
        let failure = Property.forAll(Gen<String>.joined(fragments, count: 1 ... 5), count: 2000, shrink: Property.dropOneCharacter) { name in
            let fast = NodeLocator.locate(name), reference = NodeLocator.locateOneByOne(name)
            return fast == reference ? nil : "locate \(fast ?? "nil"), reference \(reference ?? "nil")"
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }

    /// AI region grouping and map placement always agree on the exit a name points at (audit 4.3.3).
    @Test func regionInferenceAgreesWithMapLocator() {
        let english = Locale(identifier: "en"), chinese = Locale(identifier: "zh-Hans")
        var fragments = [" ", "-", "|", "_", "North Korea", "朝鲜", "韩国", "Korea", "KP", "KR", "AM", "🇱🇰", "HK"]
        for place in NodeLocator.places {
            fragments += [place.code, place.flag, place.code.lowercased()]
            fragments += [english, chinese].compactMap { $0.localizedString(forRegionCode: place.code) }
        }
        let failure = Property.forAll(Gen<String>.joined(fragments, count: 1 ... 5), count: 2000, shrink: Property.dropOneCharacter) { name in
            let expected = NodeLocator.locate(name).flatMap(Region.init(rawValue:)) ?? .unknown
            let actual = Region.infer(from: name)
            return actual == expected ? nil : "region \(actual) vs locator \(expected) for \(name)"
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }
}
