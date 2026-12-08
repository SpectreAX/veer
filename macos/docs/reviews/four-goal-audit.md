# Four-goal audit: speed, deletion, property tests, invariants

Date: 2026-12-04. Code: `origin/main` at `e879aa1` (PR #48), read in a separate worktree. No product
code changed. Raw evidence: `.codex/local/audit-20261204/` (git-ignored; index at the end).

The four goals were taken as directions, not literal targets: "100x faster", "delete half the
codebase", "every fixed bug as a property test", "prove every implicit invariant". This report puts
measured numbers on each so concrete targets can be picked.

**Machine and method.** Apple M4 (10 cores), 16 GB, macOS 27.3, Xcode 27.2, Swift 6.4.2, SDK
MacOSX27.2. Every timing is a median of at least 3 runs unless it says otherwise. App measurements
ran in an isolated copy under `~/Library/Caches` with its own bundle ID
(`com.yamax.veer.probe.audit`), a guard string compiled in, the built-in sample store, no core and no
proxy. Core measurements ran the bundled Mihomo v1.19.34 from the test rig of `ProfileSwitchTests`
(own temp folder, free loopback ports, a system-proxy stub that throws, TUN off, `dns.enable: false`).
The installed `dist/Veer.app`, the user's data folder, the system proxy, TUN, DNS and routes were not
touched.

## Executive summary

| Goal | Measured reality | Realistic target |
|---|---|---|
| 100x faster | Launch to window takes **411 ms** warm and every page switch one **65–140 ms** frame. The other waits a user can feel are large-profile work: importing or updating 10,000 YAML nodes blocks the main thread for **748 ms**, starting a 5,000-node profile takes **601 ms** and switching to it **835 ms**. For the developer, a one-line edit in `VeerCore` costs **11.7 s** to rebuild and `verify.sh` takes **~40 s**. | 100x is meaningful only for the main-thread import freeze (move it off the main actor: 748 ms → under one frame) and for the health check (695 ms at 1,000 nodes, quadratic). Page switches can reach one frame (6–8x). Elsewhere aim for 2–5x: the core's own startup dominates start and switch, and builds are bounded by the Swift compiler. |
| Delete half | Sources are **36,953 lines** (tests 13,194). Code with no production caller: **~580 lines** (1.6%). Duplicate logic worth merging: **~220 lines**. Test scaffolding that ships in the app: **~1,400 lines** (moves out of the binary, not out of the repo). | Half is not reachable without removing features. Safe with proof: ~0.7k lines (1.9%). With product decisions (features listed in 2.5): up to ~6.5k more. |
| Bugs → property tests | **47 distinct fixed bugs** (53 fix commits, 47 merged PRs, PLAN and HANDOFF notes). 38 have an example test; **none** has a property test. **24 fit a property test**, 6 need a state-machine model, 10 are layout/focus/accessibility checks, 4 have no useful automated check. | A ~70-line in-repo generator harness (3.2) and 10 properties cover the 24. This audit wrote and ran 14 throwaway properties. |
| Invariants | 13 invariants checked by property runs (up to 50,000 cases each), 2 by reading, 2 state machines sketched for a model. **4 counterexamples**, 1 of them a real routing bug. | Property tests for pure invariants; one TLA+ model for profile switching and system-proxy restore; runtime assertions for epoch tickets. |

**Counterexamples found (reported, not fixed):**

1. **Replay reorders rules from one proposal and silently changes routing** (`EditReplay`). Major.
   Repro in 4.3.1.
2. **`readableUnicode` rewrites a plain YAML scalar that contains a literal `\U0001F600`**, changing a
   node's name (`ConfigImporter`). Low.
3. **"North Korea" is South Korea to the AI's region grouping and North Korea to the map**
   (`Region.infer` vs `NodeLocator.locate`); with two places in one name the two pick different
   ones (2,005 distinct names in 30,000). Low.
4. **Plain-text attachments keep server hosts** (a subscription panel's host, an HTTP proxy's host
   after its password is removed). This matches SPEC ("hides keys, share links and links with
   tokens") but not REQUIREMENTS ("server addresses ... never sent"). Needs a product decision.

Also found: `AIProviders.migrateLegacy` is never called in production (either dead or a missing
migration), and about 20 test call sites in 10 files link the GEO files from the real
`~/Library/Application Support/Veer/core` when `VEER_GEODATA` is unset (4.4).

## 1. Performance

### 1.1 What users wait on

Isolated app probe (sample store with 12 groups and 2,400 members unless noted, 1080×720 window, dark,
60 Hz display, window kept in the background). "Response" is the time from the change to the first
new frame; every page switch produced exactly one long frame of 50–133 ms.

| Measure | Median | Runs |
|---|---|---|
| Launch to `applicationDidFinishLaunching` (warm) | 300 ms | 9 |
| Launch to window visible (warm) | **411 ms** | 9 |
| Launch to window visible, first launch after the build | 1,348 ms | 1 |
| Memory after launch, 2,400 members / 12 members | 56 MB / 55 MB | 5 / 3 |
| Memory after visiting every page 3 times | 96 MB | 2 |
| CPU while idle 10 s (probe's own frame clock running) | 0.10 s | 8 |

| Page | First open | Later opens | Back to Overview |
|---|---|---|---|
| Proxies | 125 ms | 114 ms | 108 ms |
| Connections | 81 ms | 74 ms | 90 ms |
| Tools | 90 ms | 81 ms | 101 ms |
| Requests | 74 ms | 65 ms | 100 ms |
| DNS | 90 ms | 81 ms | 102 ms |
| Route test | 82 ms | 81 ms | 101 ms |
| Logs | 99 ms | 98 ms | 99 ms |
| Agent | 140 ms | 115 ms | 118 ms |

(n = 2 first opens, 4 later opens, 6 returns per page.) The probe store skips the real app's start-up
work (loading profiles from disk, Keychain, restoring the last state), so real launch is at least this
long; it was not measured on real data.

Core and import work (bundled Mihomo, synthetic loopback nodes; medians of 3 or 5):

| Action | 8 nodes | 1,000 | 2,000 | 5,000 | 10,000 |
|---|---|---|---|---|---|
| Start core until groups show | 52 ms | — | 276 ms | 601 ms | — |
| Stop core | 26 ms | — | 26 ms | 26 ms | — |
| Switch to this profile while running | 19 ms | — | 347 ms | 835 ms | — |
| Switch back to an 8-node profile | 12 ms | — | 14 ms | 17 ms | — |
| Test-process memory while running (rig, 3 rounds) | 15–18 MB | — | 41–54 MB | 89–114 MB | — |
| Import a subscription (YAML, loopback server) | — | 89 ms | — | 397 ms | 791 ms |
| … longest main-thread block during it | — | **83 ms** | — | **373 ms** | **748 ms** |
| Update that subscription | — | 109 ms | — | 420 ms | 809 ms |
| Import share links (base64) | — | 233 ms | — | refused | refused |
| … longest main-thread block | — | **227 ms** | — | 206 ms | 491 ms |

Share-link imports above 2,500 nodes are refused by design ("节点超过 2500 个"); the 5,000 and 10,000
rows still parse every link on the main thread before refusing.

Pure functions, 1,000 nodes / 12 groups / 600 rules (medians of 5):

| Function | Time | Notes |
|---|---|---|
| `ShareLinkParser.parse` | 17.9 ms | 90 ms at 5,000, 185 ms at 10,000: linear |
| `ConfigImporter.normalize` (links) | 158.6 ms | 9x the parse: YAML writing dominates |
| `ConfigImporter.normalize` (YAML) | 77.8 ms | |
| `ConfigDocument.parse` | 57.4 ms | |
| `ProfileAnalysis.analyze` | 59.2 ms | |
| `ConfigHealthCheck.run` | **695.4 ms** | runs detached; quadratic in rules |
| `RoutingLayer.apply` (10 excluded nodes) | 92.5 ms | 0 ms with nothing excluded |
| `RuntimeConfig.build` (fast path) | 18.4 ms | |
| `RuntimeConfig.buildByParsing` | 84.6 ms | 4.6x the fast path, same result (4.2) |
| `NodeLocator.locate` × 1,000 names | 1.1 ms | already fixed in PR #43–#45 |
| `MihomoValidator` (`mihomo -t`) | 117.4 ms | one process launch per check |

### 1.2 What developers wait on

| Check | Time | Runs |
|---|---|---|
| `swift package resolve` | 6.2 s | 1 |
| Clean debug build | 19.3 s | 3 (24.3, 18.2, 19.3) |
| No-op build | 0.96 s | 3 |
| Edit one file, rebuild: `VeerCore/ShareLinkParser.swift` | **11.7 s** | 3 |
| … `VeerProxy/RuntimeConfig.swift` | 7.5 s | 3 |
| … `VeerUI/Tokens.swift` | 8.3 s | 3 |
| … `VeerApp/ProxiesView.swift` | 8.4 s | 3 |
| Build tests after a change | 20.2 s | 1 |
| Run `VeerCoreTests` (382 cases) | 13.0 s | 3 |
| Run `VeerProxyTests` (155) | 1.4 s | 3 |
| Run `VeerUITests` (41) | 9.1 s | 3 |
| Run `VeerAppTests` (126) | 16.4 s | 3 |
| Run all tests (704 cases) | 37.7 s | 3 |
| `verify.sh --lint-only` (warm) | 0.25 s | 3 |
| `verify.sh` (warm, nothing changed) | 41.3 s, 39.6 s | 2 |
| Tests with coverage | 69.9 s | 1 |
| Clean release build | 73.0 s | 1 |
| Release rebuild after touching `ProxiesView.swift` | 25.8 s | 1 |
| `build-app.sh` after a release build | 6.0 s | 1 |

The test time is concentrated: 8 tests that drive a real core or wait on timers take 3.4–8.5 s each
(`fullPermissionDirectSwitchCanBeUndoneAndRedone` 8.5 s; `theCountFollowsTheWidthDownAndBackUp` 8.1 s,
which is all of `VeerUITests` although its own sleeps total 0.5 s; cause NOT VERIFIED).

### 1.3 Slow paths, ranked, with plausible speed-ups

| # | Slow path | Cost now | Fix | Expected | Why |
|---|---|---|---|---|---|
| 1 | Import and update parse on the main actor (`ProxyStoreProfiles.importFromText` → `ConfigImporter.normalize` in a main-actor `Task`) | 83–748 ms frozen UI | Run normalize, analyze and save in `Task.detached`, publish on the main actor | freeze → < 16 ms (**~50x**) | The work is pure `VeerCore` on value types; only the final assignment needs the main actor. |
| 2 | Every page switch, even to a nearly empty page, takes one 65–140 ms frame | ~100 ms per switch | Profile one switch in Instruments (SwiftUI + Time Profiler); suspects: the toolbar rebuilding its groups and the detail column's transition | to one frame (6–8x) | Requests, a small page, costs 65 ms and returning to Overview ~100 ms every time, so the cost is shared, not the page's content. Cause NOT VERIFIED. |
| 3 | `ConfigHealthCheck.run` | 695 ms / 1,000 nodes, 600 rules | Memoize `endsTCP(exit)` per exit; bucket rules by matcher kind before the O(rules²) cover check | 10–50x (estimate) | `endsTCP` walks the group graph again for every covering pair; most pairs cannot cover each other. |
| 4 | Start and switch with thousands of nodes | 601 / 835 ms at 5,000 | Most is Mihomo loading and the first `/proxies` fetch; measure the split before changing anything | 1.5–2x at most | The core's own startup is outside Veer. |
| 5 | `ConfigImporter.normalize` for links writes YAML node by node | 159 ms / 1,000 | Build the document once and dump it once | ~2x | 9x slower than parsing the same links. |
| 6 | `RuntimeConfig.buildByParsing` | 85 ms vs 18 ms fast path | Keep the fast path for more profiles (it fell back on 661 of 1,500 generated ones) | 4x on those | The two paths give the same result (4.2). |
| 7 | `mihomo -t` per check | 117 ms | Reuse a result for unchanged text where it is not already reused (not checked) | small | Process launch cost. |
| 8 | One-file edit in `VeerCore` rebuilds 11.7 s | 11.7 s | Split `VeerCore` (12.7k lines, 52 files) so the Agent's prompt and parser code stop recompiling with the importer; keep `-Onone` | 1.5–2x | Every file that imports `VeerCore` recompiles. |
| 9 | `verify.sh` 40 s | 40 s | Run the 8 slow real-core tests under a tag (`VEER_SLOW=1`), keep a smoke set | up to ~2x (NOT VERIFIED: tests run in parallel) | 8 tests take 3.4–8.5 s each and set the critical path of their targets. |

**Where 100x is meaningful:** only #1 (a freeze becomes invisible) and probably #3. #2 can reach 6–8x. Start and switch are bounded
by Mihomo and builds by `swiftc`; 2x there is a good result.

## 2. What could be deleted

Line counts are physical lines including comments. "Callers" were checked by whole-word search over
`Sources` and `Tests` (periphery is not installed and was not installed), then confirmed by reading,
and cross-checked against the coverage run (`Veer.json`: VeerCore 86.7% of lines, VeerProxy 80.9%,
VeerUI 50.0%, VeerApp 13.9%).

### 2.1 Safe with proof: no production caller

| Code | Lines | Evidence | Note |
|---|---|---|---|
| `VeerApp/Agent/VisualChanges.swift` (`VisualChangesView`) + `VeerCore/ConfigDiff.swift` | 177 + 73 | `VisualChangesView` has no caller; `ConfigDiff` is used only by it and 2 test files | delete the 2 tests too |
| `VeerUI/ColumnFit.swift` | 30 | no caller; 1 test | the bug #27 fix moved into `ConnectionsTable` |
| `RecentConnections` enum (`VeerCore/RecentConnections.swift:104`) | 43 | no caller; 1 test | the rest of the file is used |
| `MapDots` (`VeerProxy/MapCountry.swift:29`) | 32 | no caller; 1 test | |
| `ChartPalette` (`VeerUI/Tokens.swift:129`) | 22 | no caller; 1 test | |
| `ComingLaterView` (`MainView.swift:539`) | 9 | no caller | |
| `ProxyStore.setAppRule` | 11 | no caller | |
| `MihomoController.supportsRuleUpdate`, `trafficTotals` | 16 | tests only | |
| `GeoDataStore.approximateSize`, `Storage.deleteAll`, `Session.hasUnexportedChanges`, `ProfileAnalysis.percentLabel`, `ProxyStore.delayState`, `NodeMapView.cardInsideWidth`, `PanelSplitMetrics`, `OverviewView.stacksPairs`, 3 unused tokens (`surfaceSunken`, `inspectorWidth`, `compactBreakpoint`) | ~45 | no caller or tests only | |
| `AIProviders.migrateLegacy` | 8 (+ `legacyReasoningModel`) | never called in production; 1 test | decide: delete, or call it (4.4) |
| **Total** | **~580** | | 1.6% of Sources |

Kept on purpose: `NodeLocator.locateOneByOne` and `allPlaces` are test oracles (move them to the test
target). Many other "unreferenced" names are AppKit delegate or SwiftUI protocol requirements and are
not dead.

### 2.2 Duplicated logic

| Duplicate | Lines | Merge |
|---|---|---|
| Two DNS clients: `DNSLookup.swift` (`DNSMessage.query/parse`, `DNSResolver.lookup`) and `DNSWire.swift` (`DNSWire.query/parse`, `DNSClient`) | ~120 removable of 830 | `DomainCheck` and `RouteTestView` move to `DNSClient`; keep `DNSResolver.udp/system`, which `DNSWire` already calls |
| Two place detectors: `Region.infer` (AI groups) and `NodeLocator.locate` (map, tiles) | ~100 | one locator, so the AI and the map agree (they do not today, 4.3.3) |
| Two runtime-config builders (`buildKeepingSections`, `buildByParsing`) | 0 | keep both: the fast path is 4.6x faster and the property run shows they agree |

### 2.3 AppKit bridges

None can go at the macOS 14 minimum. Each states a limit that still holds:
`ConnectionsTable` (512 lines; SwiftUI `Table` remeasures hosted cells on every divider step),
`Composer` (633; no paste hook for ⌘V in a SwiftUI text view, `disabled` does not reach AppKit),
`AgentWindow` (203; `defaultWindowPlacement` needs macOS 15, Always on Top, kept out of tabs and
restoration), `SidebarAnimator` (209), `LazyPullDown` (138), `StraySidebarItems` (55). Raising the
minimum to macOS 15 would let part of `AgentWindow` go (~60 lines).

### 2.4 Scaffolding shipped in the app

| Code | Lines | Note |
|---|---|---|
| `SnapshotRunner.swift`, `SidebarSnapshotScenes.swift`, snapshot hooks in `VeerApp.swift` | ~1,330 | needed by `scripts/snapshots.sh`; moving it out of the shipping binary needs a library/executable split of `VeerApp` |
| `VeerCore/SampleConfig.swift` | 73 | used only by 19 test files; move to tests |

### 2.5 Features, for the user's judgement (not recommendations)

Line counts are the feature's own files (views + logic). DNS tools 1,264; app routing 1,267; GeoIP /
GeoSite data 865; node map 834; web search for the Agent 538; route test 520; suggestions 370; backup
274; hot keys 237; onboarding 176; `RuleSetCounter` (148, built and tested but never wired into the
app). Comments are ~10% of Sources (3,748 lines); halving them would save ~1.9k lines and is not
suggested.

### 2.6 Realistic total

| | Lines | Share of Sources |
|---|---|---|
| Safe with proof (2.1 + DNS merge) | ~700 | 1.9% |
| Out of the binary, not the repo (2.4) | ~1,400 | 3.8% |
| Needs a decision (place-detector merge, `RuleSetCounter`, `migrateLegacy`, features in 2.5) | up to ~6,500 | up to 18% |

## 3. Every fixed bug, and whether it can become a property test

Sources: 53 fix commits on `main` touching `macos/` (`fix-commits.txt`, `fix-commit-bodies.txt`), the 47
merged PRs (`merged-prs.json`), and the fix entries in `docs/PLAN.md` and `.codex/HANDOFF.md`
(2026-11-20 to 2026-11-29). A commit that fixed several things is split into its bugs. Pure layout
polish with no wrong behavior (title offsets, paddings) is grouped in one row.

"Test" is what exists today on `origin/main` (`e879aa1`): **ex** = example-based test, **src** = a
test that scans source text, **—** = none found. "Fit" is the best kind of check:
**P** property test on pure logic, **P\*** property test that also needs the bundled Mihomo or a
fake core, **M** state-machine model check, **S** snapshot or frame probe, **A** accessibility or
focus check, **L** lint or source-scan rule.

| # | What broke (one line) | Module | Test | Fit |
|---|---|---|---|---|
| 1 | Share links lost fields (httpupgrade dialled as TCP, `+` in query, `insecure`/`peer`/`fp`/`alpn` aliases, Hysteria v1 rate, v2ray-plugin TLS), so imported nodes did not connect (PR #42) | VeerCore `ShareLinkParser` | ex (`ShareLinkFixTests`, 189 lines) | **P\*** |
| 2 | `udp: yes`/`on` under boolean node keys stayed strings and `mihomo -t` rejected the profile (PR #42) | VeerCore `ConfigImporter` | ex (`yesAndNoUnderBooleanKeysBecomeBooleans`) | **P\*** |
| 3 | Base64-wrapped full YAML was read as links (PR #42) | VeerCore `ConfigImporter` | ex | **P** |
| 4 | DoH/DoT servers named by host had no bootstrap `default-nameserver`; `dns.ipv6` ignored Veer's IPv6 setting (PR #42) | VeerProxy `RuntimeConfig` | ex (`aProfilesDNSIPv6FollowsTheIPv6Setting`) | **P** (both build paths) |
| 5 | Panels served a non-Mihomo format because the User-Agent did not name Clash/mihomo (PR #42) | VeerCore `Storage` | — | none (a constant) |
| 6 | A subscription that came back empty left a group with no members; the core failed at launch (`d19cf01`) | VeerCore `ConfigGroupValidation`, `ConfigImporter`; VeerProxy `RuntimeConfig` | ex (`EmptyGroupTests`, `InvalidProfileTests`, `EmptyGroupRuntimeTests`) | **P** |
| 7 | Excluding nodes could empty a group; it must get `DIRECT` and a warning (SPEC 2.2) | VeerProxy `RoutingLayer` | ex | **P** |
| 8 | Signed builds still kept links and keys in `secrets.json` instead of the Keychain (`24e4e46`) | VeerCore `KeychainKeyStore`, `Storage` | ex (`KeychainKeyStoreTests`) | **P** (migration over any failure pattern, fake keychain) |
| 9 | Lists from the AI or a config with repeated names collided in SwiftUI `ForEach` (`cd4ac25`) | VeerCore `Models.uniqued`; views | ex (`UniquedTests`) | **P** (+ L for `ForEach(id: \.self)`) |
| 10 | Stopping the core forgot the system-proxy choice; next start left it off while the status said Running (`c134832`) | VeerApp `ProxyStore` | ex (`SystemProxyStateTests`) | **M** |
| 11 | A stop during a system-proxy turn-on skipped its restore; the Mac's proxy pointed at a dead core (`c134832`) | VeerProxy `SerialWork`, `SystemProxy` | ex | **M** |
| 12 | A failed start left the system proxy pointing at the dead core (`af3dd4d`) | VeerApp `ProxyStore` | ex | **M** |
| 13 | Approving the TUN helper changed nothing until TUN was toggled again (`af3dd4d`) | VeerApp `ProxyStore`, VeerProxy `HelperClient` | — | **M** |
| 14 | Restoring an empty bypass list deleted it instead (`bf7b6b8`) | VeerProxy `SystemProxy` | ex | **P** (restore ∘ snapshot = id) |
| 15 | No speed read "0 bytes/s"; speeds said "字节/s" in English (`bf7b6b8`, `e8841d8`) | VeerApp `Formatting` | ex | **P** |
| 16 | The language setting was read after it changed (`bf7b6b8`) | VeerApp | — | none |
| 17 | "ChatGPT → fastest US node" switched the wrong group: ids count from 0, labels from 1 (`c3cc2e6`) | VeerCore `RuntimeAction`, `Anonymizer` | ex (`groupsAreNamedByTheLabelsTheRulesShow`) | **P** (label ↔ name round trip) |
| 18 | "Fastest node" could pick `DIRECT` or a nested group (`e8841d8`) | VeerApp `AgentStore` | ex | **P** |
| 19 | Node-switch requests stopped at a local out-of-scope check before the AI (`e8841d8`) | VeerCore `LocalIntentParser` | ex | eval set, not P |
| 20 | Rewritten YAML showed flag emoji as `\U0001F1ED` escapes (`94549ab`) | VeerCore `ConfigImporter.readableUnicode` | ex (`flagEmojiStayReadable…`) | **P** — this audit found a counterexample, see 4.3.2 |
| 21 | The AI routed unnamed services into a dedicated group (媒体解锁) (`fbe43ae`) | VeerCore `GroupPurpose`, `ExecutionMode` | ex (`GroupPurposeTests`) | **P** ("never auto-applied in any mode") |
| 22 | Crash: switching between two `.searchable` pages inserted a duplicate toolbar item (`0da55e0`) | VeerApp | src (`ToolbarSearchTests`) + L | L, stress driver |
| 23 | Crash: toggling `.inspector` during its collapse ("no common ancestor") (`ea76efc`) | VeerApp | src + L | L, stress driver |
| 24 | Proxies search took focus away when nothing matched (`35167d6`) | VeerApp `ProxiesView` | — | **A** |
| 25 | Clear Search by pointer dropped later typing (HANDOFF 11-21) | VeerApp `ToolbarSearch` | ex | **A** |
| 26 | Toolbar overflow threw the capsule 44 pt; full-screen toolbar covered controls; sidebar 144 instead of 200 pt (`4de7e54`, `1fbc9d9`) | VeerApp `MainView` | src | **S** |
| 27 | Tables kept columns past the edge (`47e6c77`) | VeerUI `ColumnFit` | ex (`ColumnFitTests`) | **P** — but `ColumnFit` now has no caller (section 2) |
| 28 | Profile cards ran off a narrow window; add button looked like a card (`b20792d`, `2726560`) | VeerApp `ProfilesView` | — | **S** |
| 29 | Accent labels and small delay text under 3:1 contrast (`6161d9c`) | VeerUI `Tokens` | ex (`AccentContrastTests`) | exhaustive already |
| 30 | SwiftUI's hidden Help-menu "Hide Sidebar ⌥⌘S" collapsed the split view without the animator (`ab99c5e`) | VeerApp `StraySidebarItems` | ex | none (system quirk) |
| 31 | Agent panel motion: page jumped, layouts flew apart, picture ghosts, columns vanished (`11e950e`…`05bd176`, 10 commits) | VeerUI motion, VeerApp `MainView`, `ConnectionsTable` | ex (`PanelResizeTests`, `PanelSplitTests`, `NodeMapLayoutTests`) | **P** for pure layout functions, **S** for the rest |
| 32 | A responsive grid changed column count twice on a reversed motion (`4b9c7a3`, HANDOFF 11-20) | VeerUI `SteadyGrid` | ex (`aChoiceHoldsThroughAReversal`) | **P** (any width sequence → at most one change per motion) |
| 33 | Switching to the Agent page and back shrank and widened the window (`05bd176`) | VeerUI panel split | — | **P** (width given back = width added) |
| 34 | Ports picked by binding port 0 raced other listeners in the ephemeral range; profile-switch tests failed 2–5 in 25 (HANDOFF 11-22) | VeerCore `Ports` | ex (`PortsTests`) | **P** |
| 35 | A held controller port made start fail after ~64 s with a GeoIP message; a proxy port taken after the check showed Running (HANDOFF 11-22) | VeerApp `ProxyStoreStartup`, VeerCore `Ports.listenFailed` | ex (`StartPortConflictTests`, `PortConflictLogTests`) | **P** (log matcher), **M** (start) |
| 36 | Rule-set counting hung 20 s on a held port and left cores behind (`22498d3`, HANDOFF 11-22) | VeerCore `RuleSetCounter` | ex | **P** (log matcher) — `RuleSetCounter` has no caller |
| 37 | A settings reload published the target profile before its switch ran; an invalid subscription overwrote a queued switch (HANDOFF 11-20) | VeerApp `ProxyStore`, VeerProxy `SerialWork` | ex (6 real-core scenarios in `ProfileSwitchTests`) | **M** + **P\*** |
| 38 | Late latency results and stale replays wrote into a newer profile; writes to deleted profiles (HANDOFF 11-20) | VeerApp `ProxyStore` (`generation`) | ex | **M** |
| 39 | Undo → Redo → Undo lost two confirmations; two edits in one event group undone together (HANDOFF 11-21) | VeerProxy `ReversibleChanges`, VeerApp `AgentStore` | ex (`undoAndRedoGoBackAndForth`, `twoChangesInOneEventHaveSeparateUndoGroups`) | **P** (random do/undo/redo vs a model stack) |
| 40 | After a merge, a second Return closed Manage Profiles and lost Restore Copies (HANDOFF 11-22) | VeerApp `ProfilesView` | ex (`closeIsTheReturnDefaultOnlyWithNothingToRestore`) | **A**; merge ∘ restore = id is **P** |
| 41 | A port typed into Settings could be lost or saved out of range (HANDOFF 11-21) | VeerApp `SettingsView` | ex (`ProxyPortEntryTests`) | **P** (parse), teardown order not testable |
| 42 | Snapshot mode built its store on the real data folder (HANDOFF 11-21) | VeerApp | ex (`SnapshotRunTests`) | runtime assertion |
| 43 | Proxies page stuttered with thousands of members; `locate` rewritten (PR #43–#45) | VeerApp, VeerCore `NodeLocation` | ex (`ProxiesSpeedTests`, `NodeLocationSpeedTests`) | **P** (fast = reference); this audit ran it, held |
| 44 | Group titles were not VoiceOver headings (PR #47) | VeerApp `ProxiesView` | — | **A** |
| 45 | A cancelled route preview overwrote a newer result (`ed5d93c`) | VeerApp `RoutePreviewView` | — | **P** (latest-wins, with a fake clock) |
| 46 | The "no geodata" warning ignored GeoSite data in the core's folder (`c0356b6`) | VeerCore `DomainCheck` | ex | **P** |
| 47 | Importing an empty subscription replaced the profile (11-20 takeover) | VeerApp `ProxyStoreProfiles` | ex (`importingAnEmptySubscriptionDoesNotReplaceTheExistingProfile`) | **P** |

**Totals.** 47 bugs. 38 have an existing test (most example-based, 3 source scans). **24 can be a
property test** (P or P\*), 6 need a model check (M, overlapping), 10 are layout, focus or
accessibility checks (S/A), and 4 have no useful automated check. None of the 47 is covered by a
property test today: the suite runs 704 test cases and has no generator.

### 3.1 Ranking

Ranked by user impact × chance of a repeat × how cheap the property is:

1. **#1–#3, subscription import** (lost connectivity for whole subscriptions; the parser takes
   untrusted text in 10 formats). Property: every node the importer writes passes `mihomo -t`, and
   the fields that decide the connection survive. Needs a link generator and the bundled core.
2. **#37/#38, profile-switch ordering** (wrong profile running while the UI says otherwise). Needs a
   model first (section 4), then a property test over random interleavings against a fake core.
3. **#10–#12, system-proxy restore** (the whole Mac loses its network). Model check.
4. **#20, readable Unicode** (silently rewrites node names). Property already written here; found a
   counterexample (4.3.2).
5. **#39, undo/redo** (random do/undo/redo against a reference stack).

### 3.2 Generator harness (proposed, in-repo, no dependency)

One file, `Tests/Support/Gen.swift`, compiled into each test target (SwiftPM needs it in each target,
or a small `VeerTestSupport` target the four test targets depend on):

- `SplitMix64: RandomNumberGenerator`, seeded. The seed comes from `VEER_PROPERTY_SEED` or a
  fixed default, so CI is deterministic and a failure prints the seed that reproduces it.
- `Gen<T>` wrapping `(inout SplitMix64) -> T`, with `map`, `flatMap`, `element(_:)`, `int(_:)`,
  `array(_:)`, `oneOf(_:)`, `frequency(_:)` and `string(from:length:)`.
- `forAll(_ gen:, count:, shrink:, _ property:) -> Counterexample?`, shrinking by a per-type
  `shrink` closure (strings: drop one character; arrays: drop one element; ints: halve toward 0).
  A Swift Testing wrapper `#expect(forAll(...) == nil)` with the counterexample in the message.
- Domain generators in the same target: `Gen.shareLink(scheme:)` (all ten schemes, with optional
  fields, percent-encoding and aliases), `Gen.nodeName` (flags, Chinese and English places, codes,
  rates, notices), `Gen.mihomoYAML(nodes:groups:rules:)`, `Gen.ruleLine`, `Gen.dnsSection`,
  `Gen.editOps` (route/remove on a base document), `Gen.portLog` (Mihomo log lines with similar
  port numbers).
- Counts: 200 cases by default, 5,000 under `VEER_PROPERTY_DEEP=1`, so `verify.sh` stays fast.

The throwaway version used for this audit is `AuditGen.swift` in the evidence folder (64 lines).

### 3.3 Example property for the top-ranked bug (report only, not in the repo)

```swift
import Foundation
import Testing
import Yams
@testable import VeerCore

/// Bug #1–#3: imported nodes that Mihomo rejects or dials wrongly. For any generated set of share
/// links, the importer's config (a) passes the bundled core's own check and (b) keeps, per node,
/// the fields that decide how it connects.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["VEER_MIHOMO_BIN"] != nil))
struct ImportPropertyTests {
    @Test func everyImportedNodeIsOneMihomoAcceptsWithItsTransport() async throws {
        let gen = Gen.shareLink().array(1...20)            // trojan, vless, vmess, ss, hy2, tuic, anytls…
        let validator = MihomoValidator(binary: MihomoValidator.locateBinary(), geodata: nil)
        let failure = await forAllAsync(gen, count: 200, shrink: shrinkArray) { links in
            let text = links.map(\.text).joined(separator: "\n")
            guard let result = try? ConfigImporter.normalize(text) else { return "import threw" }
            let check = await validator.validate(result.text)
            guard check.status == .passed else { return "mihomo -t: \(check.message)" }
            let root = try? Yams.load(yaml: result.text) as? [String: Any]
            let nodes = (root?["proxies"] as? [[String: Any]]) ?? []
            for link in links {
                guard let node = nodes.first(where: { $0["server"] as? String == link.server }) else { return "lost \(link.text)" }
                if node["port"] as? Int != link.port { return "port changed for \(link.text)" }
                if let network = link.expectedNetwork, node["network"] as? String != network { return "transport \(node["network"] ?? "nil") for \(link.text)" }
                if link.upgrade, (node["ws-opts"] as? [String: Any])?["v2ray-http-upgrade"] as? Bool != true { return "httpupgrade lost for \(link.text)" }
                if let sni = link.sni, (node["sni"] ?? node["servername"]) as? String != sni { return "SNI lost for \(link.text)" }
            }
            return nil
        }
        #expect(failure == nil, "\(failure.map(String.init(describing:)) ?? "")")
    }
}
```

`Gen.shareLink()` produces a value with the link text and the fields it encodes (`server`, `port`,
`sni`, `expectedNetwork`, `upgrade`), so the property compares output with what went in, not with a
second parser. Cost: about 117 ms per `mihomo -t` call at 1,000 nodes (1.1), less for small configs, so 200 cases ≈ 20 s; run it
under `VEER_PROPERTY_DEEP` and keep a 20-case smoke version in `verify.sh`.

## 4. Implicit invariants

Checked with throwaway property tests in a scratch copy (`properties/`), 1,000–50,000 generated cases
each, fixed seed `0xA0D1_7202_6120_4`, and by reading. None of these tests is in the repo.

### 4.1 Results

| # | Invariant (where) | If broken | Check | Result |
|---|---|---|---|---|
| 1 | Replaying reviewed edits onto the base they were written on gives the routing that was reviewed (`EditReplay.replay`) | a subscription update silently changes where traffic goes | property, 800 cases | **COUNTEREXAMPLE** (4.3.1) |
| 2 | `readableUnicode` changes only escapes, never meaning (`ConfigImporter`) | node names change | property | **COUNTEREXAMPLE** (4.3.2) |
| 3 | The AI's region and the map's place agree (`Region.infer`, `NodeLocator.locate`) | a node grouped as Korea shows elsewhere | property, 30,000 | **COUNTEREXAMPLE** (4.3.3) |
| 4 | Attachments never carry server addresses (`AttachmentSanitizer`) | privacy promise | property, fixed samples | **conflict** between SPEC and REQUIREMENTS (4.3.4) |
| 5 | Both runtime-config builders produce the same config (`RuntimeConfig`) | the core runs a different config than tested | property, 1,500 | held (839 took the fast path; differences were key order only) |
| 6 | `locate` agrees with the one-expression-per-place reference (`NodeLocator`) | wrong flags | property, 20,000 | held |
| 7 | Share-link ports are 1–65535 or the link is refused (`ShareLinkParser`) | `mihomo -t` rejects the profile | property | held |
| 8 | Mutated share links parse or are refused, never trap (`ShareLinkParser`) | crash on import | property, 20,000 | held (empty names occur but `ConfigImporter` names them `server:port`) |
| 9 | Imported configs have unique node names, a correct count, groups whose members exist, and re-import to the same count (`ConfigImporter`) | ForEach collisions, core refuses | property | held |
| 10 | DNS responses parse or throw, never trap (`DNSWire.parse`) | crash in DNS tools | property, 50,000 | held |
| 11 | `LineDiff` reproduces both texts | wrong review diff | property, 5,000 | held |
| 12 | `uniqued` keeps the first of each, in order (`Models`) | ForEach collisions | property | held |
| 13 | The anonymized config and config attachments carry no server, password, UUID, token, SNI, host or DoH address (`AnonymizedConfig`, `AttachmentSanitizer`) | privacy promise | property | held |
| 14 | Group names read with `!` exist (`ConfigHealthCheck:87`, `ProfileAnalysis:110`) | crash | reading | holds: both filter nameless groups first |
| 15 | Flag scalars built with `!` are valid (`NodeLocation:66`) | crash | reading | holds: only regional-indicator pairs reach it |
| 16 | Profile switching: the UI's active profile is the one the core runs once `switchingTo` is nil; stale results never write into a newer profile (`ProxyStore` `generation`, `SerialWork`) | wrong profile running | existing 6 real-core tests | not proved; model proposed (4.2) |
| 17 | The Mac's system proxy is restored whenever Veer's core stops or fails to start (`ProxyStore`, `SystemProxy`) | the Mac loses its network | existing tests | not proved; model proposed (4.2) |

### 4.2 State machines worth a model

**Profile switch + start/stop + system proxy, one TLA+ model (~150 lines).** Variables: `phase`
(stopped, starting, running, failed), `activeProfileID`, `switchingTo`, `committedProfileID`,
`generation`, the `SerialWork` queue, `systemProxy` (off, on-Veer, restoring) and the Mac's proxy.
Actions: `Activate(p)`, `Start`, `Stop`, `CoreExits`, `SwitchCompletes(g)`, `SwitchFails(g)`,
`LatencyResult(g)`, `ReloadSettings`, `ProxyTurnOn`, `ProxyRestore`. Properties:
- Safety: `switchingTo = nil ∧ phase = running ⇒ running config = committedProfileID`;
  a result tagged `g < generation` changes nothing; `phase ∈ {stopped, failed} ⇒` Mac proxy ≠ Veer's port.
- Liveness (weak fairness on the queue): every `Activate` ends with `switchingTo = nil`.
TLC with 3 profiles and queue length 3 is small (well under a million states). Bugs #10–#12 and #37–#38
in section 3 are all reachable traces in such a model.

**Undo/redo (`ReversibleChanges`).** A property test against a model stack is enough: random
do/undo/redo sequences, after each step the store equals the model's top.

**Subscription update queue and Agent proposal apply/undo** are covered by invariant 1 (replay) and
the undo model above.

### 4.3 Counterexamples (bugs, not fixed)

#### 4.3.1 Replay reverses rules from one proposal (Major)

`EditReplay.bundles(of:)` makes every non-group operation its own bundle, so `replay` applies a
proposal's routes one at a time, each new rule inserted at the top. When the proposal was written,
`PlanApplier` applied them together, in order. The rules come back reversed.

Repro (throwaway test `minimalReplayOrder`, output in `properties/properties-min.log`):

1. Base profile with groups `节点选择`, `美国` and rules `DOMAIN-SUFFIX,old.example,节点选择`,
   `DOMAIN-KEYWORD,video,美国`, `MATCH,节点选择`.
2. One reviewed proposal: `route(DOMAIN-SUFFIX, example, DIRECT)`, `route(DOMAIN, b.example, 节点选择)`.
   Written: `DOMAIN-SUFFIX,example,DIRECT` then `DOMAIN,b.example,节点选择`. `b.example` goes DIRECT.
3. `EditReplay.replay(edits, onto: base)` — what a subscription update does — gives
   `DOMAIN,b.example,节点选择` then `DOMAIN-SUFFIX,example,DIRECT`. `b.example` now goes to 节点选择.
4. Both items report `.applied`; nothing tells the user.

(The written order also leaves the narrower rule shadowed by the broader one from the same
proposal; the health check would flag it. Which order is right is a product choice; that replay
differs from what was reviewed is the bug.) In the 800-case run, 2 of 5 multi-edit cases differed
in order only and 1 changed routing.

#### 4.3.2 `readableUnicode` rewrites plain scalars (Low)

`ConfigImporter.readableUnicode("proxies:\n- name: \\U0001F600\n  type: direct\n")` returns
`name: 😀`. In a plain YAML scalar `\U0001F600` is ten literal characters; only double-quoted
scalars have escapes. A node really named that is renamed, and anything that refers to it by name
outside the rewritten text (a saved selection, an exclusion) stops matching. Shrunk counterexample:
the single name `\U0001F600`.

#### 4.3.3 Region and map disagree (Low)

With one place in a name, they disagree only on "North Korea" (`Region.infer` → KR,
`NodeLocator.locate` → KP), 35 of 3,268 compared names. With two places they choose differently in
2,005 of the generated names (for example `AM🇱🇰HK`: AI region HK, map LK). Merging the two
detectors (2.2) removes the class.

#### 4.3.4 Attachments keep hosts (product decision)

`AttachmentSanitizer.clean("my sub https://panel.secret.invalid/api/v1/client/subscribe?token=T")`
keeps `panel.secret.invalid` (the token goes), and `https://user:PW@proxy.secret.invalid:8080` keeps
the proxy host (the password goes). The code comment says hosts stay on purpose, and SPEC matches;
REQUIREMENTS line 56 says server addresses and subscription links are never sent.

### 4.4 Other findings

- `AIProviders.migrateLegacy(deepThinking:)` has no production caller. Settings saved before the
  2026-10-19 builds with deep thinking on load as thinking off, with the default model. Delete it or
  call it; pre-release data only.
- About 20 call sites in 10 test files construct `MihomoValidator` with its default geodata folder
  (`MihomoValidator.locateGeodata()`), which symlinks the `.dat`/`.mmdb` files from
  `~/Library/Application Support/Veer/core` into the check's temp folder when `VEER_GEODATA` is unset
  (for example `RealValidatorTests.swift:9`, `ShareLinkFixTests.swift:173`,
  `AuditProbeTests.swift:111`). Read-only and GEO files only, but a test's result then depends on
  the user's data. The project's own `verify.sh` runs did this during the timing runs above; the audit's
  scratch runs set `VEER_GEODATA` to an empty folder.
- 34 force unwraps in Sources. All read were safe (invariants 14–15); the rest are constant regexes,
  constant URLs and fresh `UserDefaults` suites.

## 5. Suggested order of work

| Step | Goal | Effort | Payoff |
|---|---|---|---|
| 1. Fix replay order (4.3.1) and add the replay property | bugs | 0.5–1 day | stops silent routing changes on subscription update |
| 2. Move import/update parsing off the main actor (1.3 #1) | speed | 0.5 day | 748 ms freeze → none |
| 3. Add `Tests/Support/Gen.swift` and properties 1–13 of 4.1 | property tests | 1–2 days | 24 bug classes covered, ~3 s added to `verify.sh` at 200 cases |
| 4. Delete the ~580 lines in 2.1 and their tests | deletion | 0.5 day | smaller app, no behavior change |
| 5. Memoize and bucket `ConfigHealthCheck` (1.3 #3); profile the page-switch frame (1.3 #2) | speed | 1–1.5 days | 695 ms → tens of ms (estimate); ~100 ms → one frame per switch (target) |
| 6. Tag the 8 slow tests; smoke set in `verify.sh` | dev speed | 0.5 day | `verify.sh` ~40 s → perhaps ~25 s (estimate) |
| 7. TLA+ model of switch/start/stop/system proxy (4.2) | invariants | 2–3 days | proves the class behind 5 past bugs |
| 8. Merge DNS clients and place detectors (2.2) | deletion + bug 4.3.3 | 1–2 days | ~220 lines, one answer for regions |
| 9. Decide 4.3.4, `migrateLegacy`, `RuleSetCounter`, features in 2.5 | product | — | — |

## Decisions (2026-12-08)

The user's answers to this audit, relayed from the session that ran it. Batches 1, 2, 3A, 3B and 4 are all complete.

**Batch 1 (fixed, with failing-first tests):**

- 4.3.1 replay order. Each bundle is still translated on its own, so a conflict costs only that
  bundle. The bundles that translate are then applied together, in plan order, in one
  `PlanApplier.apply` pass. A bundle that fails when applied alone is left out as a conflict
  before that pass. Replay no longer reverses rules from one proposal.
- 4.4 `VEER_GEODATA`. `MihomoValidator.locateGeodata()` reads only the environment variable.
  An empty value means none, and it never falls back to `~/Library/Application Support/Veer/core`.
  The app passes its core's folder itself: `AgentStore` gives its engine
  `MihomoValidator(geodata: proxy.paths.core)`, and `ProxyStoreAppRouting` already did.
- 4.3.2 `readableUnicode`. A small scanner (`YAMLEscapeDecoder`) decodes `\UXXXXXXXX` only inside
  double-quoted scalars. Plain and single-quoted scalars, comments and block scalars keep their text.
- `Tests/VeerCoreTests/Support/Gen.swift`: the in-repo generator harness from 3.2. It is seeded
  (`VEER_PROPERTY_SEED`), has a deep mode (`VEER_PROPERTY_DEEP=1`, 25 times the cases) and shrinks
  greedily. Properties for replay order and idempotence, and for `readableUnicode` meaning and
  readability.
  - Do/undo/redo is not in this batch. `ReversibleChanges` is in `VeerProxy` and the harness is in
    `VeerCoreTests`; it comes with the properties of 4.1, when the harness is shared.

**Attachments (4.3.4), done in batch 3A.**

- Keep the host of an ordinary web URL, because routing questions need it.
- Redact the whole URL in three cases:
  - it carries `user:pass@` proxy credentials;
  - it matches a subscription-link pattern;
  - its host is one of the saved subscriptions' hosts.
- Align `SPEC.md` and `REQUIREMENTS.md` to that rule.

**Deletion.**

- Delete `AIProviders.migrateLegacy`. Delete `RuleSetCounter` if it is still unused.
- Do not cut user features to reach a 50% target. Delete only code proven dead or duplicated.
- Keep the snapshot scaffolding (2.4) out of the Release binary.

**Slow tests.**

- Keep the 8 slow real-core tests in `verify.sh` by default.
- In the speed batch, find why `theCountFollowsTheWidthDownAndBackUp` takes 8.1 s.

**Batch 2 (done, 2026-12-08):** see PLAN and the handoff for numbers.

- 3.3 imports: `normalize` runs off the main actor for link import, paste import and update, and
  more than 2,500 share links are refused before parsing. Local file import is still synchronous.
- 3.3 health check: memoized `endsTCP` and an index of the rules that could cover each rule, checked
  against the all-pairs version by a property test.
- Slow width test: it was waiting for `PanelRevealTests`' run-loop pumps on the shared main actor.
- Temp leftovers: test settings are path-named suites inside each test's folder.
- Page-switch hitch: SwiftUI rebuilding the page subtree on every switch. Not changed; it needs pages
  kept mounted, which is a structural change to `MainView`.

**Batch 3A (done, 2026-12-08):** see PLAN and the handoff for numbers.

- 3.2 and 4.1: `Gen.swift` and `TestFiles` moved to a shared `VeerTestSupport` target. New
  properties for do/undo/redo, the two runtime-config builders, share links and import, DNS
  parsing, diffs, `uniqued`, the node locator, and leak-freedom of anonymized configs and
  attachments. Each was mutation-checked.
- 4.3.4 as decided above. The link property also found that links glued to Chinese text were not
  recognised at all, and so were sent whole; fixed.

**Batch 3B (done, 2026-12-08):** see PLAN and the handoff for numbers.

- 2.1 & Decisions: deleted the uncalled production code (`VisualChanges`, `ConfigDiff`, `ColumnFit`, `RuleSetCounter`, `migrateLegacy`, etc.) and dead tests; moved `SampleConfig` and `locateOneByOne` into test targets (~935 net lines removed from `macos/Sources/`).
- 2.2 DNS merge: consolidated `DNSLookup.swift` into `DNSWire.swift` / `DNSClient` (`DNSEndpoint.configured(in:)`, `DNSClient.udp/system/defaultDoH`).
- 2.2 & 4.3.3 region merge: `Region.infer(from:)` delegates directly to `NodeLocator.locate`, aligning AI grouping and the map (covered by `regionInferenceAgreesWithMapLocator`).
- 2.4 Release snapshot exclusion & `snapshots.sh` cleanup: gated snapshot code behind `#if DEBUG || VEER_SNAPSHOTS` (verified 0 `VEER_SNAPSHOT_DIR` / `SnapshotRunner` strings and symbols in Release `Veer`) and moved snapshot `UserDefaults` suites into per-scene temp roots cleaned up after capture.

**State machines (step 7), done in batch 4 (2026-12-08):** see PLAN and the handoff for numbers.

- Replaced the separate TLA+ proposal with an in-repo bounded BFS state-machine explorer (`CoreLifecycleExplorer`) plus randomized interleaving tests against real `ProxyStore` (`CoreLifecycleModelTests`) and `SerialWork` (`SerialWorkPropertyTests`), verified with `VEER_PROPERTY_DEEP=1` (2,000 cases).
- Fixed a real `coreExited` vs in-flight `setSystemProxy(true)` race in `ProxyStore`: `coreExited` now enqueues `setSystemProxy(false, remember: false)` onto `systemProxyWork` before clearing `runningPort` instead of running `restoreSystemProxy()` synchronously, verified by a failing-first test.

## 6. NOT VERIFIED

- **Cold-cache launch** (after a reboot or `purge`): not run; the launch figures are warm.
- Anything on **real user data** or a real subscription: not run, by rule.
- **macOS 14** behavior and timings: no VM run.
- **VoiceOver and keyboard**: not part of this audit.
- **System proxy and TUN paths**: never exercised; the rig's stub throws.
- The cause of the 8 s `theCountFollowsTheWidthDownAndBackUp` run time.
- Speed-up estimates in 1.3 except where a measured figure is quoted: not implemented, not measured.
- The earlier probe crashes inside the main-executor check (4 SIGSEGV reports during probe
  development): cause not found.

## Evidence index

All under `.codex/local/audit-20261204/` (git-ignored):

| Path | What |
|---|---|
| `build/timings.csv`, `build/log-*.txt`, `build/build-timings.sh` | build and test timings, one log per run |
| `build/Veer.json` | `swift test --enable-code-coverage` export |
| `dead/unref*.py`, `dead/unref-*.txt` | unreferenced-declaration scans |
| `fix-commits.txt`, `fix-commit-bodies.txt`, `merged-prs.json` | bug sources for section 3 |
| `invariants/asserts.txt`, `force.txt`, `always-never.txt` | preconditions, force unwraps, "always/never" comments |
| `properties/Audit*.swift`, `install-and-run.sh` | throwaway generator, properties and benchmarks |
| `properties/properties*.log`, `bench-core.log`, `bench-store.log` | their output |
| `probe/` | isolated app probe: patched `Probe.swift`, build and run scripts, results |
