import Foundation
import Testing
@testable import VeerCore
import VeerTestSupport

/// A list of more than 2,500 share links is refused, before its links are read.
struct ImportLimitTests {
    static func links(_ count: Int) -> String {
        (0 ..< count).map { "ss://YWVzLTI1Ni1nY206cHc@s\($0).example.invalid:8388#N\($0)" }.joined(separator: "\n")
    }

    @Test func twoThousandFiveHundredLinksImportAndOneMoreIsRefused() throws {
        #expect(try ConfigImporter.normalize(Self.links(2500)).nodeCount == 2500)
        #expect(throws: EditorError.self) { try ConfigImporter.normalize(Self.links(2501)) }
        let encoded = Data(Self.links(2501).utf8).base64EncodedString()
        let error = #expect(throws: EditorError.self) { try ConfigImporter.normalize(encoded) }
        #expect(error?.message == String(localized: "节点超过 2500 个，请先缩小订阅范围。"))
    }

    static let vmess = Data(#"{"ps":"V","add":"m.example.invalid","port":"443","id":"11111111-1111-1111-1111-111111111111"}"#.utf8)
        .base64EncodedString()

    static var line: Gen<String> {
        let links = ["ss://YWVzLTI1Ni1nY206cHc@s.example.invalid:8388#A", "ss://broken", "SS://YWVzLTI1Ni1nY206cHc@s.example.invalid:8388#B",
                     "trojan://pw@t.example.invalid:443#T", "trojan://", "hy2://pw@h.example.invalid:443#H",
                     "vmess://" + Self.vmess,
                     "socks5://u:p@s.example.invalid:1080#S", "http://h.example.invalid:8080#P", "wireguard://x@w.example.invalid:1#W",
                     "  vless://22222222-2222-2222-2222-000000000001@v.example.invalid:443?encryption=none#L  ", "note: see https://example.invalid",
                     "", "# comment", "x+y://z"]
        return Gen<String>.element(links)
    }

    @Test func theCountIsNeverBelowTheNodesTheLinksMake() {
        let failure = Property.forAll(Self.line.array(0 ... 30).map { $0.joined(separator: "\n") }) { text in
            let count = ShareLinkParser.linkCount(text), nodes = ShareLinkParser.parse(text).proxies.count
            return count >= nodes ? nil : "count \(count) < nodes \(nodes)"
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }
}
