import Foundation
import Testing
@testable import VeerApp
import VeerCore
import VeerProxy
import VeerTestSupport

/// State-machine exploration, crash/proxy race checks, and real `ProxyStore` interleavings
/// (audit 4.2, batch 4). Everything runs in memory against a fake `SystemProxy` and stub core.
@MainActor struct CoreLifecycleModelTests {
    @Test func manageProfilesOpensSheetWithoutStartingStoppedCore() throws {
        let fakeProxy = FakeMacProxy()
        let (store, root) = try Self.makeStore(proxy: fakeProxy.systemProxy)
        defer { TestFiles.remove(root) }

        store.onboarding = .addProfile
        store.manageProfiles()

        #expect(store.showingProfiles)
        #expect(store.onboarding == nil)
        #expect(store.phase == .stopped)
        #expect(!fakeProxy.anyEnabled)
    }

    @Test func activateSwitchesProfileWhileCoreIsStoppedWithoutStartingCore() throws {
        let fakeProxy = FakeMacProxy()
        let (store, root) = try Self.makeStore(proxy: fakeProxy.systemProxy)
        defer { TestFiles.remove(root) }

        let secondID = try #require(store.profiles.last?.id)
        #expect(secondID != store.activeProfileID)
        store.activate(secondID)

        #expect(store.activeProfileID == secondID)
        #expect(store.phase == .stopped)
        #expect(store.switchingTo == nil)
        #expect(!fakeProxy.anyEnabled)
    }

    @Test func coreExitWhileSystemProxyEnableIsInFlightRestoresProxyAndKeepsPreference() async throws {
        let fakeProxy = FakeMacProxy()
        let (store, root) = try Self.makeStore(proxy: fakeProxy.systemProxy)
        defer { TestFiles.remove(root) }

        Self.armStubRunning(store)
        store.systemProxyRemembered = true

        let gate = fakeProxy.armEnableGate()
        store.setSystemProxy(true)
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                gate.entered.wait()
                continuation.resume()
            }
        }

        // Core crashes while `enable` is still in flight on the background proxy queue.
        store.coreExited(status: 1, log: ["level=fatal msg=\"boom\""])
        gate.release.signal()
        await store.systemProxyWork.finish()

        #expect(store.phase.isFailed)
        #expect(!store.systemProxyOn)
        #expect(!fakeProxy.anyEnabled, "Mac proxy must not stay pointed at a crashed core")
        #expect(store.systemProxyRemembered, "Crash restore must keep the user's preference for the next start")
    }

    @Test func boundedStateExplorerHoldsAllSafetyAndLivenessInvariants() {
        let result = CoreLifecycleExplorer.run(bypassProxyQueueOnCrash: false)
        #expect(result.visited > 500)
        #expect(result.failure == nil, "\(result.failure ?? "")")
    }

    @Test func boundedStateExplorerCatchesBypassedCrashRestoreMutation() {
        let result = CoreLifecycleExplorer.run(bypassProxyQueueOnCrash: true)
        #expect(result.failure != nil, "Explorer must catch bypassing systemProxyWork on crash")
    }

    @Test func realStoreRandomInterleavingsLeaveNoOrphanedSystemProxy() async throws {
        let actions: Gen<[RealStep]> = Gen<Int>.int(0 ... 5).flatMap { kind in
            switch kind {
            case 0: Gen.constant(.setProxy(true))
            case 1: Gen.constant(.setProxy(false))
            case 2: Gen.constant(.stop)
            case 3: Gen.constant(.crash)
            case 4: Gen.constant(.restart)
            default: Gen<Int>.int(0 ... 1).map { .activate($0) }
            }
        }.array(1 ... 12)

        var rng = SplitMix64(seed: Property.seed)
        let runs = Property.cases(80)
        for index in 0 ..< runs {
            let sequence = actions.run(&rng)
            if let failure = await runRealInterleaving(sequence) {
                Issue.record("case \(index) failed: \(failure)\nsteps: \(sequence)")
                break
            }
        }
    }

    private enum RealStep: Equatable, CustomStringConvertible {
        case setProxy(Bool), stop, crash, restart, activate(Int)

        var description: String {
            switch self {
            case .setProxy(let on): "setProxy(\(on))"
            case .stop: "stop"
            case .crash: "crash"
            case .restart: "restart"
            case .activate(let idx): "activate(\(idx))"
            }
        }
    }

    private func runRealInterleaving(_ sequence: [RealStep]) async -> String? {
        let fakeProxy = FakeMacProxy()
        guard let (store, root) = try? Self.makeStore(proxy: fakeProxy.systemProxy) else { return "failed to make store" }
        defer { TestFiles.remove(root) }
        let ids = store.profiles.map(\.id)
        Self.armStubRunning(store)

        for step in sequence {
            if let issue = applyStep(step, on: store, ids: ids) { return issue }
        }
        await store.coreConfigWork.finish()
        await store.systemProxyWork.finish()
        if store.phase != .running && (fakeProxy.anyEnabled || store.systemProxyOn) {
            return "orphaned proxy: phase=\(store.phase) fakeEnabled=\(fakeProxy.anyEnabled) storeOn=\(store.systemProxyOn)"
        }
        return store.switchingTo == nil ? nil : "switchingTo remained non-nil after draining queue"
    }

    private func applyStep(_ step: RealStep, on store: ProxyStore, ids: [UUID]) -> String? {
        switch step {
        case .setProxy(let on): store.setSystemProxy(on)
        case .stop:
            let rememberedBefore = store.systemProxyRemembered
            store.stop()
            if store.systemProxyRemembered != rememberedBefore { return "stop() changed systemProxyRemembered" }
            if store.systemProxyOn { return "stop() left systemProxyOn true" }
        case .crash:
            if store.core != nil { store.coreExited(status: 1, log: []) }
        case .restart:
            if store.phase != .running { Self.armStubRunning(store) }
        case .activate(let index):
            store.activate(ids[index % ids.count])
        }
        return nil
    }

    private static func armStubRunning(_ store: ProxyStore) {
        store.core = StubCore()
        store.runningPort = 7890
        store.controllerAccess = (9090, "secret")
        store.controller = MihomoController(base: URL(string: "http://127.0.0.1:9090")!, secret: "secret", transport: Self.stubTransport)
        store.phase = .running
    }

    private static let stubTransport: MihomoController.Transport = { request in
        let path = request.url?.path ?? ""
        let body: String
        let status: Int
        if request.httpMethod == "PUT" {
            (status, body) = (204, "")
        } else if path == "/proxies" {
            let json = #"{"proxies":{"G":{"name":"G","type":"Selector","now":"DIRECT","all":["DIRECT"]},"#
                + #""GLOBAL":{"name":"GLOBAL","type":"Selector","all":["G"]}}}"#
            (status, body) = (200, json)
        } else if path.hasSuffix("/delay") {
            (status, body) = (200, #"{"delay":10}"#)
        } else if path == "/configs" {
            (status, body) = (200, #"{"mode":"rule"}"#)
        } else if path.hasPrefix("/providers/") {
            (status, body) = (200, #"{"providers":{}}"#)
        } else {
            (status, body) = (200, "{}")
        }
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    private static func makeStore(proxy: SystemProxy) throws -> (ProxyStore, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("veer-lifecycle-\(UUID().uuidString)")
        let paths = VeerPaths(root: root)
        try paths.prepare()
        let profiles = ProfileStore(paths: paths, secrets: FileKeyStore(url: paths.secrets))
        let first = Profile(name: "A", isSubscription: false, nodeCount: 1)
        let second = Profile(name: "B", isSubscription: false, nodeCount: 1)
        let yaml = "proxies:\n  - {name: DIRECT, type: direct}\nproxy-groups:\n  - {name: G, type: select, proxies: [DIRECT]}\nrules:\n  - MATCH,G\n"
        try profiles.save(first, text: yaml)
        try profiles.save(second, text: yaml)
        let defaults = TestFiles.defaults(in: root)
        defaults.set(false, forKey: "showExitIP")
        defaults.set(first.id.uuidString, forKey: "activeProfile")
        let store = ProxyStore(paths: paths, systemProxy: proxy, binary: nil, defaults: defaults)
        return (store, root)
    }
}

private final class StubCore: CoreRunning, @unchecked Sendable {
    var tail: [String] = []
    func start(config: URL, onExit: @escaping @Sendable (Int32, [String]) -> Void) async throws {}
    func stop() {}
}

private final class FakeMacProxy: @unchecked Sendable {
    struct Gate {
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
    }

    private let lock = NSLock()
    private var enabledKinds: Set<String> = []
    private var serverHost = ""
    private var serverPort = 0
    private var bypass: [String] = []
    private var gate: Gate?

    var anyEnabled: Bool { lock.withLock { !enabledKinds.isEmpty } }

    func armEnableGate() -> Gate {
        let armed = Gate()
        lock.withLock { gate = armed }
        return armed
    }

    var systemProxy: SystemProxy { SystemProxy(runner: { [weak self] args in try self?.handle(args) ?? "" }) }

    private func handle(_ args: [String]) throws -> String {
        guard let cmd = args.first else { return "" }
        if cmd == "-setwebproxy", let pause = lock.withLock({ let armedGate = gate; gate = nil; return armedGate }) {
            pause.entered.signal()
            pause.release.wait()
        }
        return lock.withLock { execute(cmd, args) }
    }

    private func execute(_ cmd: String, _ args: [String]) -> String {
        if cmd == "-listallnetworkservices" { return "An asterisk (*) denotes disabled.\nWi-Fi\n" }
        if cmd == "-getproxybypassdomains" {
            return bypass.isEmpty ? "There aren't any bypass domains set on Wi-Fi.\n" : bypass.joined(separator: "\n")
        }
        if cmd == "-setproxybypassdomains" {
            bypass = Array(args.dropFirst(2)).filter { !$0.isEmpty }
            return ""
        }
        if let kind = ["-getwebproxy": "web", "-getsecurewebproxy": "secure", "-getsocksfirewallproxy": "socks"][cmd] {
            return status(enabled: enabledKinds.contains(kind))
        }
        if let kind = ["-setwebproxy": "web", "-setsecurewebproxy": "secure", "-setsocksfirewallproxy": "socks"][cmd] {
            enabledKinds.insert(kind)
            serverHost = args[2]
            serverPort = Int(args[3]) ?? 0
            return ""
        }
        if let kind = ["-setwebproxystate": "web", "-setsecurewebproxystate": "secure", "-setsocksfirewallproxystate": "socks"][cmd] {
            if args[2] == "on" { enabledKinds.insert(kind) } else { enabledKinds.remove(kind) }
        }
        return ""
    }

    private func status(enabled: Bool) -> String {
        "Enabled: \(enabled ? "Yes" : "No")\nServer: \(serverHost)\nPort: \(serverPort)\n"
    }
}

// MARK: - Bounded BFS State-Machine Explorer (Audit 4.2)

private enum CoreLifecycleExplorer {
    enum Phase: Hashable { case stopped, starting, running, failed }

    enum CoreOp: Hashable {
        case start(ticket: Int)
        case switchTo(target: Int, previous: Int?, ticket: Int)
        case reload(ticket: Int)
    }

    enum ProxyOp: Hashable { case enable, restore }

    struct State: Hashable {
        var phase: Phase = .stopped
        var activeProfile = 0
        var switchingTo: Int?
        var committedProfile: Int?
        var profileAfterStartup: Int?
        var runningProfile: Int?
        var generation = 0
        var coreQueue: [CoreOp] = []
        var systemProxyOn = false
        var rememberedSystemProxy = false
        var macProxyEnabled = false
        var proxyQueue: [ProxyOp] = []
        var staleWriteHappened = false
    }

    struct Outcome {
        let visited: Int
        let failure: String?
    }

    static func run(bypassProxyQueueOnCrash: Bool, maxStates: Int = 60_000) -> Outcome {
        var visited: Set<State> = [State()]
        var queue: [State] = [State()]
        var head = 0

        while head < queue.count, visited.count < maxStates {
            let state = queue[head]
            head += 1
            if let violation = check(state) {
                return Outcome(visited: visited.count, failure: violation)
            }
            for next in successors(of: state, bypassProxyQueueOnCrash: bypassProxyQueueOnCrash) where visited.insert(next).inserted {
                queue.append(next)
            }
        }
        return Outcome(visited: visited.count, failure: nil)
    }

    private static func check(_ state: State) -> String? {
        if state.phase == .running, state.switchingTo == nil, state.coreQueue.isEmpty, state.runningProfile != state.activeProfile {
            return "running profile mismatch: running=\(String(describing: state.runningProfile)) active=\(state.activeProfile)"
        }
        if state.phase == .stopped || state.phase == .failed, state.proxyQueue.isEmpty, state.macProxyEnabled || state.systemProxyOn {
            return "orphaned proxy in \(state.phase): mac=\(state.macProxyEnabled) ui=\(state.systemProxyOn)"
        }
        if state.staleWriteHappened { return "stale generation ticket wrote state" }
        if state.switchingTo == nil, state.committedProfile != nil { return "committedProfile leaked past idle switch" }
        if state.switchingTo != nil, !canQuiesceSwitch(state) { return "switchingTo could not quiesce: \(state)" }
        return nil
    }

    private static func canQuiesceSwitch(_ start: State) -> Bool {
        var seen: Set<State> = [start]
        var stack: [State] = [start]
        while let current = stack.popLast() {
            if current.switchingTo == nil { return true }
            for next in drainCoreStep(current) where seen.insert(next).inserted {
                stack.append(next)
            }
        }
        return false
    }

    private static func drainCoreStep(_ state: State) -> [State] {
        guard let op = state.coreQueue.first else { return [stop(state)] }
        switch op {
        case .start(let ticket):
            return [finishStart(state, ticket: ticket, ok: true), finishStart(state, ticket: ticket, ok: false)]
        case let .switchTo(target, previous, ticket):
            return [
                finishSwitch(state, target: target, previous: previous, ticket: ticket, ok: true),
                finishSwitch(state, target: target, previous: previous, ticket: ticket, ok: false),
            ]
        case .reload(let ticket):
            return [finishReload(state, ticket: ticket)]
        }
    }

    private static func successors(of state: State, bypassProxyQueueOnCrash: Bool) -> [State] {
        var next: [State] = []
        if state.phase != .starting, state.phase != .running, state.generation < 3, state.coreQueue.count < 2 {
            next.append(start(state))
        }
        if state.phase == .running || state.phase == .starting {
            next.append(stop(state))
            next.append(coreExits(state, bypassProxyQueueOnCrash: bypassProxyQueueOnCrash))
        }
        if state.generation < 3, state.coreQueue.count < 2 {
            next.append(activate(state, id: 0))
            next.append(activate(state, id: 1))
            if state.phase == .running, state.switchingTo == nil { next.append(reload(state)) }
        }
        if state.proxyQueue.count < 2 {
            if state.phase == .running { next.append(setSystemProxy(state, on: true, remember: true)) }
            next.append(setSystemProxy(state, on: false, remember: true))
        }
        next.append(contentsOf: queueSteps(state))
        return next
    }

    private static func queueSteps(_ state: State) -> [State] {
        var out: [State] = []
        if let op = state.coreQueue.first {
            switch op {
            case .start(let ticket):
                out.append(finishStart(state, ticket: ticket, ok: true))
                out.append(finishStart(state, ticket: ticket, ok: false))
            case let .switchTo(target, previous, ticket):
                out.append(finishSwitch(state, target: target, previous: previous, ticket: ticket, ok: true))
                out.append(finishSwitch(state, target: target, previous: previous, ticket: ticket, ok: false))
            case .reload(let ticket):
                out.append(finishReload(state, ticket: ticket))
            }
        }
        if !state.proxyQueue.isEmpty { out.append(completeProxyOp(state)) }
        if state.generation > 0 { out.append(lateLatency(state, ticket: state.generation - 1)) }
        return out
    }

    private static func start(_ state: State) -> State {
        var next = state
        next.phase = .starting
        next.coreQueue.append(.start(ticket: next.generation))
        return next
    }

    private static func finishStart(_ state: State, ticket: Int, ok: Bool) -> State {
        var next = state
        next.coreQueue.removeFirst()
        let deferred = next.profileAfterStartup
        if ticket == next.generation { next.profileAfterStartup = nil }
        guard next.phase == .starting, ticket == next.generation else { return next }
        if ok {
            next.phase = .running
            next.runningProfile = next.activeProfile
            if next.rememberedSystemProxy, !next.systemProxyOn { next = setSystemProxy(next, on: true, remember: false) }
            if let deferred { next = activate(next, id: deferred) }
        } else {
            next.phase = .failed
            if next.systemProxyOn { next = setSystemProxy(next, on: false, remember: false) }
        }
        return next
    }

    private static func stop(_ state: State) -> State {
        var next = state
        if next.systemProxyOn { next = setSystemProxy(next, on: false, remember: false) }
        next.generation += 1
        next.switchingTo = nil
        next.committedProfile = nil
        next.profileAfterStartup = nil
        next.runningProfile = nil
        next.phase = .stopped
        return next
    }

    private static func coreExits(_ state: State, bypassProxyQueueOnCrash: Bool) -> State {
        var next = state
        next.generation += 1
        next.switchingTo = nil
        next.committedProfile = nil
        next.runningProfile = nil
        if next.systemProxyOn {
            if bypassProxyQueueOnCrash {
                next.macProxyEnabled = false
                next.systemProxyOn = false
            } else {
                next = setSystemProxy(next, on: false, remember: false)
            }
        }
        next.phase = .failed
        return next
    }

    private static func activate(_ state: State, id: Int) -> State {
        var next = state
        if next.phase == .starting {
            next.profileAfterStartup = id
            return next
        }
        next.profileAfterStartup = nil
        guard id != (next.switchingTo ?? next.activeProfile) else { return next }
        let previous = next.switchingTo == nil ? next.activeProfile : next.committedProfile
        if next.switchingTo == nil { next.committedProfile = next.activeProfile }
        next.activeProfile = id
        next.generation += 1
        guard next.phase == .running else {
            next.switchingTo = nil
            next.committedProfile = nil
            if next.phase == .failed { next = start(next) }
            return next
        }
        next.switchingTo = id
        next.coreQueue.append(.switchTo(target: id, previous: previous, ticket: next.generation))
        return next
    }

    private static func finishSwitch(_ state: State, target: Int, previous: Int?, ticket: Int, ok: Bool) -> State {
        var next = state
        next.coreQueue.removeFirst()
        guard ticket == next.generation, next.activeProfile == target, next.phase == .running else { return next }
        next.switchingTo = nil
        next.committedProfile = nil
        if ok {
            next.runningProfile = target
        } else if let previous {
            next.activeProfile = previous
            next.runningProfile = previous
        }
        return next
    }

    private static func reload(_ state: State) -> State {
        var next = state
        next.coreQueue.append(.reload(ticket: next.generation))
        return next
    }

    private static func finishReload(_ state: State, ticket: Int) -> State {
        var next = state
        next.coreQueue.removeFirst()
        guard ticket == next.generation, next.phase == .running, next.switchingTo == nil else { return next }
        next.runningProfile = next.activeProfile
        return next
    }

    private static func setSystemProxy(_ state: State, on: Bool, remember: Bool) -> State {
        var next = state
        guard !on || next.phase == .running else { return next }
        next.systemProxyOn = on
        if remember { next.rememberedSystemProxy = on }
        next.proxyQueue.append(on ? .enable : .restore)
        return next
    }

    private static func completeProxyOp(_ state: State) -> State {
        var next = state
        let proxyOp = next.proxyQueue.removeFirst()
        next.macProxyEnabled = proxyOp == .enable
        return next
    }

    private static func lateLatency(_ state: State, ticket: Int) -> State {
        guard ticket == state.generation else { return state }
        var next = state
        next.staleWriteHappened = true
        return next
    }
}
