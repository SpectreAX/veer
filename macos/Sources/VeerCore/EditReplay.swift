import Foundation

/// Re-applies the edits written into a session's draft to new configuration text, such as a
/// refreshed subscription. A plan names exits by ids that only hold for the draft it was made
/// against, so each operation is translated through exit names before it is applied again.
public enum EditReplay {
    /// The accepted operations of one written proposal, with the draft they were written onto.
    public struct Edit: Sendable {
        public let id: UUID
        public let prompt: String
        public let plan: EditPlan
        public let accepted: Set<Int>
        public let items: [ChangeItem]
        public let base: String

        public init(id: UUID, prompt: String, plan: EditPlan, accepted: Set<Int>, items: [ChangeItem], base: String) {
            self.id = id
            self.prompt = prompt
            self.plan = plan
            self.accepted = accepted
            self.items = items
            self.base = base
        }
    }

    public enum Outcome: Sendable, Equatable, Codable {
        case applied
        /// Applied, with a difference the user should know about.
        case adjusted(String)
        /// Nothing to do: the new text already reads this way.
        case unchanged(String)
        /// Not applied, and why.
        case conflict(String)
    }

    public struct ItemResult: Sendable, Identifiable, Equatable, Codable {
        public var id: Int { item.id }
        /// The change as it was first written.
        public let item: ChangeItem
        public let outcome: Outcome
    }

    public struct EditResult: Sendable, Identifiable, Equatable, Codable {
        public let id: UUID
        public let prompt: String
        public let items: [ItemResult]
    }

    public struct Result: Sendable, Equatable, Codable {
        public let text: String
        public let edits: [EditResult]

        public var appliedCount: Int { count { if case .applied = $0 { true } else if case .adjusted = $0 { true } else { false } } }
        public var unchangedCount: Int { count { if case .unchanged = $0 { true } else { false } } }
        public var conflictCount: Int { count { if case .conflict = $0 { true } else { false } } }

        private func count(_ matches: (Outcome) -> Bool) -> Int {
            edits.reduce(0) { $0 + $1.items.filter { matches($0.outcome) }.count }
        }
    }

    /// The edits in a session's draft, oldest first: proposals that were written and not undone.
    public static func edits(of session: Session) -> [Edit] {
        session.turns.compactMap { turn in
            guard let proposal = turn.proposal, proposal.status == .written else { return nil }
            return Edit(id: turn.id, prompt: turn.prompt, plan: proposal.plan, accepted: proposal.accepted,
                        items: proposal.items, base: proposal.writtenFrom ?? proposal.baseDraft)
        }
    }

    /// Applies `edits` to `text` in order. Each new group, with the changes that point to it, is
    /// translated as one bundle; every other operation on its own, so one conflict costs only itself.
    /// The bundles that translate are then applied together, in the order of the plan, as the edit
    /// was first written.
    public static func replay(_ edits: [Edit], onto text: String, regionOverrides: [String: Region] = [:]) -> Result {
        var current = text
        var results: [EditResult] = []
        // Groups this replay created under another name, because the new text already has one.
        var renamed: [String: String] = [:]
        var verification: [String: RuleSetVerification] = [:]
        for edit in edits {
            for item in edit.items { if let provider = item.provider { verification[provider.url] = provider.verification } }
        }

        for edit in edits {
            var outcomes: [Int: Outcome] = [:]
            if let document = try? ConfigDocument.parse(current) {
                let steps = translate(edit, into: document, renamed: renamed, outcomes: &outcomes)
                let context = ApplyContext(document: document, regions: regions(for: document, overrides: regionOverrides), verification: verification)
                if let candidate = apply(steps, of: edit, in: context, renamed: &renamed, outcomes: &outcomes) { current = candidate }
            } else {
                for index in bundles(of: edit).joined() { outcomes[index] = .conflict(String(localized: "新内容无法解析。")) }
            }
            let items = edit.items.filter { edit.accepted.contains($0.id) }.sorted { $0.id < $1.id }
                .map { ItemResult(item: $0, outcome: outcomes[$0.id] ?? .conflict(String(localized: "无法应用。"))) }
            results.append(EditResult(id: edit.id, prompt: edit.prompt, items: items))
        }
        return Result(text: current, edits: results)
    }

    // MARK: Applying

    /// One bundle's operations, translated into the text being replayed onto.
    private struct Step {
        var operations: [EditPlan.Operation] = []
        /// Each operation's index in the edit's plan.
        var positions: [Int] = []
        var notes: [Int: String] = [:]
    }

    private struct ApplyContext {
        let document: ConfigDocument
        let regions: [String: Region]
        let verification: [String: RuleSetVerification]

        func apply(_ operations: [EditPlan.Operation]) throws -> ApplyResult {
            try PlanApplier.apply(EditPlan(operations: operations), to: document, regions: regions, verification: verification)
        }
    }

    /// Translates each bundle on its own; a bundle that cannot be translated is a conflict.
    private static func translate(_ edit: Edit, into document: ConfigDocument, renamed: [String: String], outcomes: inout [Int: Outcome]) -> [Step] {
        let origin = try? ConfigDocument.parse(edit.base)
        let newGroups = newGroupIDs(in: edit.plan)
        var steps: [Step] = []
        for bundle in bundles(of: edit) {
            var step = Step()
            var failure: String?
            for index in bundle {
                switch translate(edit.plan.operations[index], item: edit.items.first { $0.id == index },
                                 origin: origin, into: document, renamed: renamed, newGroupIDs: newGroups) {
                case .operation(let operation, let note):
                    step.operations.append(operation)
                    step.positions.append(index)
                    if let note { step.notes[index] = note }
                case .skip(let reason):
                    outcomes[index] = .unchanged(reason)
                case .fail(let reason):
                    failure = failure ?? reason
                    outcomes[index] = .conflict(reason)
                }
            }
            if let failure {
                // A group and the changes pointing to it stand or fall together.
                for index in step.positions { outcomes[index] = .conflict(failure) }
            } else if !step.operations.isEmpty {
                steps.append(step)
            }
        }
        return steps
    }

    /// Applies the steps in one pass, in plan order: applied one at a time, new rules would each go to
    /// the top and come back reversed. A step that fails on its own is left out as a conflict first,
    /// so it costs only itself. Returns the new text, or nil when nothing was applied.
    private static func apply(_ steps: [Step], of edit: Edit, in context: ApplyContext,
                              renamed: inout [String: String], outcomes: inout [Int: Outcome]) -> String? {
        let (kept, unchanged) = steps.count > 1 ? trial(steps, in: context, outcomes: &outcomes) : (steps, [])
        let ordered = kept.flatMap { zip($0.positions, $0.operations) }.sorted { $0.0 < $1.0 }
        guard !ordered.isEmpty else { return nil }
        let result: ApplyResult
        do {
            result = try context.apply(ordered.map(\.1))
        } catch {
            for (index, _) in ordered { outcomes[index] = .conflict(reason(error)) }
            return nil
        }
        let notes = kept.reduce(into: [Int: String]()) { $0.merge($1.notes) { first, _ in first } }
        for (offset, (index, operation)) in ordered.enumerated() {
            if !result.changed || unchanged.contains(index) {
                outcomes[index] = .unchanged(String(localized: "新内容里已经是这样了。"))
            } else {
                outcomes[index] = notes[index].map { .adjusted($0) } ?? .applied
            }
            if case .group = operation, let created = renaming(index, at: offset, of: edit, in: result, renamed: &renamed) {
                outcomes[index] = .adjusted(String(localized: "新内容里已有同名出口，这次新建为“\(created)”。"))
            }
        }
        return result.candidate
    }

    /// Applies each step alone: one that fails is a conflict and left out, and one that changes nothing
    /// gives its plan positions as unchanged.
    private static func trial(_ steps: [Step], in context: ApplyContext, outcomes: inout [Int: Outcome]) -> (kept: [Step], unchanged: Set<Int>) {
        var kept: [Step] = [], unchanged = Set<Int>()
        for step in steps {
            do {
                if try !context.apply(step.operations).changed { unchanged.formUnion(step.positions) }
                kept.append(step)
            } catch {
                for index in step.positions { outcomes[index] = .conflict(reason(error)) }
            }
        }
        return (kept, unchanged)
    }

    /// The name a new group got because the text already had its name, recorded so later edits follow it.
    private static func renaming(_ index: Int, at offset: Int, of edit: Edit, in result: ApplyResult, renamed: inout [String: String]) -> String? {
        guard let original = edit.items.first(where: { $0.id == index })?.group?.name,
              let created = result.items.first(where: { $0.id == offset })?.group?.name, created != original else { return nil }
        renamed[original] = created
        return created
    }

    private static func reason(_ error: Error) -> String {
        (error as? EditorError)?.message ?? String(localized: "无法应用。")
    }

    // MARK: Translation

    private struct TranslationFailure: Error { let reason: String }

    private enum Translation {
        case operation(EditPlan.Operation, note: String?)
        case skip(String)
        case fail(String)
    }

    /// Accepted operations grouped into the steps they are applied in, in plan order.
    static func bundles(of edit: Edit) -> [[Int]] {
        let accepted = edit.plan.operations.indices.filter { edit.accepted.contains($0) }
        var bundles: [[Int]] = []
        var placed = Set<Int>()
        for index in accepted where !placed.contains(index) {
            if case .group(let spec) = edit.plan.operations[index] {
                let dependents = accepted.filter { other in
                    switch edit.plan.operations[other] {
                    case .route(_, _, let target), .ruleSet(_, let target): target == spec.id
                    default: false
                    }
                }
                bundles.append([index] + dependents)
                placed.formUnion([index] + dependents)
            } else if !isDependent(edit.plan.operations[index], in: edit.plan) {
                bundles.append([index])
                placed.insert(index)
            }
        }
        return bundles
    }

    private static func newGroupIDs(in plan: EditPlan) -> Set<String> {
        Set(plan.operations.compactMap { if case .group(let spec) = $0 { spec.id } else { nil } })
    }

    private static func isDependent(_ operation: EditPlan.Operation, in plan: EditPlan) -> Bool {
        switch operation {
        case .route(_, _, let target), .ruleSet(_, let target): newGroupIDs(in: plan).contains(target)
        default: false
        }
    }

    private static func translate(_ operation: EditPlan.Operation, item: ChangeItem?, origin: ConfigDocument?, into document: ConfigDocument,
                                  renamed: [String: String], newGroupIDs: Set<String>) -> Translation {
        func target(_ id: String) -> Swift.Result<String, TranslationFailure> {
            if newGroupIDs.contains(id) { return .success(id) }
            guard let original = origin?.target(id: id)?.name ?? item?.targetName else { return .failure(.init(reason: String(localized: "找不到这项修改原来的出口。"))) }
            let name = renamed[original] ?? original
            guard let found = document.target(named: name) else { return .failure(.init(reason: String(localized: "出口“\(name)”不在新内容中。"))) }
            return .success(found.id)
        }
        switch operation {
        case let .route(matchType, match, targetID):
            switch target(targetID) {
            case .success(let id): return .operation(.route(matchType: matchType, match: match, targetId: id), note: nil)
            case .failure(let failure): return .fail(failure.reason)
            }
        case let .ruleSet(reference, targetID):
            switch target(targetID) {
            case .success(let id): return .operation(.ruleSet(reference, targetId: id), note: nil)
            case .failure(let failure): return .fail(failure.reason)
            }
        case let .removeRule(matchType, match):
            let prefix = "\(matchType),\(match),".lowercased()
            guard document.rules.contains(where: { $0.lowercased().hasPrefix(prefix) }) else { return .skip(String(localized: "新内容里已经没有这条规则。")) }
            return .operation(operation, note: nil)
        case let .removeRuleAt(_, rule):
            guard let index = document.rules.firstIndex(of: rule) else { return .skip(String(localized: "新内容里已经没有这条规则。")) }
            return .operation(.removeRuleAt(index: index, rule: rule), note: nil)
        case let .removeProvider(key):
            guard document.providers.contains(where: { $0.key == key }) else { return .skip(String(localized: "新内容里已经没有规则集 \(key)。")) }
            return .operation(operation, note: nil)
        case let .addMatch(targetID):
            guard !document.rules.contains(where: { RuleParts.parse($0)?.type == "MATCH" }) else { return .skip(String(localized: "新内容里已经有 MATCH 规则。")) }
            switch target(targetID) {
            case .success(let id): return .operation(.addMatch(targetId: id), note: nil)
            case .failure(let failure): return .fail(failure.reason)
            }
        case let .moveRule(_, rule, _, beforeRule):
            guard let from = document.rules.firstIndex(of: rule) else { return .skip(String(localized: "新内容里已经没有这条规则。")) }
            guard let before = document.rules.firstIndex(of: beforeRule) else { return .fail(String(localized: "新内容里已经没有 \(beforeRule) 这条规则。")) }
            guard from > before else { return .skip(String(localized: "新内容里它已经在 \(beforeRule) 之前。")) }
            return .operation(.moveRule(index: from, rule: rule, before: before, beforeRule: beforeRule), note: nil)
        case let .groupMembers(groupID, memberIDs):
            let group: String
            switch target(groupID) {
            case .success(let id): group = id
            case .failure(let failure): return .fail(failure.reason)
            }
            var members: [String] = []
            var missing: [String] = []
            for id in memberIDs {
                switch target(id) {
                case .success(let id): members.append(id)
                case .failure: missing.append(origin?.target(id: id)?.name ?? id)
                }
            }
            if members.isEmpty, !memberIDs.isEmpty { return .fail(String(localized: "策略组“\(item?.subject ?? "")”的成员都不在新内容中。")) }
            let note = missing.isEmpty ? nil : String(localized: "成员 \(missing.map { "“\($0)”" }.joined(separator: "、")) 不在新内容中，已略过。")
            return .operation(.groupMembers(targetId: group, members: members), note: note)
        case let .group(spec):
            var members: [String] = []
            var missing: [String] = []
            for id in spec.members {
                switch target(id) {
                case .success(let id): members.append(id)
                case .failure:
                    missing.append(origin?.target(id: id)?.name ?? id)
                }
            }
            if members.isEmpty, !spec.members.isEmpty, spec.regions.isEmpty, spec.excludeRegions.isEmpty {
                return .fail(String(localized: "新策略组“\(spec.name)”的成员都不在新内容中。"))
            }
            let group = EditPlan.NewGroup(id: spec.id, name: spec.name, type: spec.type, regions: spec.regions,
                                          members: members, excludeRegions: spec.excludeRegions)
            let note = missing.isEmpty ? nil : String(localized: "成员 \(missing.map { "“\($0)”" }.joined(separator: "、")) 不在新内容中，已略过。")
            return .operation(.group(group), note: note)
        }
    }

    private static func regions(for document: ConfigDocument, overrides: [String: Region]) -> [String: Region] {
        var result: [String: Region] = [:]
        for target in document.targets where target.kind != .builtin {
            result[target.name] = overrides[target.name] ?? Region.infer(from: target.name)
        }
        return result
    }
}
