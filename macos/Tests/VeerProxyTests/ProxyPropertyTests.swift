import Foundation
import Testing
import VeerCore
@testable import VeerProxy
import VeerTestSupport
import Yams

/// Random Edit → Undo and Redo sequences, and both runtime-config builders, against references.
@MainActor struct ReversibleChangesPropertyTests {
    /// What a step does. An `Int` picks one of the changes made so far.
    enum Step: CustomStringConvertible {
        case make, undo, redo, undoButton(Int), redoButton(Int), forget(Int), refusedUndo

        var description: String {
            switch self {
            case .make: "make"
            case .undo: "undo"
            case .redo: "redo"
            case let .undoButton(pick): "undoButton(\(pick))"
            case let .redoButton(pick): "redoButton(\(pick))"
            case let .forget(pick): "forget(\(pick))"
            case .refusedUndo: "refusedUndo"
            }
        }
    }

    static var step: Gen<Step> {
        let pick = Gen<Int>.int(0 ... 7)
        return Gen<Int>.int(0 ... 15).flatMap { roll -> Gen<Step> in
            switch roll {
            case 0 ... 4: .constant(.make)
            case 5 ... 7: .constant(.undo)
            case 8 ... 9: .constant(.redo)
            case 10 ... 11: pick.map { .undoButton($0) }
            case 12: pick.map { .redoButton($0) }
            case 13 ... 14: pick.map { .forget($0) }
            default: .constant(.refusedUndo)
            }
        }
    }

    /// The reference: two stacks of change numbers and whether each change is on.
    struct Model {
        var undo: [Int] = []
        var redo: [Int] = []
        var on: [Int: Bool] = [:]
    }

    /// The real undo manager and the model, side by side.
    @MainActor final class Harness {
        let manager = UndoManager()
        let changes = ReversibleChanges()
        let group = UUID()
        var ids: [UUID] = []
        var model = Model()
        var state: [UUID: Bool] = [:]
        var refuses = false

        init() {
            manager.groupsByEvent = false
            changes.manager = manager
        }

        /// The change `pick` names, as its number and id.
        func change(_ pick: Int) -> (Int, UUID)? { ids.isEmpty ? nil : (pick % ids.count, ids[pick % ids.count]) }

        func make() {
            let id = UUID(), number = ids.count
            ids.append(id)
            state[id] = true
            changes.made("Change", id: id, group: group, undoTo: false) { [unowned self] on in
                guard !refuses else { return false }
                state[id] = on
                return true
            }
            model.on[number] = true
            model.undo.append(number)
            model.redo.removeAll()
        }

        /// Undoes (or redoes) the top change on the model.
        func moveTop(redoing: Bool) {
            guard let number = redoing ? model.redo.popLast() : model.undo.popLast() else { return }
            model.on[number] = redoing
            if redoing { model.undo.append(number) } else { model.redo.append(number) }
        }

        /// An Undo or Redo button on one change: it acts only when that change is next.
        func button(_ pick: Int, redoing: Bool) -> String? {
            guard let (number, id) = change(pick) else { return nil }
            let done = redoing ? changes.redoIfNext(id) : changes.undoIfNext(id)
            guard done == ((redoing ? model.redo : model.undo).last == number) else { return "\(redoing ? "redo" : "undo")IfNext gave \(done)" }
            if done { moveTop(redoing: redoing) }
            return nil
        }

        func apply(_ step: Step) -> String? {
            switch step {
            case .make: make()
            case .undo: manager.undo(); moveTop(redoing: false)
            case .redo: manager.redo(); moveTop(redoing: true)
            case let .undoButton(pick): return button(pick, redoing: false)
            case let .redoButton(pick): return button(pick, redoing: true)
            case let .forget(pick):
                guard let (number, id) = change(pick) else { return nil }
                changes.forget(id)
                model.undo.removeAll { $0 == number }
                model.redo.removeAll { $0 == number }
            case .refusedUndo:
                refuses = true
                manager.undo()
                refuses = false
                // Refused: nothing changes and there is no way back, so the change leaves both stacks.
                _ = model.undo.popLast()
            }
            return nil
        }

        /// The first difference between the real state and the model, or nil.
        func difference() -> String? {
            for (number, id) in ids.enumerated() where state[id] != model.on[number] {
                return "change \(number) is \(String(describing: state[id])), expected \(String(describing: model.on[number]))"
            }
            if manager.canUndo != !model.undo.isEmpty { return "canUndo \(manager.canUndo), model undo \(model.undo)" }
            if manager.canRedo != !model.redo.isEmpty { return "canRedo \(manager.canRedo), model redo \(model.redo)" }
            return nil
        }
    }

    /// Runs `steps` on the real undo manager and on the model; the first difference, or nil.
    static func run(_ steps: [Step]) -> String? {
        let harness = Harness()
        for (index, step) in steps.enumerated() {
            if let problem = harness.apply(step) ?? harness.difference() { return "step \(index) \(step): \(problem)" }
        }
        return nil
    }

    @Test func undoAndRedoFollowAStackOfChanges() {
        let failure = Property.forAll(Self.step.array(1 ... 30), shrink: Property.dropOne) { Self.run($0) }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }
}

/// `RuntimeConfig.build` takes a fast path that keeps the profile's sections as text, or parses the
/// whole profile. Both must give the core the same config.
struct RuntimeConfigPropertyTests {
    static let extras = [
        "port: 7891\n", "socks-port: 7892\n", "tun:\n  enable: true\n", "ipv6: true\n", "mode: global\n",
        "dns:\n  enable: true\n  nameserver:\n    - https://dns.example.invalid/dns-query\n",
        "dns:\n  enable: true\n  ipv6: true\n  listen: 0.0.0.0:53\n", "allow-lan: true\n", "log-level: debug\n",
        "external-controller: 0.0.0.0:9090\n", "secret: abc\n", "find-process-mode: off\n", "rule-providers: {}\n",
        "# comment\n", "profile:\n  store-selected: true\n", "geodata-mode: true\n", "hosts:\n  a.example.invalid: 127.0.0.1\n",
        "dns:\n  enable: true\n  nameserver:\n    - tls://dot.example.invalid\n  default-nameserver:\n    - 192.0.2.1\n",
    ]

    static var settings: Gen<RuntimeSettings> {
        Gen<Int>.int(0 ... 1023).map { bits in
            var settings = RuntimeSettings(mixedPort: 20000 + bits % 97, allowLAN: bits & 1 == 1, logLevel: bits & 2 == 2 ? "debug" : "info")
            settings.ipv6 = bits & 4 == 4
            settings.processMatching = bits & 8 == 8
            settings.disableQUIC = bits & 16 == 16
            settings.dnsMode = bits & 32 == 32 ? .redirHost : .fakeIP
            settings.preferProfileDNS = bits & 64 == 64
            settings.tun = bits & 128 == 128
            if bits & 256 == 256 { settings.dnsServers = ["tls://dot.example.invalid", "192.0.2.53"] }
            return settings
        }
    }

    /// The config as sorted JSON, so key order does not count.
    static func canonical(_ yaml: String) -> String? {
        guard let value = try? Yams.load(yaml: yaml),
              let data = try? JSONSerialization.data(withJSONObject: ["v": value], options: [.sortedKeys]) else { return nil }
        return String(bytes: data, encoding: .utf8)
    }

    @Test func bothBuildersGiveTheSameConfig() throws {
        let base = try ConfigImporter.normalize("trojan://pw@a.example.invalid:443?sni=a#A\ntrojan://pw@b.example.invalid:443?sni=b#B").text
        let cases = Gen<String>.element(Self.extras).array(0 ... 5).flatMap { extras in Self.settings.map { (extras, $0) } }
        var fast = 0
        let failure = Property.forAll(cases) { extras, settings in
            let profile = extras.joined() + base
            guard let kept = try? RuntimeConfig.buildKeepingSections(profile: profile, settings: settings, controllerPort: 31000, secret: "s") else {
                return nil
            }
            fast += 1
            guard let parsed = try? RuntimeConfig.buildByParsing(profile: profile, settings: settings, controllerPort: 31000, secret: "s") else {
                return "only the fast path builds it"
            }
            guard let fastJSON = Self.canonical(kept), let parsedJSON = Self.canonical(parsed) else { return "a result does not load" }
            return fastJSON == parsedJSON ? nil : "fast \(fastJSON.prefix(600))\n  parsed \(parsedJSON.prefix(600))"
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
        // Enough cases must take the fast path, or the comparison proves little. Profiles that repeat
        // a top-level key (two `dns:` sections) take the parsing path on purpose.
        #expect(fast > 60, "fast path \(fast)")
    }
}
