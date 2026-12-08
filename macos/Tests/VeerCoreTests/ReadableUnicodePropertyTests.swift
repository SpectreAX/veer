import Foundation
import Testing
@testable import VeerCore
import VeerTestSupport
import Yams

/// `ConfigImporter.readableUnicode` turns libyaml's `\UXXXXXXXX` escapes back into characters. Only a
/// double-quoted scalar has escapes: elsewhere the same text is literal and must stay.
struct ReadableUnicodePropertyTests {
    @Test func aPlainScalarKeepsItsBackslashText() {
        let yaml = "proxies:\n- name: \\U0001F600\n  type: direct\n"
        #expect(ConfigImporter.readableUnicode(yaml) == yaml)
    }

    @Test func singleQuotesCommentsAndBlockTextKeepTheirBackslashText() {
        let yaml = "a: '\\U0001F600'\nb: x # \"\\U0001F600\"\nc: |\n  \"\\U0001F600\"\nd: \"\\U0001F600\"\n"
        #expect(ConfigImporter.readableUnicode(yaml) == "a: '\\U0001F600'\nb: x # \"\\U0001F600\"\nc: |\n  \"\\U0001F600\"\nd: \"😀\"\n")
    }

    static var plain: Gen<String> {
        let parts = ["a", "😀", "\\U0001F600", "\\U0001F1ED", "x\"y", " - \"z\"", ", \"b\"", "U", "0001F600", " #c \"\\U0001F600\""]
        return Gen<String>.joined(parts, count: 1 ... 4).map { "a" + $0 }
    }

    static var doubleQuoted: Gen<String> {
        let parts = ["a", " ", "\\U0001F600", "\\U0001F1ED", "\\\\U0001F600", "\\\"", "\\\\", "😀", "\\u00e9", "'", "\\UFFFFFFFF"]
        return Gen<String>.joined(parts, count: 0 ... 4).map { "\"\($0)\"" }
    }

    static var singleQuoted: Gen<String> {
        Gen<String>.joined(["a", " ", "\\U0001F600", "''", "\"", "😀"], count: 0 ... 4).map { "'\($0)'" }
    }

    static var scalar: Gen<String> { Gen<String>.oneOf([plain, doubleQuoted, singleQuoted]) }

    /// One entry of a sequence, in the shapes libyaml and people write.
    static var entry: Gen<String> {
        Gen<String>.oneOf([
            scalar.map { "  - name: \($0)" },
            scalar.flatMap { first in scalar.map { "  - [\(first), \($0)]" } },
            scalar.flatMap { first in scalar.map { "  - {k: \(first), v: \($0)}" } },
            doubleQuoted.flatMap { key in scalar.map { "  - \(key): \($0)" } },
            scalar.map { "  # \($0)" },
            scalar.map { "  - text: |\n      \($0)\n      line two" },
        ])
    }

    static var document: Gen<String> { entry.array(1 ... 6).map { "items:\n" + $0.joined(separator: "\n") + "\n" } }

    @Test func rewritingNeverChangesWhatTheYAMLMeans() {
        var checked = 0
        let failure = Property.forAll(Self.document, count: 2000) { yaml in
            guard let before = try? Yams.compose(yaml: yaml) else { return nil }
            checked += 1
            let output = ConfigImporter.readableUnicode(yaml)
            guard let after = try? Yams.compose(yaml: output) else { return "output does not parse:\n\(output)" }
            return before == after ? nil : "meaning changed:\n\(yaml)→\n\(output)"
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
        #expect(checked > 500, "only \(checked) generated documents parsed")
    }

    @Test func whatLibyamlEscapesComesBackReadable() throws {
        let text = Gen<String>.joined(["🇯🇵", "🇭🇰", "😀", "东京", "a", " ", "-", ":", "\"", "'", "#", "\\"], count: 1 ... 6)
        let failure = Property.forAll(text.array(1 ... 5)) { names in
            let node = Node.sequence(.init(names.map { Node.mapping(.init([(Node("name"), Node($0))])) }))
            guard let escaped = try? Yams.serialize(node: node, indent: 2, width: -1, allowUnicode: false) else { return "serialize threw" }
            let readable = ConfigImporter.readableUnicode(escaped)
            guard let after = try? Yams.compose(yaml: readable), let before = try? Yams.compose(yaml: escaped), before == after else {
                return "meaning changed:\n\(escaped)→\n\(readable)"
            }
            return readable.contains("\\U") ? "escape left:\n\(readable)" : nil
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }
}
