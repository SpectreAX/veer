import Foundation
import Yams

/// One problem the health check (配置体检) can prove from the YAML alone.
public struct HealthFinding: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable {
        case shadowedRule, duplicateRule, missingTarget, missingRuleSet, missingMember, emptyGroup, unusedProvider, missingMatch, matchNotLast
    }

    /// `error`: Mihomo refuses to load the config. `warning`: rules that do nothing or a gap.
    /// `notice`: harmless clutter.
    public enum Severity: Int, Sendable, Comparable {
        case error, warning, notice
        public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }

    public var id: String { "\(kind.rawValue)-\(ruleIndex.map(String.init) ?? "")-\(subject)-\(reason)" }
    public let kind: Kind
    public let severity: Severity
    public let title: String
    /// The rule, group or rule set the problem is about, as written in the config.
    public let subject: String
    /// 0-based index into `rules` when the subject is a rule.
    public let ruleIndex: Int?
    public let reason: String
    /// Operations that fix it without changing where any connection goes; empty when no fix is safe.
    public let fix: [EditPlan.Operation]
    public let fixTitle: String?
    /// What the user can do when there is no safe fix.
    public let hint: String?
    /// A precise instruction for the AI when the fix needs a decision only the user can make (which
    /// exit, which rule set); it goes through the usual review. Nil when the AI cannot make this fix.
    public var aiInstruction: String? = nil
    /// The group whose members fix it, in the group editor.
    public var editsGroup: String? = nil
}

/// Scans a draft for problems that are certain from the YAML: rules an earlier rule always takes
/// over, exact duplicates, references to missing exits or rule sets, empty groups, unused rule
/// sets and a missing or misplaced MATCH. Runtime facts (DNS answers, node health, what a rule
/// set downloads) are never guessed.
///
/// Mihomo keeps matching after a hit when the hit's exit turns out to be PASS, or is a connection
/// over UDP to an exit without UDP. So an earlier rule only certainly takes over when its exit is
/// DIRECT / REJECT / REJECT-DROP, or the same exit as the later rule. Other exits are certain for
/// TCP only, and such findings carry no fix.
public enum ConfigHealthCheck {
    static let deciding: Set<String> = ["DIRECT", "REJECT", "REJECT-DROP"]
    static let domainTypes: Set<String> = ["DOMAIN", "DOMAIN-SUFFIX", "DOMAIN-KEYWORD"]
    static let cidrTypes: Set<String> = ["IP-CIDR", "IP-CIDR6"]

    public static func run(_ text: String) -> [HealthFinding] { run(text, exhaustive: false) }

    /// `exhaustive` compares every pair of rules and walks the groups again for every pair: the plain
    /// version the tests check the indexed one against.
    static func run(_ text: String, exhaustive: Bool) -> [HealthFinding] {
        guard let config = Config(text) else { return [] }
        var findings = referenceFindings(config)
        findings += groupFindings(config)
        findings += shadowFindings(config, exhaustive: exhaustive)
        findings += matchFindings(config)
        findings += unusedProviderFindings(config)
        return findings.enumerated().sorted { first, second in
            first.element.severity != second.element.severity ? first.element.severity < second.element.severity : first.offset < second.offset
        }.map(\.element)
    }

    /// What the checks read from the YAML.
    struct Config {
        let root: Node.Mapping
        let groups: [Node.Mapping]
        let names: Set<String>
        let groupMembers: [String: [String]]
        let proxyProviders: Set<String>
        let ruleProviders: [String]
        /// Indices match ConfigDocument.rules; lines that do not parse are nil, not renumbered.
        let lines: [String]
        let rules: [RuleParts?]
        let subRules: [String]
        let firstMatch: Int?

        init?(_ text: String) {
            guard let root = (try? compose(yaml: text))??.mapping else { return nil }
            self.root = root
            let proxies = root["proxies"]?.sequence?.compactMap(\.mapping) ?? []
            groups = (root["proxy-groups"]?.sequence?.compactMap(\.mapping) ?? []).filter { $0["name"]?.string != nil }
            var names = ConfigDocument.builtinPolicies
            for item in proxies + groups { if let name = item["name"]?.string { names.insert(name) } }
            self.names = names
            groupMembers = Dictionary(groups.map { ($0["name"]!.string!, Self.strings($0["proxies"])) }, uniquingKeysWith: { first, _ in first })
            proxyProviders = Set(root["proxy-providers"]?.mapping?.compactMap { $0.key.string } ?? [])
            ruleProviders = root["rule-providers"]?.mapping?.compactMap { $0.key.string } ?? []
            lines = root["rules"]?.sequence?.map { $0.string ?? "" } ?? []
            rules = lines.map(RuleParts.parse)
            subRules = (root["sub-rules"]?.mapping ?? [:]).flatMap { Self.strings($0.value) }
            firstMatch = rules.firstIndex { $0?.type == "MATCH" }
        }

        static func strings(_ node: Node?) -> [String] { node?.sequence?.compactMap(\.string) ?? [] }
    }

    /// References that do not exist: Mihomo refuses to load the config.
    static func referenceFindings(_ config: Config) -> [HealthFinding] {
        var findings: [HealthFinding] = []
        for (index, rule) in config.rules.enumerated() {
            guard let rule else { continue }
            let line = config.lines[index]
            if rule.type != "SUB-RULE", !config.names.contains(rule.target) {
                findings.append(HealthFinding(
                    kind: .missingTarget, severity: .error, title: String(localized: "规则指向不存在的出口"), subject: line, ruleIndex: index,
                    reason: String(localized: "配置里没有名为“\(rule.target)”的策略组或节点（名称区分大小写），Mihomo 会拒绝加载这个配置。"),
                    fix: [], fixTitle: nil, hint: String(localized: "把出口改成已有的策略组，或删除这条规则。"),
                    aiInstruction: "第 \(index + 1) 条规则 \(line) 的出口“\(rule.target)”在配置里不存在。"
                        + "请把这条规则改为指向一个合适的现有出口，匹配条件保持不变；如果看不出该用哪个出口，请先问我。",
                ))
            }
            for set in ruleSetReferences(rule) where !config.ruleProviders.contains(set) {
                findings.append(HealthFinding(
                    kind: .missingRuleSet, severity: .error, title: String(localized: "规则引用了不存在的规则集"), subject: line, ruleIndex: index,
                    reason: String(localized: "rule-providers 里没有“\(set)”，Mihomo 会拒绝加载这个配置。"),
                    fix: [], fixTitle: nil, hint: String(localized: "用 /ruleset 添加这个规则集，或删除这条规则。"),
                    aiInstruction: "第 \(index + 1) 条规则 \(line) 引用的规则集“\(set)”在 rule-providers 里不存在。"
                        + "请删除这条规则，并添加内容相同的公共规则集，指向原来的出口“\(rule.target)”；如果找不到对应的公共规则集，请先问我。",
                ))
            }
        }
        return findings
    }

    static func groupFindings(_ config: Config) -> [HealthFinding] {
        var findings: [HealthFinding] = []
        for group in config.groups {
            let name = group["name"]!.string!
            let members = Config.strings(group["proxies"]), uses = Config.strings(group["use"])
            for member in members where !config.names.contains(member) {
                findings.append(HealthFinding(
                    kind: .missingMember, severity: .error, title: String(localized: "策略组引用了不存在的成员"), subject: name, ruleIndex: nil,
                    reason: String(localized: "“\(name)”的 proxies 里有“\(member)”，但配置里没有这个节点或策略组，Mihomo 会拒绝加载这个配置。"),
                    fix: [], fixTitle: nil, hint: String(localized: "在“编辑成员”里移除它，或换成现有的出口。"), editsGroup: name,
                ))
            }
            for use in uses where !config.proxyProviders.contains(use) {
                findings.append(HealthFinding(
                    kind: .missingMember, severity: .error, title: String(localized: "策略组引用了不存在的节点订阅"), subject: name, ruleIndex: nil,
                    reason: String(localized: "“\(name)”的 use 里有“\(use)”，但 proxy-providers 里没有它，Mihomo 会拒绝加载这个配置。"),
                    fix: [], fixTitle: nil, hint: nil,
                ))
            }
            let includesAll = ["include-all", "include-all-proxies", "include-all-providers"].contains { group[$0]?.bool == true }
            if members.isEmpty && uses.isEmpty && !includesAll {
                findings.append(HealthFinding(
                    kind: .emptyGroup, severity: .error, title: String(localized: "策略组没有成员"), subject: name, ruleIndex: nil,
                    reason: String(localized: "“\(name)”没有 proxies、use，也没有 include-all，Mihomo 会拒绝加载这个配置。"),
                    fix: [], fixTitle: nil, hint: String(localized: "在“编辑成员”里为它添加节点或策略组。"), editsGroup: name,
                ))
            }
        }
        return findings
    }

    // MARK: Rules that can never decide anything

    /// Which earlier rule takes over a later one, by kind: the first exact duplicate; else the first
    /// rule that always decides; else the first that decides for TCP.
    struct Cover {
        var certain: Int?
        var tcpOnly: Int?
        var duplicate: Int?
    }

    /// Whether an earlier rule hitting with `exit` always ends matching for TCP: exits that exist and
    /// cannot lead to PASS.
    static func endsTCP(_ exit: String, in config: Config) -> Bool {
        guard config.names.contains(exit), exit != "PASS" else { return false }
        var seen = Set<String>(), queue = [exit]
        while let next = queue.popLast() {
            guard seen.insert(next).inserted else { continue }
            for member in config.groupMembers[next] ?? [] {
                if member == "PASS" { return false }
                queue.append(member)
            }
        }
        return true
    }

    static func shadowFindings(_ config: Config, exhaustive: Bool) -> [HealthFinding] {
        // One walk per exit: every rule pointing at an exit asks the same question.
        var endsTCPCache: [String: Bool] = [:]
        func endsTCP(_ exit: String) -> Bool {
            if exhaustive { return Self.endsTCP(exit, in: config) }
            if let known = endsTCPCache[exit] { return known }
            let answer = Self.endsTCP(exit, in: config)
            endsTCPCache[exit] = answer
            return answer
        }
        var findings: [HealthFinding] = []
        var earlierRules = CoverIndex()
        for index in config.rules.indices where config.firstMatch.map({ index < $0 }) ?? true {
            guard let later = config.rules[index] else { continue }
            defer { earlierRules.add(later, at: index) }
            let candidates = exhaustive ? Array(0 ..< index) : earlierRules.candidates(covering: later)
            let cover = cover(of: later, among: candidates, in: config, endsTCP: endsTCP)
            if let finding = shadowFinding(at: index, cover, in: config) { findings.append(finding) }
        }
        return findings
    }

    static func cover(of later: RuleParts, among candidates: [Int], in config: Config, endsTCP: (String) -> Bool) -> Cover {
        var cover = Cover()
        for candidate in candidates {
            guard let earlier = config.rules[candidate], covers(earlier, later) else { continue }
            if key(earlier) == key(later) && earlier.target == later.target {
                cover.duplicate = candidate
                break
            }
            if deciding.contains(earlier.target) || (earlier.target == later.target && config.names.contains(earlier.target)) {
                cover.certain = cover.certain ?? candidate
            } else if cover.tcpOnly == nil, endsTCP(earlier.target) {
                cover.tcpOnly = candidate
            }
        }
        return cover
    }

    static func shadowFinding(at index: Int, _ cover: Cover, in config: Config) -> HealthFinding? {
        let lines = config.lines, line = lines[index], target = config.rules[index]?.target
        let remove = [EditPlan.Operation.removeRuleAt(index: index, rule: line)]
        if let earlier = cover.duplicate {
            return HealthFinding(kind: .duplicateRule, severity: .notice, title: String(localized: "重复规则"), subject: line, ruleIndex: index,
                                 reason: String(localized: "与第 \(earlier + 1) 条完全相同，Mihomo 只会用到前一条。"),
                                 fix: remove, fixTitle: String(localized: "删除重复的这条"), hint: nil)
        }
        if let earlier = cover.certain, let exit = config.rules[earlier]?.target {
            let why = exit == target ? String(localized: "而且出口相同") : String(localized: "而且它的出口 \(exit) 一定会接住连接")
            return HealthFinding(kind: .shadowedRule, severity: .warning, title: String(localized: "规则永远不会命中"), subject: line, ruleIndex: index,
                                 reason: String(localized: "第 \(earlier + 1) 条 \(lines[earlier]) 已经覆盖它，\(why)。删除它不会改变任何连接的去向。"),
                                 fix: remove, fixTitle: String(localized: "删除这条规则"), hint: nil)
        }
        guard let earlier = cover.tcpOnly, let exit = config.rules[earlier]?.target else { return nil }
        return HealthFinding(
            kind: .shadowedRule, severity: .warning, title: String(localized: "TCP 连接永远不会命中这条规则"), subject: line, ruleIndex: index,
            reason: String(localized: "第 \(earlier + 1) 条 \(lines[earlier]) 已经覆盖它，连接会先走“\(exit)”。只有 UDP 连接在“\(exit)”当前的出口不支持 UDP 时，才会继续往下匹配到这条。"),
            fix: [.moveRule(index: index, rule: line, before: earlier, beforeRule: lines[earlier])],
            fixTitle: String(localized: "移到第 \(earlier + 1) 条之前"),
            hint: String(localized: "移动后它会先于第 \(earlier + 1) 条生效；如果它本来就不需要，也可以告诉 AI 删除。"),
        )
    }

    static func matchFindings(_ config: Config) -> [HealthFinding] {
        let lines = config.lines
        guard let match = config.firstMatch, let matchExit = config.rules[match]?.target else {
            guard !lines.isEmpty else { return [] }
            return [HealthFinding(kind: .missingMatch, severity: .warning, title: String(localized: "没有 MATCH 兜底规则"), subject: "rules", ruleIndex: nil,
                                  reason: String(localized: "没有命中任何规则的连接会直连（DIRECT）。"),
                                  fix: [], fixTitle: nil, hint: String(localized: "选一个出口，在最后加一条 MATCH 兜底规则。"))]
        }
        let after = Array(config.rules.indices.dropFirst(match + 1))
        guard !after.isEmpty else { return [] }
        // Dead for every connection when MATCH always decides or the rule has the same exit.
        let dead = after.filter { deciding.contains(matchExit) || (config.rules[$0]?.target == matchExit && config.names.contains(matchExit)) }
        let tcpNote = dead.count == after.count ? "" : String(
            localized: "其中 \(after.count - dead.count) 条只对 TCP 确定：UDP 连接在“\(matchExit)”当前的出口不支持 UDP 时，仍会继续往下匹配。",
        )
        // Rules that can still match (UDP only) move in front of MATCH; certainly dead ones go.
        let live = after.filter { !dead.contains($0) }
        let span = after.count == 1 ? "\(match + 2)" : "\(match + 2)–\(lines.count)"
        let fixes: [EditPlan.Operation] = dead.map { .removeRuleAt(index: $0, rule: lines[$0]) }
            + live.map { .moveRule(index: $0, rule: lines[$0], before: match, beforeRule: lines[match]) }
        return [HealthFinding(
            kind: .matchNotLast, severity: .warning, title: String(localized: "MATCH 后面还有规则"), subject: lines[match], ruleIndex: match,
            reason: String(localized: "MATCH 会接住所有走到它的连接，后面的 \(after.count) 条规则（第 \(span) 条）永远不会命中。\(tcpNote)"),
            fix: fixes,
            fixTitle: matchFixTitle(dead: dead.count, live: live.count, after: after.count), hint: nil,
        )]
    }

    static func matchFixTitle(dead: Int, live: Int, after: Int) -> String {
        if live == 0, dead == after { return String(localized: "删除后面 \(dead) 条规则") }
        switch (dead == 0, live == 0) {
        case (false, true): return String(localized: "删除一定不会命中的 \(dead) 条")
        case (true, false): return String(localized: "把后面 \(live) 条移到 MATCH 之前")
        default: return String(localized: "删除 \(dead) 条、把 \(live) 条移到 MATCH 之前")
        }
    }

    /// Rule sets nothing uses. Any other mention of the name (DNS policy, TUN route sets…) counts as
    /// a use, so this never flags a set that is used outside `rules`.
    static func unusedProviderFindings(_ config: Config) -> [HealthFinding] {
        var used = Set(config.rules.compactMap { $0 }.flatMap(ruleSetReferences))
        used.formUnion(config.subRules.compactMap(RuleParts.parse).flatMap(ruleSetReferences))
        let elsewhere = scalars(in: config.root, skipping: ["rule-providers", "rules", "sub-rules"])
        return config.ruleProviders.filter { key in !used.contains(key) && !elsewhere.contains { $0.contains(key) } }.map { key in
            HealthFinding(kind: .unusedProvider, severity: .notice, title: String(localized: "规则集没有被使用"), subject: key, ruleIndex: nil,
                          reason: String(localized: "没有规则（包括逻辑规则和 sub-rules）或其他设置引用“\(key)”，删除它不会改变任何连接的去向。"),
                          fix: [.removeProvider(key: key)], fixTitle: String(localized: "删除这个规则集"), hint: nil)
        }
    }

    /// Earlier rules by what could let them cover a later one, so each rule is compared with those
    /// only instead of every rule before it. `covers` still decides; this only narrows the pairs, and
    /// gives every rule `covers` can accept (see `candidates`).
    struct CoverIndex {
        /// By `matcher`: identical matchers cover whatever their type.
        private var byMatcher: [String: [Int]] = [:]
        /// DOMAIN-SUFFIX rules by lowercased payload.
        private var suffixes: [String: [Int]] = [:]
        private var keywords: [Int] = []
        private var cidrs: [Int] = []

        mutating func add(_ rule: RuleParts, at index: Int) {
            byMatcher[matcher(rule), default: []].append(index)
            switch rule.type {
            case "DOMAIN-SUFFIX": if let payload = rule.payload?.lowercased() { suffixes[payload, default: []].append(index) }
            case "DOMAIN-KEYWORD": keywords.append(index)
            case _ where cidrTypes.contains(rule.type): cidrs.append(index)
            default: break
            }
        }

        /// Indices, in order, of the earlier rules that may cover `later`. Besides an identical matcher,
        /// `covers` accepts only a domain rule under a domain rule (a suffix equal to the domain or to
        /// what follows one of its dots, or any keyword) and a CIDR under a CIDR.
        func candidates(covering later: RuleParts) -> [Int] {
            guard later.type != "MATCH" else { return [] }
            var found = byMatcher[matcher(later)] ?? []
            if domainTypes.contains(later.type), let domain = later.payload?.lowercased() {
                found += suffixes[domain] ?? []
                for dot in domain.indices where domain[dot] == "." {
                    found += suffixes[String(domain[domain.index(after: dot)...])] ?? []
                }
                found += keywords
            } else if cidrTypes.contains(later.type) {
                found += cidrs
            }
            return Array(Set(found)).sorted()
        }
    }

    /// Rule-set names a rule reads, including inside logical rules (`AND,((RULE-SET,x),…)`).
    static func ruleSetReferences(_ rule: RuleParts) -> [String] {
        if rule.type == "RULE-SET" { return rule.payload.map { [$0] } ?? [] }
        guard let payload = rule.payload, payload.contains("(") else { return [] }
        let regex = try! NSRegularExpression(pattern: #"(?i)RULE-SET\s*,\s*([^,()]+?)\s*(?:[,)])"#)
        return regex.matches(in: payload, range: NSRange(payload.startIndex..., in: payload)).compactMap {
            Range($0.range(at: 1), in: payload).map { String(payload[$0]) }
        }
    }

    /// Type and payload; domains ignore case.
    static func matcher(_ rule: RuleParts) -> String {
        let payload = domainTypes.contains(rule.type) ? rule.payload?.lowercased() : rule.payload
        return "\(rule.type),\(payload ?? "")"
    }

    /// What makes two rules the same apart from their exit: matcher and flags.
    static func key(_ rule: RuleParts) -> String {
        ([matcher(rule)] + rule.flags.map { $0.lowercased() }).joined(separator: ",")
    }

    /// Whether `earlier` matches every connection `later` matches. Only decided for identical
    /// matchers, domain rules and CIDRs; anything else is never assumed to cover.
    static func covers(_ earlier: RuleParts, _ later: RuleParts) -> Bool {
        guard later.type != "MATCH", earlier.type != "MATCH" else { return false }
        // Options other than no-resolve change what a rule looks at (src…): they must agree.
        let earlierFlags = Set(earlier.flags.map { $0.lowercased() }), laterFlags = Set(later.flags.map { $0.lowercased() })
        guard earlierFlags.subtracting(["no-resolve"]) == laterFlags.subtracting(["no-resolve"]),
              !earlierFlags.contains("no-resolve") || laterFlags.contains("no-resolve") else { return false }
        if matcher(earlier) == matcher(later) { return true }
        guard let a = earlier.payload?.lowercased(), let b = later.payload?.lowercased() else { return false }
        if domainTypes.contains(earlier.type) && domainTypes.contains(later.type) {
            guard isPlainDomain(a), isPlainDomain(b) else { return false }
            switch (earlier.type, later.type) {
            case ("DOMAIN-SUFFIX", "DOMAIN"), ("DOMAIN-SUFFIX", "DOMAIN-SUFFIX"): return b == a || b.hasSuffix("." + a)
            // Every domain a suffix or exact rule matches contains its payload, so a keyword inside it matches too.
            case ("DOMAIN-KEYWORD", _): return b.contains(a)
            default: return false
            }
        }
        if cidrTypes.contains(earlier.type) && cidrTypes.contains(later.type) {
            guard let outer = IPAddress.network(a), let inner = IPAddress.network(b) else { return false }
            return outer.address.bytes.count == inner.address.bytes.count && outer.prefix <= inner.prefix && outer.contains(inner.address)
        }
        return false
    }

    static func isPlainDomain(_ value: String) -> Bool {
        value.matches(#"^[a-z0-9-]+(?:\.[a-z0-9-]+)*$"#)
    }

    /// Every scalar (keys and values) outside the skipped top-level keys.
    static func scalars(in root: Node.Mapping, skipping: Set<String>) -> [String] {
        var out: [String] = []
        func walk(_ node: Node) {
            switch node {
            case .scalar(let scalar): out.append(scalar.string)
            case .sequence(let sequence): sequence.forEach(walk)
            case .mapping(let mapping): for (key, value) in mapping { walk(key); walk(value) }
            case .alias: break
            }
        }
        for (key, value) in root where !skipping.contains(key.string ?? "") { walk(key); walk(value) }
        return out
    }
}
