import Foundation
import Testing
@testable import VeerCore
import VeerTestSupport

/// Replaying reviewed edits (a subscription update) must give the configuration that was reviewed.
struct ReplayPropertyTests {
    static let base = """
    proxies:
      - {name: 🇯🇵 东京 01, type: ss, server: jp1.example.invalid, port: 1, cipher: aes-128-gcm, password: p}
      - {name: 🇺🇸 洛杉矶 01, type: ss, server: us1.example.invalid, port: 1, cipher: aes-128-gcm, password: p}
      - {name: 🇭🇰 香港 01, type: ss, server: hk1.example.invalid, port: 1, cipher: aes-128-gcm, password: p}
    proxy-groups:
      - {name: 节点选择, type: select, proxies: [🇯🇵 东京 01, 🇺🇸 洛杉矶 01, 🇭🇰 香港 01]}
      - {name: 日本, type: select, proxies: [🇯🇵 东京 01]}
      - {name: 美国, type: select, proxies: [🇺🇸 洛杉矶 01]}
    rules:
      - DOMAIN-SUFFIX,old.example,节点选择
      - DOMAIN-KEYWORD,video,美国
      - MATCH,节点选择
    """

    enum Change: CustomStringConvertible {
        case route(String, String, String)
        case remove(String, String)

        var description: String {
            switch self {
            case let .route(type, value, target): "route(\(type),\(value)→\(target))"
            case let .remove(type, value): "remove(\(type),\(value))"
            }
        }
    }

    /// Writes each batch as one reviewed proposal, onto the result of the one before.
    static func write(_ batches: [[Change]], onto start: String = base) -> (edits: [EditReplay.Edit], text: String) {
        var text = start, edits: [EditReplay.Edit] = []
        for batch in batches {
            guard let document = try? ConfigDocument.parse(text) else { break }
            let operations: [EditPlan.Operation] = batch.compactMap {
                switch $0 {
                case let .route(type, value, target): document.target(named: target).map { .route(matchType: type, match: value, targetId: $0.id) }
                case let .remove(type, value): .removeRule(matchType: type, match: value)
                }
            }
            let plan = EditPlan(operations: operations)
            guard !operations.isEmpty, let result = try? PlanApplier.apply(plan, to: document) else { continue }
            edits.append(EditReplay.Edit(id: UUID(), prompt: "p", plan: plan, accepted: Set(plan.operations.indices), items: result.items, base: text))
            text = result.candidate
        }
        return (edits, text)
    }

    static func rules(_ text: String) -> [String] { (try? ConfigDocument.parse(text))?.rules ?? ["<unparseable>"] }

    static var operation: Gen<Change> {
        let domains = ["example", "a.example", "b.example", "old.example", "video", "netflix.com"]
        let types = ["DOMAIN-SUFFIX", "DOMAIN-KEYWORD", "DOMAIN"]
        let targets = ["日本", "美国", "节点选择", "🇭🇰 香港 01", "DIRECT", "REJECT"]
        return Gen<Change> { rng in
            let type = types[Int.random(in: 0 ..< types.count, using: &rng)], domain = domains[Int.random(in: 0 ..< domains.count, using: &rng)]
            return Int.random(in: 0 ..< 4, using: &rng) == 0
                ? .remove(type, domain)
                : .route(type, domain, targets[Int.random(in: 0 ..< targets.count, using: &rng)])
        }
    }

    static func shrink(_ batches: [[Change]]) -> [[[Change]]] {
        Property.dropOne(batches) + batches.indices.flatMap { index in
            Property.dropOne(batches[index]).filter { !$0.isEmpty }.map { smaller in
                var copy = batches
                copy[index] = smaller
                return copy
            }
        }
    }

    @Test func replayKeepsTheOrderAProposalWasWrittenIn() throws {
        // One proposal: a broad suffix rule and a narrower domain rule. Replaying it applied them one
        // at a time, each at the top, so they came back reversed and b.example changed exit.
        let (edits, written) = Self.write([[.route("DOMAIN-SUFFIX", "example", "DIRECT"), .route("DOMAIN", "b.example", "节点选择")]])
        let replayed = EditReplay.replay(edits, onto: Self.base)
        #expect(Self.rules(replayed.text) == Self.rules(written))
        #expect(replayed.edits.flatMap { $0.items.map(\.outcome) } == [.applied, .applied])
    }

    @Test func replayOntoTheBaseItWasWrittenOnGivesTheWrittenRules() {
        let failure = Property.forAll(Self.operation.array(1 ... 4).array(1 ... 4), shrink: Self.shrink) { batches in
            let (edits, written) = Self.write(batches)
            let replayed = EditReplay.replay(edits, onto: Self.base)
            let expected = Self.rules(written), actual = Self.rules(replayed.text)
            return actual == expected ? nil : "replay \(actual)\n  written \(expected)"
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }

    @Test func replayingOntoTheWrittenTextChangesNothing() {
        let failure = Property.forAll(Self.operation.array(1 ... 4).array(1 ... 4), shrink: Self.shrink) { batches in
            let (edits, written) = Self.write(batches)
            let again = EditReplay.replay(edits, onto: written)
            return Self.rules(again.text) == Self.rules(written) ? nil : "again \(Self.rules(again.text))\n  written \(Self.rules(written))"
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }
}
