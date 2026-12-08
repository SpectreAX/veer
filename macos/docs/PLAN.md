# Veer for macOS：开发计划（2026-10-29）

本计划按 [REQUIREMENTS.md](REQUIREMENTS.md) 和 [SPEC.md](SPEC.md) 推进，取代 [PLAN_2026-10-29.md](PLAN_2026-10-29.md) 的第 2 到第 4 阶段。那份文档的第 1 阶段（可用的代理）已经完成并提交。

## 审计收尾与体验/工程增强、本地构建 1.1.0（12）（2026-12-09）

同步本地主分支到 `origin/main`（`8ec03b1`）并移除闲置旧 worktree，完成 `DevMD/ForAgent.md` 剩余 4 项任务并打包替换本地签名候选版 `macos/dist/Veer.app`（`1.1.0 (12)`）：

- **内核未运行时在界面中管理配置：**
  - 为 `VeerUI.StateView` 增加可选的次操作按钮与 `ViewThatFits` 自适应布局；`CoreNotRunningView` 在存在配置且未处于启动中时于「启动」旁提供「管理配置…」；`ToolsView`「数据」分区顶部新增「管理配置…」（含英文翻译）。
  - 补充 `05i-proxies-stopped`、`05j-proxies-stopped-narrow` 快照场景与 `CoreLifecycleModelTests` 停止态管理/切换测试，更新 `DESIGN_SPEC.md` 与 `Design/COMPONENTS.md`。
- **顶栏切换控件的 Liquid Glass 效果：**
  - 升级 `VeerUI.GlassSwitch` 并提取可测试几何辅助 `GlassSwitchLayout`：macOS 26 起选中胶囊使用 `.glassEffect(.regular.interactive(), in: Capsule())`（禁用态自动降透并关闭交互），拖拽切换时平滑跟随展示扩展清晰的 `.glassEffect(.clear.interactive(), in: Capsule())` 玻璃透镜（使用 `@GestureState` 确保中断取消自动复位，松手按中点提交）；保留 macOS 14–15 中性底色回退、键盘/VoiceOver 与减弱动态效果支持。
  - 新增 `VeerUITests/GlassSwitchTests.swift`，同步更新 `DESIGN_SPEC.md` 与 `Design/COMPONENTS.md`。
- **构建号自增与发布后冗余产物清理：**
  - `Resources/Info.plist` 从 `10` 对齐为 `11` 并随本次隔离构建自动递增并同步为 `12`；`scripts/build-app.sh` 在 `Veer` 与 `VeerHelper` 编译成功后自动递增 `CFBundleVersion`（支持 `VEER_BUMP_BUILD=0` / `VEER_BUILD_NUMBER=<n>`，`VEER_SNAPSHOTS=1` 不递增）。
  - 新增 `scripts/clean-release-artifacts.sh`（支持 `--dry-run` / `--keep-version` / `VEER_DIST_DIR`），`scripts/release.sh --publish` 上传成功后自动执行（`--no-clean` 可跳过），同步更新 `docs/RELEASE.md`。
- **验证与审查证据：**
  - `verify.sh`（含 `VEER_MIHOMO_BIN`）通过，727 项全部通过（39/155/397/136），`$TMPDIR` 0 残留、`~/Library/Preferences` 0 新增；
  - 隔离 `.codex/scripts/snapshots.sh` 中英文、浅深色全套 28 张受影响截图及禁用态复核截图均已人工逐张查验，且 `VEER_SNAPSHOTS=1` 未递增 `CFBundleVersion`；
  - 独立 `apple-design-review` 审查 **0 Critical、0 Major**，所提 3 项 Minor（禁用态玻璃胶囊、拖拽 `@GestureState` 复位、文档同步）已全部修复并重验通过；
  - 已在确认 Veer 未运行后用隔离构建 `1.1.0 (12)` 替换 `macos/dist/Veer.app`（旧版 11 备份于 `.codex/local/post-audit-20261209/pre-replace-build-11/`，候选归档于 `macos/dist/builds/2026-12-09-post-audit/`，深度严格签名、`VEER_SNAPSHOT_DIR=0`、Mihomo `v1.19.34` 与 SHA-256 摘要已复核；未启动 App，未公开发布）。
  - **NOT VERIFIED（需真机/虚拟机）：** 窗口内实时拖拽手势手感、真实订阅与系统代理/TUN、VoiceOver/全键盘导航、`macOS 14` 虚拟机渲染。

## 四目标审计第 4 批：状态机探索与崩溃/代理竞态修复（2026-12-08，Codex）

依据 `docs/reviews/four-goal-audit.md` 的“Decisions”一节（4.2、步骤 7）。至此四目标审计全部四个批次已完成。

- **修复 `ProxyStore.coreExited` 与在途启用系统代理的竞态：** 此前 `coreExited` 直接在 `@MainActor` 同步调用 `restoreSystemProxy()`（绕过 `systemProxyWork`）；若 `setSystemProxy(true)` 的 `proxy.enable` 正在后台队列执行时内核崩溃，`restoreSystemProxy()` 会提前运行，随后在途 `enable` 把 Mac 系统代理重新指回已死端口。现改为在清空 `runningPort` 前重置 `systemProxyIsFallback = false` 并调用 `setSystemProxy(false, remember: false)`，通过 `systemProxyWork` 串行排在在途启用之后恢复，同时保留用户记忆的 `state.systemProxy` 偏好。
- **有界确定性 BFS 状态机探索器与随机交错测试（`CoreLifecycleModelTests` / `SerialWorkPropertyTests`）：**
  - 先失败回归测试：`coreExitWhileSystemProxyEnableIsInFlightRestoresProxyAndKeepsPreference` 在修复前稳定复现真实 `ProxyStore` + `FakeMacProxy` 竞态失败，修复后通过。
  - `CoreLifecycleExplorer`：对启停、切配置、generation 代次票据、`coreConfigWork` 与 `systemProxyWork` 队列做有界 BFS 穷举，验证运行配置一致性、崩溃/停止后无残留代理、旧代次不越界、失败回滚与切配置可收敛，并附带故意绕过 `systemProxyWork` 的变异自检测试。
  - 随机交错性质测试：用 `Gen` 驱动真实 `ProxyStore` + `FakeMacProxy` + 内存 `MihomoController` 传输以及 `SerialWork` 严格 FIFO 无重叠执行（默认 80 例，`VEER_PROPERTY_DEEP=1` 跑 2,000 例）。

验证：先失败验证通过；`VEER_PROPERTY_DEEP=1 swift test --filter "CoreLifecycleModelTests|SerialWorkPropertyTests"` 通过（4 + 1 项，分别 8.5 s 与 30.7 s）；`verify.sh`（带 `VEER_MIHOMO_BIN`）通过，721 项（35/155/397/134，较 716 项 +5），`$TMPDIR` 与 `~/Library/Preferences` 均 0 新增残留。

## 四目标审计第 3B 批：清理死代码、合并 DNS 与地区检测、Release 剥离截图脚手架（2026-12-08，Codex 接续 Claude）

依据 `docs/reviews/four-goal-audit.md` 的“Decisions”一节（2.1、2.2、2.4、4.3.3）。状态机探索留给第 4 批。

- **删除无调用生产代码与迁移测试夹具：** 删除 `VisualChanges.swift`、`ConfigDiff.swift`、`ColumnFit.swift`、`RuleSetCounter.swift`、`RecentConnections`、`MapDots`、`ChartPalette`、`ComingLaterView`、`ProxyStore.setAppRule`、`MihomoController.supportsRuleUpdate` / `trafficTotals`、`AIProviders.migrateLegacy` 及未用小辅助项和对应测试；把 `SampleConfig.swift` 和 `NodeLocator.locateOneByOne` 移入 `Tests/VeerTestSupport` / `Tests/VeerCoreTests`（`NodeLocator.allPlaces` 统一改用 `places`）。`macos/Sources/` 净减 ~935 行（+240 / -1,175）。
- **合并重复 DNS 客户端：** 删除 `DNSLookup.swift` 与 `DNSLookupTests.swift`，把 `configured(in:)`、`udp`、`system` 和 `Once` 迁入 `DNSWire.swift` 的 `DNSEndpoint` / `DNSClient`（新增 `DNSClient.defaultDoH`），`DomainCheck`、`DNSView` 和 `RouteTestView` 统一使用 `DNSClient`。
- **统一地区识别（4.3.3）：** 删除 `Models.swift` 中的 `Region.namePattern` 与 `InferenceCache`，`Region.infer(from:)` 直接委派给 `NodeLocator.locate`，保证 AI 分组与地图一致（如 `Region.infer("日本-美国 中转") == .jp`，`"North Korea"` 地图为 `KP`、AI 为 `.unknown`），并在 `ImportPropertyTests` 新增性质测试 `regionInferenceAgreesWithMapLocator`。
- **Release 剥离截图脚手架与消除截图 plist 残留：** `SnapshotRunner.swift`、`SidebarSnapshotScenes.swift`、`VeerApp.swift` / `MenuBarContent.swift` 快照入口和 `VeerPaths.usesKeychain` 中的 `VEER_SNAPSHOT_DIR` 检查均以 `#if DEBUG || VEER_SNAPSHOTS` 隔离；`SnapshotRunner` 的场景设置与 agent 设置改用临时根目录内路径命名的 `UserDefaults` 套件并在截图后删除目录；`build-app.sh` 在 `VEER_SNAPSHOTS=1` 时产出 `dist/VeerSnapshots.app`，正式构建时校验二进制内不含 `VEER_SNAPSHOT_DIR`。

验证：`verify.sh`（带 `VEER_MIHOMO_BIN`）通过，716 项（35/154/397/130），`$TMPDIR` 与 `~/Library/Preferences` 均 0 新增；`swift build -c release --product Veer` 产物 `strings`/`nm` 中 `VEER_SNAPSHOT_DIR` 与 `SnapshotRunner` 均为 0；`.codex/scripts/snapshots.sh` 隔离单场景（`zh-Hans` / `light` / `01`）冒烟通过且 0 新增 `veer-*` plist/临时目录。

## 四目标审计第 3A 批：共享性质测试工具、核心性质测试、附件链接隐藏规则（2026-12-08，Claude）

依据 `docs/reviews/four-goal-audit.md` 的“Decisions”一节（3.2、4.1、4.3.4）。证据在 `.codex/local/batch3a-20261208/`。删除死代码、合并 DNS/地区、Release 去掉截图脚手架留给 3B，状态机探索留给第 4 批。

- **共享测试工具：** 新的 `VeerTestSupport` 目标（`Tests/VeerTestSupport`），放 `Gen.swift`（种子、`VEER_PROPERTY_DEEP=1` 时 25 倍用例、收缩）和 `TestFiles`，四个测试目标都依赖它。`VeerProxyTests` 自己那份 `TestFiles` 删掉。
- **新性质测试（默认约 200 例，深度模式 25 倍）：** `ReversibleChanges` 随机做/撤销/重做/按钮撤销/遗忘/拒绝撤销对照参考栈模型；`RuntimeConfig` 快路径与解析路径对 1,024 种设置组合和随机配置片段给出相同配置；分享链接端口范围、损坏链接不崩溃且节点完整、导入结果再导入一致且名称唯一、20 组链接过 `mihomo -t`；`DNSWire.parse` 对损坏和随机字节只返回或抛错；`LineDiff` 能还原两边文字；`uniqued` 保留首次出现的顺序；`NodeLocator.locate` 与逐个查找的参考实现一致；匿名配置和附件不泄露服务器、密码、UUID、令牌、SNI、Host、hosts、DoH 和用户名；附件链接规则见下。
- **附件链接规则（4.3.4）：** 普通网页链接保留主机和路径（去掉查询和长不透明段），方便问分流。带账号的代理链接、订阅链接（`sub`/`subscribe` 等路径段、`/link/<令牌>`、`token`/`key`/`auth` 等参数）和指向已保存订阅主机或其子域名的链接整个换成“[已隐藏]”。`AgentStore.attach` 把 `ProxyStore.subscriptionHosts`（只在本机读钥匙串）传给 `AttachmentReader.read`。SPEC、REQUIREMENTS 已对齐。
- **性质测试找到的旧漏洞：** 分享链接或网页链接前面紧贴中文时（“节点ss://…”“订阅https://…”），`\b` 不成立，整条链接连同密码原样发出。改为“前面不是协议字符”，网页链接遇到中文结束，分享链接遇到紧贴的网页链接结束。

`verify.sh` 通过，741 项（41/157/412/131），比 722 多 19 项。先失败：9 个整条隐藏的用例在旧代码上全部失败；链接性质在旧代码上找到紧贴中文的分享链接。两个隐私性质深度模式（5,000 例）换两个种子都通过。完整测试前后 `$TMPDIR`、`/private/tmp` 的 `veer-*` 都是 0 项，`~/Library/Preferences` 都是 1 项，没有新增。历史测试 plist 已删 56,687 个（按前缀计数和压缩包在 `.codex/local/plist-cleanup-20261208/`），`com.yamax.veer.plist` 和 `Veer.plist` 前后 SHA-256 一致。未验证：`scripts/snapshots.sh`（无视图改动）、macOS 14 虚拟机。

变异检查（每轮一次构建，改完用备份恢复并 `cmp` 核对）：撤销栈去掉 id 检查、快路径反转 DNS 条件、端口放宽到 0–65536、`uniqued` 保留最后一个、地区查找先英文后中文、订阅主机不认子域名、去掉 `/link/` 规则、匿名视图发真实节点名、DNS 一律拒绝、导入不加名称后缀，都被对应性质抓到；diff 回溯插删颠倒时测试进程崩溃（也算抓到）。去掉最长递增子序列里的替换不影响正确性（只是 diff 变长），还原性质测不出，属预期。无界面改动，未构建 `dist/Veer.app`。

## 四目标审计第 2 批：导入移出主线程、健康检查提速、测试卫生（2026-12-08，Claude）

依据 `docs/reviews/four-goal-audit.md` 的“Decisions”一节。证据在 `.codex/local/batch2-20261208/`。基准都在 `~/Library/Caches` 下的隔离副本里跑，合成数据，取 5 次中位数。

- **导入与更新移出主线程：** 链接导入、粘贴导入和订阅更新里的 `ConfigImporter.normalize` 改在 `Task.detached` 里跑，结果回到主线程发布。分享链接超过 2,500 条时先数链接（`ShareLinkParser.linkCount`），不再解析完 10,000 条才拒绝。本地文件导入仍同步，留作后续。`ProfileAnalysis.analyze` 不在导入路径上。
- **健康检查：** `ConfigHealthCheck.run` 拆成小函数。`endsTCP` 按出口记忆，覆盖检查只拿索引给出的候选（同类匹配、域名后缀链、关键词、CIDR）比较，不再两两比较全部规则。
- **测试卫生：** 测试和 `SnapshotRunner.sample()` 的设置改成以路径命名的套件，文件放在各自的临时目录里，随目录删除。按名字命名的套件在进程退出时会被 cfprefsd 写回 `~/Library/Preferences`，删了也会回来。`TestFiles.remove` 删除前先写盘，`AgentStore(persist: false)` 不再写对话，各测试补上清理。
- **慢测试：** `theCountFollowsTheWidthDownAndBackUp` 本身只要 0.75 s。8.1 s 是在等 `PanelRevealTests` 的 `RunLoop.main.run`，后者一口气占住主线程约 6.6 s 等弹簧动画。`pump` 改为每 10 ms 让出一次主线程，断言不变。
- **切页卡顿（未改）：** Time Profiler 显示，每次切页都由 SwiftUI 拆掉旧页、建立并布局新页，在主线程一个事务里完成。去 Requests 约 62 ms，回 Overview 约 107 ms，其中约 26 ms 是 `OverviewCardsLayout` 首次测量卡片（在建卡片的视图列表，不是重复计算）。应用代码只占几个百分点。要消除，得让页面切换时保持挂载，这是结构性改动，按要求只记录证据。

| 项目 | 之前 | 之后 |
| --- | --- | --- |
| 10,000 节点 YAML 导入，主线程最长阻塞 | 738 ms | 9 ms（计时器下限约 8 ms） |
| 10,000 节点 YAML 更新 | 730 ms | 8 ms |
| 1,000 节点 YAML 导入 / base64 链接导入 | 82 / 164 ms | 8 / 8 ms |
| 10,000 条链接被拒绝（CPU） | 395.6 ms | 84.5 ms，且不在主线程 |
| 健康检查，1,000 节点 600 规则 | 689.6 ms | 52.6 ms |
| 健康检查，5,000 节点 | 864.4 ms | 230.2 ms |
| `theCountFollowsTheWidthDownAndBackUp` | 8.06 s | 1.61–1.66 s（10 次） |
| VeerUITests 整个目标 | 8.04–8.06 s | 7.11–7.20 s（10 次） |
| 一次完整测试新增的 `veer-*` 残留 | 36 个目录、69 个 plist | 0（`verify.sh` 前后各 56,825 项，含退出后 10 s） |

`verify.sh` 通过，722 项（41/155/396/130）。未验证：`scripts/snapshots.sh`（无视图改动，`sample()` 只改了设置文件的位置）、macOS 14 虚拟机。`~/Library/Preferences` 里以前留下的约 56,500 个 `veer-*` plist 未删，等用户决定；`snapshots.sh` 的场景辅助函数和 `AppDelegate.makeAgent` 仍用按名字命名的套件，每次截图仍会留下 plist。

新增测试：`theIndexedCheckFindsWhatComparingEveryPairFinds`（1,000 个生成配置，索引版与两两比较版结果完全相同；去掉关键词候选或父后缀候选时都失败，收缩到两条规则）、`ImportLimitTests` 两项、`TestHygieneTests` 三项。测试数 716 → 722。无界面改动，未构建 `dist/Veer.app`。

## 四目标审计第 1 批：回放顺序、GEO 隔离、转义还原与性质测试（2026-12-08，Claude）

依据 `docs/reviews/four-goal-audit.md` 的“Decisions”一节。证据在 `.codex/local/batch1-20261208/`。

- **回放顺序（4.3.1）：** `EditReplay.replay` 仍按 bundle 分别翻译，冲突只影响自己；能翻译的 bundle 按原计划顺序在一次 `PlanApplier.apply` 里一起应用。单独应用就失败的 bundle 先记为冲突并排除。同一提案的规则不再反序。
- **GEO 隔离（4.4）：** `locateGeodata()` 只读 `VEER_GEODATA`，空值视为没有，不再回退到 `~/Library/Application Support/Veer/core`。`AgentStore` 显式传入 `proxy.paths.core`。
- **转义还原（4.3.2）：** 新的 `YAMLEscapeDecoder` 只在双引号标量里还原 `\U` 转义，普通标量、单引号、注释和块标量原样保留。
- **性质测试：** 新增 `Tests/VeerCoreTests/Support/Gen.swift`（种子、深度模式、收缩），以及回放顺序、回放幂等、转义还原语义与可读性的性质测试。撤销/重做留到共享测试支撑之后。

| 项目 | 结果 | 证据 |
| --- | --- | --- |
| 先失败 | 修复前 13 项新测试中 12 项失败 | `before-fix.log` |
| 修复后 | 全部通过；两个其他种子 ×25 深度也通过 | `after-fix.log` |
| `verify.sh` | PASS，716 项（41/155/393/127，原 704，+12） | `verify-after.log` |
| 不读真实数据 | 沙箱拒绝该目录：修复前 4 次读取被拒，修复后 0 次，716 项全过 | `denials-*.txt`、`sandbox-*.log` |

决定（未实施）：附件保留普通网址主机名，含 `user:pass@`、订阅链接模式或已存订阅主机的网址整条隐去，并对齐 SPEC 与 REQUIREMENTS；删除 `migrateLegacy`（及未用的 `RuleSetCounter`），不为凑数删功能，快照脚手架移出 Release；8 项慢测试保留，速度批次查 `theCountFollowsTheWidthDownAndBackUp`；状态机用 Swift Testing 的确定性探索器，不另写 TLA+。无界面改动，未构建 `dist/Veer.app`。

## 设计文档对齐、圆角令牌与两条 lint 规则（2026-12-03，Claude）

零视觉改动：只换成渲染结果相同的令牌，并加静态 lint 门槛。证据在 `.codex/local/tokens-docs-20261203/`。

- **文档：** `SPEC.md` 第 10 节缩成索引，视觉规则只以 `DESIGN_SPEC.md`、`Design/TOKENS.md`、`Design/COMPONENTS.md` 为准，只留 `vtool` 改 SDK 版本和延迟色带两点。`DESIGN_SPEC.md` 的 Materials 和 `PanelRevealStack` 偏离项缩成规则加一句理由，测量数据和放弃的方案移到 `docs/reviews/design-rationale.md`；新增菜单栏、停止与空状态、表单宽度与阅读宽度三节，Motion 写明哪些可用 `Motion.quick`、哪些必须走 `Motion.unlessReduced`；偏离表新增 `LazyPullDown`、`ConnectionsTable`、`StraySidebarItems`。`TOKENS.md` 补齐圆角令牌与“提高对比度”规则；`COMPONENTS.md` 补 `accentCheckbox()`、`ActivityToast`/`ToastView`、`FailurePanel`、`FlowLayout`，修正 `ProfileTile` 位置（`ProfilesSheet`），并把六个一行条目补到五项标准。
- **令牌：** 新增 `Radius.xlarge` 20、`Radius.xxlarge` 24，替换仓库里仅有的三处圆角运算（`floatingPanel`、Agent 输入框、被替换规则的小标签）。`userBubble` 改用 `adaptive(...)`，普通浅色、深色数值不变，新增高对比度两档；`ChartPalette` 在高对比度深色下取深色槽。
- **lint：** `no_literal_radius` 与 `no_shadow_outside_veerui`（均为 error）。现有代码 0 命中；临时加入的 `cornerRadius: 12`、`Radius.large + 2`、`.shadow(radius: 4)` 三处均报 error，已删除。基线未动。
- **`TextFit`：** 只有它自己的测试在用，已删除 `TextFit.swift` 和 `TextFitTests.swift`（4 项测试）。新增 `TokenTests`（3 项）。

| 项目 | 结果 | 证据 |
| --- | --- | --- |
| `verify.sh` | PASS | 格式、lint、构建通过，704 项测试全部通过（41/155/382/126；原 705，VeerUITests −4 +3），`verify.log`。worktree 里先缺 `vendor/mihomo`，一项内核集成测试因此失败（`verify-without-core.log`），链入内核后通过 |
| lint 能拦住违规 | PASS | `lint-clean.log`（0 命中）、`lint-probe.log`（3 个 error） |
| 像素不变 | PASS（离屏渲染） | `ImageRenderer` 2x 渲染新旧表达式逐像素比较，全部 0 差异；正对照（圆角 4 对 5）能测出差异。SDK 声明 `RoundedRectangle` 默认即 `.continuous`，所以 `TurnView` 写明样式不改像素。`userBubble` 与图表色在浅色、深色下数值由 `TokenTests` 锁定 |
| 截图对比 | 不可作证 | 隔离构建的基线与自身重渲染就有 149/288 张不同（玻璃与时序），故不以截图作像素证据；对比文件保留在证据目录 |

未验证（NOT VERIFIED）：高对比度下的新 `userBubble` 和图表色（`NSAppearance(named:)` 拿不到高对比度外观，需要人打开“提高对比度”查看）；macOS 14 虚拟机（外观未变，按规则只需列出）。未构建 `dist/Veer.app`。

## 1.1.0 之后两项修复的验收（2026-11-29，Claude）

对象：订阅节点连接（PR #42）和代理页大量节点性能（PR #43–#45）。被测构建为 `main` `3cd9bfd` 加归档 `macos/dist/builds/2026-11-27-proxies-grid-rows/`，后者由 `5ba3ed1` 构建，此后只改了交接记录。版本 1.1.0（10），可执行文件 `4b411154…10d6`，与 `build.sha256` 和 `dist/Veer.app` 一致，深度严格签名校验通过。内核：`vendor/mihomo -v` 和归档内的 `Resources/bin/mihomo -v` 均为 v1.19.34（go1.27.4）。证据：`.codex/local/acceptance-20261129/`。

**结论：** 隔离环境中未复现以下任一问题：节点连不上、测速无有效结果、速度异常、大列表卡顿。真实订阅仍为 Pending User Acceptance，需用户按下方清单实测。

**版本号冲突：** GitHub 上 1.1.0 的 DMG（摘要 `449f3f5a…2a3a`，与本地 `dist/Veer-1.1.0.dmg` 相同）同样标为 1.1.0（10），但带的是 Mihomo v1.19.29，可执行文件也不同（`50afa205…1d33`）。因此补丁版本必须提升版本号和构建号。本轮未打标签、未发布。

| 项目 | 结果 | 数据与证据 |
| --- | --- | --- |
| `verify.sh` | PASS | 格式、lint、构建通过，705 项测试全部通过（42/155/382/126），`verify.log` |
| 合成订阅导入 | PASS | 本机 HTTP 提供 5 份合成样例，经 Veer 自己的 `SubscriptionFetcher`（直连）和 `ConfigImporter`：Base64 链接、明文链接各 12 个节点（跳过 1 个未知协议，去掉 2 个信息节点、1 个重复）；YAML 节点列表 4 个；Base64 包装的完整 YAML 识别为 `mihomoYAML`。`subscription/harness.out` |
| 内核校验 | PASS | `RuntimeConfig.build` 后用 `MihomoValidator`（v1.19.34，`geodata: nil`）校验，有效样例 4/4 通过，每份 88–95 ms。故意写入字符串布尔值的完整 YAML 被拒，并给出 `'udp' expected type 'bool'`：完整配置按原样保留，这是预期行为 |
| 样例测速与流量 | PASS | 每份样例各起一个隔离客户端内核（端口 28890/28891，无 TUN、未开系统代理），服务端为本机 Mihomo 的入站监听。每个节点经 Veer 的 `MihomoController.testDelay` 测 3 次，再通过混合端口下载 64 MB。SS、VMess TCP/WS、VLESS-TLS、Trojan、Hysteria2、TUIC、SOCKS5、HTTP、AnyTLS 共 10 种协议均 1–3 ms，传输 1.0–2.5 GB/s；QUIC 类（Hy2、TUIC）为 214–236 MB/s，受本机 CPU 限制，并非异常。无人监听的节点和仅作转换的 httpupgrade 节点均返回明确的失败结果。转换字段已核对：`+` 保留，httpupgrade 转为 `ws` 加 `v2ray-http-upgrade`，`obfs=none` 不写入 |
| 打开代理页 | PASS | 3 次，冷启动 127–137 ms，热启动 84–117 ms（9 次），此前为 99–114 ms |
| 全部展开 / 全部收起 | PASS | 3 次 × 3 轮：全部展开 47–107 ms（此前 84–101），全部收起 50–113 ms（此前 98–130）。从 2552、5584、8563 pt 处收起，9/9 次回到第一组 |
| 测速中滚动 | PASS | 2 次 × 3 轮，滚轮持续上下滚动时结果以 120 个/秒到达：每轮 343–346 帧 / 5.8 s（约 59 fps），1–5 次卡顿，合计 37–111 ms。可见节点 100% 显示本轮新值（200/200、244/244、256/256）；结束后 2400/2400 个成员同步 |
| 地图测速 | PASS | 10 轮（全量 3 次 × 2 轮，单项 2 次 × 3 轮）：每轮 315–334 帧 / 5.85–5.88 s（54–57 fps），CPU 11–14%。此前 316–339 帧，即“约 60 fps”的同一区间。每轮地区卡片均更新 |
| 网格与地图切换 | PASS | 2 次 × 4 轮：到地图 68–124 ms，回网格 62–101 ms |
| 停靠 Agent 面板 | PASS（较宽） | 2 次 × 8 次切换，每次卡顿合计 84–368 ms。此前 106–301 ms，优化前 317–392 ms |
| 当前节点易辨认 | PASS | 帧截图：勾号、着色卡片、组标题“→ 节点”，收起后仍可见。辅助功能树：卡片 `AXSelected`，标签为“节点, delay … ms”，组菜单为“Node used by “组””，值为当前节点 |
| 测速结果持续更新 | PASS | 每轮使用不同的值，网格与地图每轮均更新，见上 |
| VoiceOver：组标题 | 已修，实际朗读待验 | 验收时组标题是 `AXButton`，没有 `AXHeading`：macOS 上按钮和容器都会丢掉 `.isHeader`，只有纯文字能成为标题。2026-11-29 修复（`GroupSection.title`）：按钮背后放一段不可见的组名文字作为标题，前面垫一个隐藏的箭头，使标题框落在可见组名上；按钮不变。复测（同一外部辅助功能客户端，`results/fix-ax5/`、`fix-ax7/`）：每组先是 `AXHeading`“组名”，紧接 `AXButton`“收起“组名””；全部收起后 12 组标题都在。实际 VoiceOver“标题”转子待验 |
| VoiceOver：当前节点 | 待验（API 已通过） | 见“当前节点易辨认”。实际朗读未听 |
| Tab 到达滚动后才出现的组 | 待验 | 惰性列表：位于顶部时树中只有第一组的标题，滚到约 8000 pt 只有 Netflix，全部收起后 12 组都在（有 `AXScrollToVisible`）。后台测试窗口不能成为关键窗口（`keyWindow=false`），Tab 无法注入；不激活窗口就无法测，按规则不激活 |
| 空格打开节点菜单 | 待验 | 原因同上。组菜单提供 `AXShowMenu`、`AXPress`（VoiceOver 的 VO-空格可用） |

探针：`.build/probe/acceptance/`，在原探针基础上增加测速中滚动、网格↔地图、每轮不同的测速值、收起后的落点、静帧和外部辅助功能读取；样例与上一轮相同（12 组 × 200 成员，654 个名称），macOS 27.3，1080 × 720，深色，60 Hz。约 27 次启动中有 4 次崩溃：都是 Swift 主执行器检查里的 `EXC_BAD_ACCESS`，栈顶为探针代码（`FrameClock.tick` 两次、注入的 `onAppear` 一次），以及注入合成按键时 SwiftUI 的 `NSViewResponder`（一次）。不能归因于正式代码，原因 NOT VERIFIED。崩溃报告在 `proxies-probe/results/crashes/`。

NOT VERIFIED：真实订阅（见下方清单）、实际 VoiceOver 朗读、全键盘控制、macOS 14 VM、真实网络速度。

**用户实测清单（链接和凭据只留在本机，回报时只写协议、失败阶段、错误信息、耗时）：**

1. 原问题订阅：
   - 确认装的是 `macos/dist/Veer.app`，`Contents/Resources/bin/mihomo -v` 为 v1.19.34。
   - 系统代理保持关闭，更新或重新导入订阅，记下导入提示。
   - 启动内核。
   - 对主策略组测速，按协议记录有延迟、超时、失败的数量。
   - 每种协议挑 2–3 个节点：打开系统代理，访问国内和国外各一个网站，跑一次测速网站，再关闭系统代理。
2. 大订阅：
   - 打开代理页。
   - “全部测速”时滚动整页。
   - 从中部“全部收起”，应回到第一组，再“全部展开”。
   - 确认当前节点是否好找，包括收起后。
   - 测速时切到地图。
   - 停靠和取消停靠 Agent。
3. 无障碍：
   - 开启全键盘控制，Tab 越过第一屏，在组的节点菜单上按空格。
   - 开启 VoiceOver，看转子的“标题”里能否看到各组。
   - 听当前节点是否读出已选中。

补丁版本：隔离验收已就绪，但真实订阅未测，且需先提升版本号和构建号，所以暂不发布。

## 代理页节点多时严重卡顿（2026-11-27，Claude）

来自 `DevMD/ForAgent.md` 的第 1 项，按 Codex 只读审查的五阶段计划。状态：Implemented，Pending User Acceptance。证据：`.codex/local/proxies-perf-20261127/`（README 有方法与前后对照）。

| 阶段 | 内容 | 状态与证据 |
| --- | --- | --- |
| 0 | 基线：隔离探针（样例 12 组 × 200 成员，654 个不同名称，无内核），微基准、打开、测速流、滚动、折叠、切换节点 | Done。地图测速时约 8 fps、主线程 95%，55% 在 `isInfoNode`；网格每 150 ms 重写 `groups`，每轮约 30 次卡顿 |
| 1 | VeerCore：`locate` 合并为每类一个正则加词表（与旧实现 20,035 个名称逐一一致），`Place.flag`/`name` 缓存，`sortedPlaces`，`hasFlag` 不分配数组，`isInfoNode` 预编译加缓存 | Implemented。冷 `locate` 15.5 → 1.8 ms，`isInfoNode` 650×10 180.7 → 14.5 ms |
| 2 | 测速结果写入每个节点的 `NodeDelayCell`，`delays` 不再被观察，`delayRevision` 供地图汇总；`groups` 只在一轮结束时同步；刷新后在后台预热查找 | Implemented。网格测速流 28–31 → 0–4 次卡顿，CPU 1.4 → 0.2–0.4 s |
| 3 | 网格：`LazyPullDown`（AppKit `NSPopUpButton`，打开时才生成）替代各组和概览的 SwiftUI 菜单；外层 `LazyVStack`；组只读自己的折叠、测速状态；节点卡只观察自己的延迟 | Implemented。打开 167–209 → 99–114 ms；单组折叠 50–83 → 21–69 ms；全部展开 119–151 → 84–101 ms。2026-11-27 后续：每组的 `LazyVGrid`（展开全部时量遍所有成员，431–559 ms）改为单层惰性列表，组标题和每行节点各为一项（`SteadyColumns`、`EqualColumnsRow`、`panelSlice`）；展开收起改为直接切换、只转箭头，全部收起后回到第一组 |
| 4 | 地图：地区分组不读延迟，地图只拿数量，地区节点改用惰性 `SteadyGrid`，卡片和汇总跟随 `delayRevision` | Implemented。测速流 ~8 fps → 60 fps、CPU 95% → 8–14%；切换节点 157–160 → 83–95 ms |
| 5 | 测试、复测、审查、交付 | `verify.sh` 通过（见交接记录）；截图 04/05/18/24 中英深浅色 256 张已看；独立设计审查 Major（VoiceOver 读不到菜单标签）已修。按行列表的后续另见交接记录 |

NOT VERIFIED：真实 VoiceOver、全键盘控制（Tab 进入尚未建出的组、空格打开菜单）、macOS 14 VM、真实大订阅的手感、打开后的菜单外观。

## 订阅节点连不上、测速无效、速度极慢；内核升级（2026-11-26，Claude）

来自 `DevMD/ForAgent.md` 的 CRITICAL 项和用户的分阶段计划。状态：Implemented，Pending Network Acceptance。未提交。

| 阶段 | 内容 | 状态与证据 |
| --- | --- | --- |
| 1 | 随附 Mihomo v1.19.29 → v1.19.34（`0455d0d2…`，Go 1.27.4），含 tfo-go、DoH 拨号堆积、HTTP CONNECT 首包和 AnyTLS/Hysteria 修复 | Implemented。`build-mihomo.sh`、`THIRD_PARTY_NOTICES.md` 已更新；`CoreUpdaterTests` 不依赖实际版本 |
| 2 | 订阅 UA 同时含 Clash、ClashMeta、clash.meta、mihomo；分享链接转换修复（`+` 不再变空格，httpupgrade 写成 `ws` + `v2ray-http-upgrade`，各协议的 allowInsecure/insecure、peer、mport、fp、alpn，Hysteria v1 默认带宽，hy2 无密码的 obfs 不写，v2ray-plugin 精确 TLS 与默认 websocket）；Base64 的完整 YAML 识别为 YAML；节点列表里布尔键的 yes/no/on/off 改为布尔 | Implemented。`ShareLinkFixTests`（含每种转换结果的 `mihomo -t`） |
| 3 | 运行时 DNS：Veer 的 DNS 写 `default-nameserver`（223.5.5.5、119.29.29.29）；沿用配置 DNS 时，按域名的 DoH/DoT 且无 `default-nameserver` 则补上，IPv6 关闭时 `dns.ipv6` 改为 false，两条构建路径一致 | Implemented。`RuntimeOverrideTests`、`FastBuildTests`；SPEC §3 已更新 |
| 4 | 验证与交付 | `verify.sh` 和 `VEER_MIHOMO_BIN=… swift test` 各 687 项全部通过；签名构建已替换 `dist/Veer.app`。导入真实问题订阅、测速和开代理后的真实网速需要用户实测 |

## 功能修复与 Liquid Glass 第二阶段（2026-11-20，Codex 接手）

以 `main` 的 `31caaff` 为基线，整合 Claude 和 Codex 的功能修复与应用分流第 1 阶段。侧栏反转修复与功能整合已分别本地提交（`4b9c7a3`、`87fcd79`）。`Verified` 仅用于已经完成相应验收的项目。

**1.1.0 已于 2026-11-23 发布**（[Veer 1.1.0](https://github.com/SpectreAX/veer/releases/tag/macos-v1.1.0)），包含 Liquid Glass 第二阶段的全部范围。待实机核对的项目见下方集成验收和[发布检查清单](RELEASE.md)。

Claude 已补齐左侧栏的隔离动态验收，并完成订阅提示对比度修复及更新状态的隔离交互验收。基线、证据和用户实机清单见 [交接记录](../../.codex/HANDOFF.md)。

| 整合阶段 | 项目 | 状态与证据 |
| --- | --- | --- |
| 0 | 源码、交接、规格与基线 | Implemented。接手时 13 条英文缺失、延迟测试失败。修复前新增两条回归验证，分别复现最末一批测速多等慢节点、被删除的配置被迟到响应重新保存。基线记录在 `.codex/local/takeover-20261120/`。 |
| 1 | 07 配置切换后所有节点超时 | Pending Network Acceptance。Claude 在限流 DNS 的隔离测量为 261/300 → 0/300 超时，见 `LatencyTest` 的记录。本次用 localhost 和随附 Mihomo 验证 A/B 往返、快速切换、测速迟到、拒绝配置与回滚。补上异步结果代际检查。仍需用授权测试配置验证不同协议、Provider 和 DNS 组合。 |
| 1 | 04 分流修改与网页重载 | Pending Network Acceptance。现有域名规则可更新单个热规则集，在其他情况下以 `PUT /configs` 重载。隔离测试确认只关闭命中变更的连接。切换、热规则、应用规则、订阅和设置现共用串行队列。真实网页首次请求、H2/H3 复用与外部 Provider 就绪仍待测。 |
| 1 | 06 Agent 切换节点 | Pending Network Acceptance。Agent 和手动操作调用 `ProxyStore.choose`，使用运行时 API 并读回当前节点。最快候选复用近期结果并可提前返回，整组测速使用完整测试。隔离内核验收中新连接 12/12 使用目标节点。外网验证待做。 |
| 1 | 10 重复订阅 | Pending User Acceptance（2026-11-21，Codex）。多组合并的备份在同一表单保留，统一恢复并反馈结果。故障时保留待恢复副本供重试。合并确认会复查订阅分组、保留项和删除项；分流数据无法读取的副本受保护。通过隔离测试和中英、浅深色的表单视觉验收。已完成原生确认框的隔离键盘与恢复验收，见下方第 10 项。部分恢复失败后的界面和重试已通过隔离实测。实际 VoiceOver、全键盘控制及 macOS 14 待验。 |
| 2 | 03 Agent 主动调查 | Implemented。接续本地规则检索、澄清策略、联网开关和搜索后直连审批的离线用例。真实 AI 工具回合及调用率、准确率、延迟和用量对照尚未验收。 |
| 2 | 02 订阅更新反馈 | Pending User Acceptance（2026-11-20，Claude 端到端隔离验收）。主窗口和管理表单共用状态，显示进度、更新、已应用或失败；失败原因对比度 Major 已关闭（见上一行）。隔离探针 `.build/probe/update/`（bundle `com.yamax.veer.probe.upd`，示例数据，无内核，窗口不激活；测试订阅服务只绑 127.0.0.1，按脚本延迟、失败、成功并记录每次请求；代理端口回退指向无人监听的端口）。由外部辅助功能客户端 `update/axdrive` 按菜单与按钮实际操作（日志 `update/runs/*/ax.txt`，请求 `requests.jsonl`，窗口截图 `runs/A4`、`runs/Z`）：从概览用“代理 → 更新订阅”连点 3 次只发 1 次请求；等待中切到连接页、再打开“管理配置”，状态跟随，任一时刻只出现一次（表单打开时由表单显示）；失败显示原因、“重试”“关闭提示”，均可用；“关闭提示”不发请求、不关表单；再次失败后“重试”恰好多 1 次请求并显示“已更新”，约 3 秒后消失；中文名称为 重试 / 关闭提示 / 表单的 关闭。发现并修复：表单里提示的关闭按钮与表单自己的“关闭”同名，辅助功能按“关闭”会关掉表单（`runs/A`）；提示按钮改名“关闭提示 / Dismiss Message”。设计审查 Critical 0、Major 0（Minor：可改为“关闭这条提示”、英文提示改句首大写，未改）。verify.sh 612 项通过。未验证：前台活动窗口（探针按规则不激活）、Tab 聚焦（按钮在键盘导航关闭时不可聚焦，系统默认）、增强对比度（强制 app 外观不改变 SwiftUI 颜色，数值与普通模式相同，不能作证，`runs/hc-contrast.txt`）、实际 VoiceOver 朗读、macOS 14。 |
| 2 | 02 订阅失败原因对比度（Major） | Implemented，2026-11-20 Claude。`ActivityToast` 失败分支：原因改为主色、标题半粗体，关闭图标改为主色；审查新发现的重试按钮绿色同样不足，新增令牌 `accentOnGlass`（浅色用强调色的增强对比度绿，深色不变），用于重试和 Agent 提示的撤销。隔离截图（`.build/probe/contrast/`，bundle `com.yamax.veer.contrast`，截图模式，窗口不激活，macOS 27.3）：修复前 `before/`，最终 `after4/`，场景 19、19a、新增 19b-toast-undo，中英文、深浅色，长订阅名中间截断、英文原因两行。按 WCAG 2 从实际渲染测量（`measure.swift`，背景取框内最多的颜色，文字取对比最强 2% 像素的中位数，`results*.txt`）：原因 浅 2.53→18.40、深 3.25/3.06→10.17/8.92；关闭 2.53/3.25→18.40/10.17；重试 浅 3.92→6.13、深 5.49/4.81 不变；撤销 6.13/5.49。独立设计审查两轮：第一轮 Major（重试 3.92）已修，第二轮 Critical 0、Major 0，两份文档的绿色说明已补。verify.sh 612 项通过。未验证：活动窗口（深色表单重试 4.81 余量小）、增强对比度渲染、VoiceOver 是否去掉重复提示、键盘 Tab、macOS 14 VM。 |
| 2 | 05 Undo / Redo | Pending User Acceptance（2026-11-21，Codex）。菜单请求按顺序等待内核和节点复选，每次记录结果。默认 `UndoManager` 的同事件连带撤销已修；已有输入分组保留，卡片只撤销对应项。来源配置移除后清理原生撤销项，卡片显示原因。当前对话只显示持久结果，离开对话时主窗口仍显示提示。`verify.sh` 615 项通过，中英、浅深色及三种宽度的隔离截图已复核。独立审查无遗留发现。隔离前台窗口的原生「编辑」菜单通过注入快捷键事件验证分流与输入撤销、重做。实际按键、VoiceOver 朗读、macOS 14 待验收。 |
| 3 | 08 地图与地区测速、09 配置入口 | Pending User Acceptance（2026-11-21，Codex）。地区、策略组和全量测速使用独立范围。隔离 Mihomo 确认地区测速只更新匹配节点，且不改变出口；同名策略组可同时测速。地图只在浮标显示地区名，节点数和最低成功延迟在下方，搜索仅匹配一个地区时直接显示其节点。隔离前台窗口验证内核停止时，原生「代理 → 管理配置」打开一张附着表单，Esc 可关闭。地图点选与拖动、标题配置菜单已完成隔离活动窗口验收。触控板捏合、VoiceOver 实际朗读、macOS 14 仍待实机。 |
| 3 | 窄地图地区浮标 | Pending User Acceptance（2026-11-21，Claude）。浮标按实际渲染宽度（最多 300 pt）限制在地图内，短标签贴近边缘的地区（18i 香港、18g 日本）；比地图宽时居中。新增 `aShortLabelSitsByARegionAtTheMapsEdge`，`verify.sh` 623 项通过；隔离截图 18g、18i 中英、浅深色已看；设计审查无 Critical、Major。本地构建已替换 `macos/dist/Veer.app`（证据 `.codex/local/map-label-20261121/`）。地图实际拖动缩放、VoiceOver、macOS 14 待验收。 |
| 3 | 界面精简与逐层展开 | Pending User Acceptance（五项均已实现）。① 全局文案 Pending User Acceptance（2026-11-21，Claude）：隔离截图审查概览、代理、配置、工具、连接、日志、请求、DNS、Agent、设置、应用分流和引导，常驻界面已经简短，长文案集中在引导、空状态、编辑器、工具副标题和设置脚注。本项只改引导（单页）：第 1 步副标题和两项分流选项说明缩短；第 2、3 步按设计审查两条 Minor 保留主语和“开启后”。保留“链接只保存在这台 Mac 上”“打开系统代理”“替换订阅自带的规则”。`verify.sh` 623 项通过；中英、浅深色、标准与最小窗口截图已看；设计审查 Critical 0、Major 0。同日按用户决定统一命名：所有“问 AI / Ask AI”入口（代理页策略组与节点菜单、建议卡、配置体检、应用分流右键菜单、连接页右键菜单与路由详情）改为“问 Agent / Ask Agent”，应用分流菜单与连接页一致写作“问 Agent：“X”怎么走？”；SPEC、REQUIREMENTS、APP_ROUTING 同步；`verify.sh` 623 项通过，代理页标准、最小和面板旁（只显示图标）、建议卡、连接路由详情中英深浅色截图已看，设计审查 Critical 0、Major 0；右键菜单内容未截图。仍待决定：代理页每组重复的“问 Agent”按钮、连接页“全部进程 / All processes”与“全部应用 / All Apps”两个筛选及大小写、未使用的英文键。② Agent 元信息 Pending User Acceptance（2026-11-21，Claude）：AI 对指令的理解（💡 一行）在修改已应用、撤销、放弃、过期或运行操作完成后收进“来源 · 模型 · 用时 ›”元信息，放在步骤说明之后；待确认的修改和没有修改的回答照常显示（模型把未实测直连等提醒写在这一行）。第一版连待确认也折叠，设计审查两条 Major（待确认时藏起提醒；展开后被“不是模型推理”的说明覆盖），已改。新增 `UnderstandingFoldTests` 5 项与截图场景 09d-agent-applied-meta-open(-narrow)；SPEC 6 节补规则。`verify.sh` 628 项通过；09c、09d、展开态（标准与 860 × 560）、43、24 中英深浅色已看；第二轮设计审查 Critical 0、Major 0。保留 Minor：应用后这一行直接消失、屏幕上不提示元信息里有理解、英文步骤标题大小写不一（原有）。③ 空状态 Pending User Acceptance（2026-11-21，Claude）：对照内核停止（概览、代理、连接、日志）、搜索无结果（网格、地图）和 Agent 新对话。无配置时商店总是转到引导（`ProxyStoreProfiles.swift:131`），页面里的“还没有配置”实际到不了，所以无配置即引导页（第 ① 项已改）。最不清楚的是代理页地图搜索无结果：空世界地图、“0 个地区 · 0 个节点”和图例占满，结果一句在下方且没有返回入口。改为与网格相同的空状态：“没有匹配“X”的节点或地区”（与搜索框“搜索节点或地区”一致，设计审查 Minor 已改）和“清除搜索”；网格的无结果也加“清除搜索”；有结果时地图不变。`StateView` 标题换行后居中（窄窗口里长标题原先左对齐）。新增测试 `onlyASearchThatFindsNothingReplacesTheMap`、截图场景 08f、08g（内核停止）、18m、18n、18o（搜索无结果，标准与 860 × 560 面板旁）。`verify.sh` 629 项通过；中英、浅深色截图已看；设计审查 Critical 0、Major 0。当时发现 `StateView` 的装饰图标进入辅助功能树，已在清除搜索后续项修复。本轮另发现启动前缺少网络影响提示，见下方后续项。④ 编辑器 Pending User Acceptance（2026-11-21，Claude）：对照添加规则、导入、配置的节点 / 我的分流 / 体检、添加应用、应用出口、域名例外与策略组编辑。最抢注意力的是“管理配置 → 配置详情 → 我的分流”：规则选择器下的说明固定描述模板（含 GEOSITE / GEOIP 实现细节），选“订阅自带的规则”时也像在用模板。改为说明跟随选择（`ProfileDetailSheet.routingNote`）：订阅规则时写修改叠在这些规则上，以及“选模板会立即替换这些规则”和模板的分流效果（选择器立即应用，`ProxyStore.setTemplate`，所以切换前仍需看到流量影响）；模板时写效果和修改叠在模板上。去掉实现细节，模板说明由两行变一行（中文）。关闭、勾选、删除确认与冲突提示不变。新增失败态截图场景 20b、20c（订阅刷新后出口消失的修改）和 `RoutingNoteTests` 2 项。`verify.sh` 631 项通过；中英、浅深色截图已看（表单固定 560 × 520，标准与窄窗口相同）；设计审查 Critical 0、Major 0，Minor 已改 1（注释位置）。保留：“规则 / Rule”单数、空状态时“下面的修改”、冲突提示“新内容”含义不清（均为原有）。键盘焦点未实测（控件未变）。⑤ 工具与设置 Pending User Acceptance（2026-11-21，Claude）：对照工具各行副标题（已是一行，未改）与设置各分组脚注。重复最多的是“设置 → 代理 → 内核”：七行下方一段 280 字脚注混写端口重启、其他设置立即生效、按进程匹配和 QUIC，局域网开关的暴露范围却没写。去掉脚注，需要说明的行改用原生两行标签（TextField / Toggle 的第二个 Text）：代理端口（HTTP 和 SOCKS 共用，修改后重新启动内核生效）、允许局域网设备连接（同一网络里的设备可以把这台 Mac 当作代理，新写明）、按进程匹配、禁用 QUIC；IPv6、断开旧连接、日志级别不变。截图场景 14 由 520 × 300（被裁切、脚注从未可见）改为实际宽度 560、高 680，新增 14c 端口无效的校验态。`verify.sh` 631 项通过；中英、浅深色截图已看（设置窗口固定 560 宽，无窄尺寸）；设计审查 Critical 0、Major 0，Minor 已改 1（英文端口说明改为一句）。保留：未使用的旧英文键“HTTP 和 SOCKS 共用这个端口。…允许局域网连接后…”（原有）；TUN 两段脚注未动。未验证：VoiceOver 是否把第二行并入标签、Tab 键顺序、macOS 14。**本轮五项剩余验收：** 全部 Pending User Acceptance，均只在 macOS 27.3 隔离截图与 `verify.sh` 中验证。① 引导：VoiceOver 朗读新文案。② Agent 元信息：窄窗口展开收起、长说明显示和辅助功能状态已在隔离窗口验证。完整键盘控制、实际 VoiceOver 与真实 AI 回合待验。③ 空状态：隔离活动窗口已验证清除后焦点、重新输入与辅助功能树顺序。VoiceOver 实际朗读、转子与纯键盘激活待验。④ 编辑器：键盘焦点、VoiceOver 朗读选择器后的说明、活动窗口实时切换模板。⑤ 设置：VoiceOver 两行标签、Tab 顺序。共同：活动窗口外观、macOS 14 VM。启动与重试提示见下方后续项。 |
| 3 | 启动与重试的网络影响提示 | Pending User Acceptance（2026-11-21，Codex）。代理、连接、日志与请求页会在启动或重试前按设置说明系统代理、TUN 和失败回退。新增两项回归，最终 `verify.sh` 633 项通过。中英文、浅深色、窄／标准／宽窗口的隔离截图已检查。独立初审发现浅色对比度 3.95:1，改为主要文本色后浅色 14.94:1、深色 12.27:1，复审无 Critical 或 Major。已替换本地签名构建 `2026-11-21-start-impact`。键盘、VoiceOver、真实启动与回退及 macOS 14 待验收。 |
| 3 | 清除搜索后的焦点与辅助功能 | Pending User Acceptance（2026-11-21，Codex）。隔离活动窗口复现 Tab 离开后清除搜索会丢失下一次输入。网格、地图及工具栏清除按钮现在把焦点放回搜索框，Esc 仍清空并离开。辅助功能树中无结果文本是标题，后接“清除搜索”，装饰图标已隐藏。修复后实测可直接输入新查询。中英文、浅深色、标准及 860 × 560 停靠 Agent 的截图已看，设计复审无 Critical 或 Major。`verify.sh` 633 项通过，已替换签名构建 `2026-11-21-search-focus`。VoiceOver 实际朗读、转子、完整键盘控制下的纯键盘激活与 macOS 14 待验收。 |
| 3 | Agent 元信息交互验收 | Pending User Acceptance（2026-11-21，Codex）。改用系统折叠控件，辅助功能树报告展开状态。提高元信息、步骤说明及模型理解的对比度。隔离活动窗口实测 860 × 560 展开长说明时折叠入口仍在工具栏下方，可原地收起。待确认的修改继续显示理解。中英文、浅深色、标准与最窄窗口截图已看，独立复审无 Critical 或 Major。`verify.sh` 633 项通过，已替换本地签名构建 `2026-11-21-agent-meta-focus`。完整键盘控制、实际 VoiceOver、真实 AI 回合与 macOS 14 待验。 |
| 3 | 我的分流规则来源集成验收 | Pending User Acceptance（2026-11-21，Codex 实现，Claude 验收）。Codex 修复：内核停止时切换规则来源会清空已构建配置，修改的冲突提示随之消失；现在该页在后台重放修改并显示失败原因，选择器改名“规则来源”，说明改为主色。Claude 新增截图场景 20d（停止时刚切换、尚无配置），确认冲突提示恢复。`verify.sh` 634 项通过；12、20、20b、20c、20d 中英、浅深色已看（表单固定 560 × 520）。外部辅助功能客户端读取朗读顺序：标题、节点 / 我的分流 / 体检、“规则来源”、选择器及当前值、说明、每项修改（启用、名称、删除、来源、时间、冲突提示）、关闭。本机“全键盘控制”关闭时 Tab 只进入修改列表，选择器、分段与关闭需开启该设置（系统默认），关闭为默认按钮。设计审查 Critical 0、Major 0。保留 Minor：后台重放无进度、迟到的提示无朗读通知、两页说明颜色不一、英文选项大小写不一（原有）、失败徽章无截图。未验证：VoiceOver 实际朗读及“规则来源”是否与选择器关联、全键盘控制开启时的操作、活动窗口实时切换、macOS 14。另发现：截图模式仍以真实数据建立主窗口（`AppDelegate.store = ProxyStore()`，只跳过 `launch()`），未启动内核或代理，待单独处理。 |
| 3 | 截图模式不碰真实数据 | Implemented（2026-11-21，Claude）。之前截图模式仍用 `ProxyStore()` 在真实数据目录上建 App 自己的 Store，SwiftUI 的主窗口因此显示真实配置名，并共用真实的 defaults。现在 `AppDelegate.makeStore` / `makeAgent` 在设置 `VEER_SNAPSHOT_DIR` 时改用临时目录里的空示例 Store（独立 defaults、无内核、系统代理为空操作），Agent 用独立 defaults、文件密钥且不读取对话；主窗口只显示示例的导入引导。新测试 `SnapshotRunTests.aSnapshotRunBuildsTheAppsStoresOnThrowawayData`（只构建截图分支）。`verify.sh` 通过 635 项（36/151/353/95）。`.codex/scripts/snapshots.sh` 按 01,04,06,12,14,20d 分别渲染改动前（临时副本还原两行）和改动后，中英、深浅各 48 张，逐像素比较：84 张相同，其余差异只来自时间（“1 秒前”/“刚刚”）、启动转圈的相位、光标闪烁和工具栏玻璃的不可见差别（`crops/`）。改动后运行中用辅助功能读取进程窗口：主窗口“Veer”只有第 1 步导入引导，另一个窗口是示例场景 06，没有真实配置名。证据 `.codex/local/snapshot-isolation-20261121/`。Codex 补齐偏好隔离：截图脚本在临时副本构建前改用 `com.yamax.veer.snapshots`。常规脚本已渲染英文浅色 06 场景，查看配置列表确认显示两条示例配置。截图包签名通过，正式 App 的可执行文件、Info.plist 与偏好摘要在前后相符。证据 `.codex/local/snapshot-preferences-20261121/`。未提交。 |
| 3 | 设置 → 代理 → 内核验收与端口保存 | Pending User Acceptance（2026-11-21，Claude）。隔离探针（bundle `com.yamax.veer.probe.settings`，样例存储，内核停止，窗口不激活，经真实输入框逐字输入）复现缺陷：端口每按一键、只要合法就保存，输入 65536 时在第 4 位保存了 6553，输入 123456 保存了 12345。修复：只在结束编辑时保存合法端口（回车、离开输入框、设置窗口不再是主窗口、关闭面板）；清空后恢复为已保存端口；非法内容回车时保留提示，离开后恢复。`ProxySettings.port(from:)`、`textAfterEdit` 与 `ProxyPortEntryTests` 3 项。修复后同一探针中英两轮：逐字输入从不改变已保存端口；abc、80、65536、123456、空均保留；回车 8899、离开 9090 保存；全程系统代理、TUN 关闭，样例内核停止。外部辅助功能树：标签 → 控件 → 第二行说明 → 警告，每个控件的 AXTitleUIElement 是自己的标签；全键盘控制关闭时 Tab 只到端口输入框。`verify.sh` 635+3 = 638 项通过；14、14c 中英、浅深色截图已看（设置窗口固定 560 宽）。设计审查：Major 1（点开关不会结束端口编辑，主窗口重启会用旧端口）已修，加入“离开窗口”保存。保留 Minor：英文端口说明折两行、警告未与输入框关联、退出应用时编辑中的端口可能丢失。Codex 在 macOS 27.3 的英文活动窗口补验：输入 9091 时仍保存 7890，切到主窗口才保存 9091。输入 65536 显示范围提示，切走再返回后恢复 9091 并清除提示。全键盘控制、VoiceOver 实际朗读、编辑途中退出，以及 macOS 14 尚待验收。 |
| 3 | 地图实时交互验收 | Pending User Acceptance（2026-11-21，Claude）。隔离探针 `com.yamax.veer.probe.map`（运行中的样例存储，无内核，经 Launch Services 启动为活动主窗口，macOS 27.3），在应用自身的事件路径合成点击和拖动，副本中的只读钩子记录视口、地图位置和每次点击解析出的地区，每步截图并由外部辅助功能客户端读取。1080 × 720 与 860 × 560（Agent 停靠，地图 200 × 78）两种尺寸：点日本放大；拖动后选择保持、不产生点击；在移动后的位置点香港（小地区标记）命中；“显示整张地图”复位；再点日本；点空白海面解析为无地区并复位；点美国放大，拖动后在新位置点美国仍命中。每步地区卡片、节点列表、地区网格高亮与轮廓、浮标一致；复位后回到当前节点所在地区（日本，设计如此）。发现并修复：窄窗口拖动后日本浮标被“显示整张地图”按钮压住。`MapCalloutLayout` 在放大时避开按钮所在角落（40 × 32）：先换到地区另一侧，再放到按钮下方（仍在地区上方），最后才放到按钮左侧；第一版只往左移，盖住了香港标记，设计审查 Major，已按建议改正并复验。新增测试 `theLabelKeepsClearOfShowWholeMap`。`verify.sh` 639 项通过；地图截图场景 18* 中英、浅深色已看（整图状态不受影响）。设计审查第二轮 Major 关闭；保留 Minor：按钮下方一行区域时仍可能退到左侧、窄地图底部浮标被裁（原有）。未验证：捏合缩放（无法合成，视口只由点地区放大）、放大后的深色外观、键盘与 VoiceOver、macOS 14。 |
| 3 | 地图键盘、辅助功能与深色放大验收 | Pending User Acceptance（2026-11-21，Claude）。活动隔离探针 `com.yamax.veer.probe.map`（样例存储，无内核，macOS 27.3），合成按键与点击经应用自身事件路径。键盘（本机“全键盘控制”关闭，不改系统设置）：Tab 在侧栏与搜索框间循环；输入地区名会选中该地区（Japan、Hong Kong），Esc 清空搜索并把焦点交给窗口，之后 Tab 照常循环；无结果搜索后 Esc 同样。地区卡片与“显示整张地图”在全键盘控制关闭时无法用 Tab 到达，按系统默认；合成的 ⌘A 事件不被当作快捷键，但“编辑 → 全选”生效。辅助功能树（外部客户端）：选中地区卡片 `selected=true`；放大时“显示整张地图 / Show Whole Map”为按钮，复位后消失。修复：地区卡片朗读原为“🇯🇵 Japan, 2, 92 ms”，现为“日本，2 个节点，最低延迟 92 ms / Japan, nodes: 2, best delay: 92 ms”，未测速读作“未测速 / Not tested”，不读旗帜（地图的值共用同一说明）；深色 860 × 560 停靠窄地图中地区靠下时浮标被地图底边裁切（中英文），浮标现在上下都保持在地图内。新增测试 3 项。深色 1080 × 720 与 860 × 560、中英文的放大与拖动：浮标清晰、不遮挡复位按钮，选中轮廓为亮绿描边，点击和拖动结果与浅色一致。`verify.sh` 641 项通过（同日一次运行中 VeerCore 的 `aChoiceStopsOnceNoRunningTestCanBeatTheBest` 以 321 ms 超过 300 ms 计时阈值，未改测试，单独重跑通过）。设计审查 Critical 0、Major 0。保留 Minor：地图容器的值未出现在辅助功能树、“显示整张地图”的提示与名称相同、浮标仍可能轻触小地区标记。未验证：VoiceOver 实际朗读、全键盘控制开启时的地区卡片与复位按钮焦点及复位后焦点去向、真实 ⌘A 按键、捏合、macOS 14。 |
| 3 | 09 标题配置菜单验收 | Pending User Acceptance（2026-11-21，Claude）。活动隔离探针 `com.yamax.veer.probe.profilemenu`（内核停止的样例存储：长名订阅带配额、本地配置；macOS 27.3），外部驱动经辅助功能 API 读写，按键只发给探针进程。1080 × 720 与 860 × 560（Agent 停靠），中英文各一轮：从菜单选本地配置（AXPress），再打开菜单用 ↓（跳过“使用的配置”分组标题）和回车切回订阅；标题按钮的值与提示随当前配置变为全名，勾选项跟随，订阅时有“已用 60.0 GB / 200 GB”和“更新订阅”，本地配置时两者都不出现；更新项未执行。860 × 560 标题截断为“我的机场 · 高速…”，菜单、按钮值和提示仍是全名。“管理配置…”在同一窗口打开一张表单（AXSheet 1），Esc 关闭，窗口数不变。全程存储 phase=stopped、系统代理与 TUN 关闭。修复：英文“更新订阅”由“Update subscription”改为标题式大写“Update Subscription”（菜单项、代理菜单、失败面板按钮、管理配置里的更新按钮朗读名共用）；失败面板 03b、03c、07 英文浅深色截图已看。`verify.sh` 641 项通过（与截图构建分开；本轮延迟测试未再失败，但 VeerCore 套件耗时 17 s，机器较忙）。设计审查无发现。两次作废的运行留作记录：探针未成为活动应用（驱动随后加入活动检查，未按下任何菜单项）、旧驱动误读菜单栏菜单。未验证：VoiceOver 实际朗读、全键盘控制开启时的 Tab 顺序、菜单栏“代理”菜单的新文字截图、真实下载更新、macOS 14。 |
| 3 | 10 重复订阅合并确认与恢复验收 | Pending User Acceptance（2026-11-22，Claude）。活动隔离探针 `com.yamax.veer.probe.merge`（临时样例存储，内核停止；同一订阅链接的两份副本），外部驱动经辅助功能 API，按键只发给探针进程；中英文。确认框标题“合并重复的配置？ / Merge duplicate profiles?”，默认按钮“合并 / Merge”，取消按钮“取消 / Cancel”；初始焦点是警告框本身（全键盘控制关闭）。Esc 只关闭确认框，管理表单与三份配置保留，焦点回到表单；Return 执行合并（默认按钮，设计审查认可：由“合并…”主动发起、可在表单内恢复、取消不是默认）。辅助功能按下与进程内点击两种方式各合并一次再“恢复副本”：被删副本恢复后 ID 不变，当前配置 ID 始终不变，提示“可恢复 1 份已合并的副本 / Copies available to restore (1)”与“已恢复 1 份副本。/ Copies restored (1).”，表单保持为主窗口；辅助功能取消后 Esc 关闭管理表单，焦点到侧栏。有独立分流修改的样例：“合并…”禁用并显示“这些副本有自己的“我的分流”修改……”，无破坏性操作。修复（设计审查 Major）：确认框只写保留项和数量，没有写要删除哪份；现在列出被删副本的名称（`ProfilesSheet.mergeMessage`）。另补：合并成功后向 VoiceOver 播报可恢复数量（原先只播报恢复结果）。新增 `MergeMessageTests` 2 项；`verify.sh` 643 项通过；新文案中英、浅深色确认框截图已看。探针残留：六个旧探针进程在带表单时退出卡住，已用 SIGTERM 结束（均为样例），探针改为直接退出。保留 Minor：表单默认按钮“关闭”在合并后再按一次 Return 会关闭表单并失去恢复机会（确认框已说明）、“恢复副本”不在“编辑 → 撤销”。未验证：VoiceOver 实际朗读（含新播报）、全键盘控制开启时 Tab 到“取消”、合并或恢复失败状态的截图、macOS 14。 |
| 3 | 10 合并后误关保护与部分恢复重试 | Pending User Acceptance（2026-11-22，Claude）。活动隔离探针 `com.yamax.veer.probe.merge`（临时样例存储，内核停止；同一订阅链接三份配置，合并移除两份）。复现：Return 确认合并后紧接着再按一次 Return，触发管理表单默认的“关闭”，表单和“恢复副本”一起消失。修复（`ProfilesSheet.closeIsDefault`）：有待恢复副本时“关闭”不再是默认按钮、不再用主样式，仍可点击；没有待恢复副本时恢复为默认按钮。确认框里 Return 仍执行合并。复验（中英各一轮）：合并后额外 Return 表单保留，“可恢复 2 份已合并的副本 / Copies available to restore (2)”，焦点在表单；待恢复时点“关闭”可关闭；无待恢复时 Return 关闭表单，焦点到侧栏。部分恢复：仿照 `SubscriptionImportTests` 在临时存储里用目录占住一份副本的 YAML 路径，“恢复副本”恢复另一份（ID 不变），失败项留在表单，提示“已恢复 1 份副本。”与“有 1 份副本未能恢复。你可以重试。/ Couldn't restore all copies (1 left). You can try again.”，剩余数量 1；解除占位后重试只恢复失败项，ID 不变；当前配置 ID 全程不变。新增测试 1 项；`verify.sh` 644 项通过；设计审查无 Critical、Major，认可待恢复时不设默认按钮（不应把“恢复副本”设为默认）。保留 Minor：部分恢复时成功与失败两行提示较啰嗦且未说明失败原因、失败提示图标不是橙色、同样结果的重试失败不会再次播报、⌘Z 不能恢复副本（可能撤销表单后面的分流修改，未验证）。未验证：VoiceOver 实际朗读、全键盘控制开启时的 Tab 顺序、表单打开时 ⌘Z、macOS 14（关闭按钮外观随状态变化）。 |
| 3 | 10 管理配置打开时的撤销与重做 | Verified in isolated probe（2026-11-22，Claude）；无代码改动。活动隔离探针 `com.yamax.veer.probe.undo2`（临时样例存储，内核停止，三份同链接配置），外部驱动读编辑菜单，⌘Z / ⇧⌘Z 只发给探针进程；中英文各一轮。表单关闭时：一项样例应用分流修改（Google Chrome → DIRECT，登记在主窗口撤销栈，动作名“修改应用规则 / Change App Rule”）可撤销、重做，分流数据随之变化。管理配置打开（未合并）与合并后有待恢复副本时：编辑菜单“撤销 / 重做”均为禁用，⌘Z、⇧⌘Z 不改变分流数据、配置 ID、当前配置或待恢复数量；表单窗口用自己的撤销管理器（与主窗口不同）。用“恢复副本”恢复后关闭表单，主窗口撤销栈原样保留，⌘Z、⇧⌘Z 再次撤销、重做该修改。系统代理与 TUN 全程关闭。此前审查提出的“⌘Z 可能撤销表单后面的分流修改”不成立，无需修复。未验证：VoiceOver 实际朗读、表单内文本框的编辑撤销（管理配置表单没有文本框）、macOS 14。 |
| 4 | 01 左栏与布局动画 | Pending Visual Acceptance（2026-11-20，Claude）。隔离探针 `.build/probe/sidebar/`（bundle `com.yamax.veer.probe.sb*`，当前源码，样例数据，无内核，窗口不激活）录制慢速线性 2 秒与生产速度的首次展开（启动时隐藏）、首次收起、连续开关和 1 秒处折返，帧与几何在 `.build/probe/frames/sb*`、`sidebar/geom-*.txt`。复现：860 宽概览展开到第 28→29 帧时卡片由三列整体跳成上下排列（生产速度第 07→08 帧）。原因：只有 Agent 面板发出 `PanelMotion`，左栏动画期间响应式布局当成静止缩放，越过 720pt 断点就整体换排。修复：`SidebarMotion` 在分栏开始移动前把左栏宽度变化作为 `PanelMotion` 交给页面。修复后同场景每帧约 10px 连续过渡，折返沿同路回到起点，首次展开从第一帧开始动画，标题胶囊随左栏边缘连续移动并在按钮右侧停住；代理网格（860 宽保持三列）、连接表（列宽不变，左缘逐帧跟随）、地图和停靠面板的概览均连续。已知限制：地图地区网格 2→3 列时有一张卡片在行内从邻卡下方穿过（`ArrangementBlend` 原有限制，Agent 面板同样存在），记入 COMPONENTS。设计审查（2026-11-20）：Critical 0、Major 0；Minor 已修两项：`SteadyGrid` / `SteadyChoice` 中途折返时按中间宽度重算、可能换列两次，改为沿用动作开始时的选择（新增 `aChoiceHoldsThroughAReversal`，旧代码失败、修复后通过）；DESIGN_SPEC 缺句号。保留：地图地区卡片穿过（已记录）、左栏与 Agent 面板同时移动不区分（需 0.22 秒内两次操作）。verify.sh 612 项通过（36/149/353/74）。剩余验收（同日，探针 `sbslow2` / `sbfast2`，当前 612 项源码）：浅色 860 宽首次展开（启动时隐藏）、收起、1 秒处折返逐帧连续，标题胶囊无跳变（`frames/light-first-ov860`、`light-rev-ov860`）；代理页 1030 宽（展开 4 列、收起静止 5 列，确实跨断点）真实折返两次全程保持 4 列，修复前构建 `sbslowfix` 折返后 4→3 共 33 帧再回 4，复核问题属实且已修（`frames/sbslow2-grid-rev1030`、`sbslowfix-grid-rev1030`，计数 `sidebar/tiles.py`）；Agent 独立窗口打开时（presentation=detached）切换左栏连续（`frames/sbslow2-detached-860`）；减弱动态效果路径（按钮传入 reduceMotion）切换后第一帧即最终布局、无动画帧（`frames/sbfast2-reduce-860`）；外部辅助功能客户端（与 VoiceOver 同一 AX 接口，`sidebar/axclient.swift`，结果 `sidebar/axclient-en.txt`）：按钮 AXButton，描述“Hide Sidebar / Show Sidebar”随状态变化，AXPress 可开关，侧栏列表 7 行随之出现和消失；菜单“Hide Sidebar”快捷键 ⌃⌘S。需要用户：系统“减弱动态效果”开启后实际切换、“键盘导航”开启后 Tab 聚焦与空格开关和焦点环、真实 VoiceOver 朗读、活动窗口下菜单可用、macOS 14 VM。未验证：活动窗口、真实拖动手感、帧时间与 GPU、独立 Agent 窗口同时开关、macOS 14。 |
| 4 | 01 左栏活动窗口复验（2026-11-22，Claude） | Verified in isolated active window；无代码改动。隔离探针 `com.yamax.veer.probe.sidebarlive`（当前源码的真实 `Window` 场景与命令，样例存储，内核停止，系统代理与 TUN 关闭，正常动画速度），活动主窗口，英文。三种入口：标题栏按钮（辅助功能按下，即按钮自身动作）、“显示”菜单项（经辅助功能打开菜单并选择）、⌃⌘S（真实按键事件只发给探针进程）。860 pt 概览、1030 pt 代理网格、1030 pt 停靠 Agent 三个场景，每个入口展开与收起均约 190–200 ms、11–14 帧，同一过渡；按钮名称与菜单项（带 ⌘S）随状态在 Show Sidebar / Hide Sidebar 间切换；帮助菜单只有反馈和 Veer Help，没有第二个侧栏开关；全部菜单中只有“显示 → 边栏”带 ⌃⌘S。首次展开（启动时隐藏）、收起、110 ms 处折返（⌃⌘S 与按钮各一次）逐帧截图：标题胶囊随左栏边缘逐帧移动、无跳位；1030 网格折返全程保持 4 列，没有换列两次。观察：折返时宽度约停 40 ms 再反向（新一段缓入从零速度开始），无跳变；一次采样读到 180 的分栏宽度但同帧画面没有左栏，属布局值先于绘制，未见闪现。未验证：真实指针点击（发给进程的点击到不了标题栏按钮，按钮路径以辅助功能按下代替）、系统“减弱动态效果”、全键盘控制、VoiceOver 实际朗读、中文界面、macOS 14。 |
| 1 | 最快节点提前取消回归测试稳定化 | Implemented（2026-11-22，Claude），仅改测试。`LatencyTestTests.aChoiceStopsOnceNoRunningTestCanBeatTheBest` 原用 300 ms 墙钟上限，曾在结果全对时以 321 ms 失败；生产逻辑无缺陷（无可胜出者时立即停止并取消其余探测）。改为按可观察结果判定：慢探测各需 2 s 才有自己的结果，测试要求只有 fast 得出结果（measured 10）、slow 与两个 hole 在运行中被取消、结果与回报均为 cancelled；整体由不等待被测任务的硬上限（10 s）兜底。保留 `theLastBatchCanStopWithoutAnotherProbeFinishing`（最后一批自行唤醒）。反证：临时关闭 `LatencyTest` 的提前停止，两项测试都失败（aChoice 2.0 s 内 4 处、theLastBatch 1.0 s）；上限临时改为 500 ms 时在 0.52 s 以明确信息失败；生产文件已与临时修改前的副本逐字节比对恢复（两文件均为未跟踪的工作区文件）。两项测试连续 50 次全部通过（aChoice 11–13 ms，theLastBatch 100–105 ms）；完整 `verify.sh` 单独跑 3 次，aChoice 在负载下耗时 0.24 / 0.39 / 0.32 s 均通过（旧 300 ms 上限下后两次会失败），第 1、3 次全部 644 项通过。第 2 次失败在无关的 `ProfileSwitchTests`（随附 Mihomo 本地集成，等待 20 s 超时）；单独重跑该套件 3 次中 1 次失败于同套件另一项，记为待处理的间歇性问题。 |
| 1 | 配置切换测试间歇性 20 秒超时 | Implemented（2026-11-22，Claude），含产品修复与本地交付。给 `ProfileSwitchTests` 的等待点加阶段名（启动与首次测速、切换到某配置及其测速），超时时记录内核阶段、切换目标、策略组、进行中的测速、每个节点结果、启动报告、控制器能否连上、规则集与节点列表状态、隧道探测、内核日志末尾，以及启动 1 秒时两个端口在套接字表中的情况。复现：与同文件 `RoutingChangeTests` 并行跑时多轮出现失败（如 20 次中 5 次、25 次中 2 次），全部卡在“启动与首次测速”：phase=starting、没有策略组、控制器连不上，内核日志对混合端口和控制器端口都报 address already in use；`--no-parallel` 30 次全过。原因：端口先绑 0 取得再释放（`Ports.free()` 给控制器、测试的 `freePort()` 给混合端口），取到的是系统临时端口段（本机 49152–65535，不随机化）；释放后到内核绑定之前，另一套件新开的回环监听或连接会拿到同一端口。草稿实验中新开 `NWListener` 在 200 次里 105 次拿到刚取得的端口。这是测试并行暴露出的产品缺陷：控制器端口被占时内核照常运行却没有控制器，启动要等满 60 秒并给出误导的“可能正在下载 GeoIP 数据”。修复：`Ports.free()` 改为在临时端口段以下的 20000–39999 中随机挑选当前可绑定的端口（几十次都不行才退回旧做法），测试的 `freePort()` 用同一函数。新增 `PortsTests`：取到的端口不在系统临时端口段内、在保留段内且可绑定；占用中的端口不可绑定。反证：临时让 `free()` 走旧做法，测试失败；已逐字节恢复。保留每个节点得到结果、旧配置结果不写进新配置的断言不变。修复后两个套件并行连续 25 次全过（各约 10.6 s）；完整 `verify.sh` 单独 3 次全过（646 项，36/153/353/104）。随后把 `Ports` 移到 `VeerCore`，规则集计数用的临时内核（`RuleSetCounter.freePort()`）也改用同一取端口方式，并加测试（临时改回旧做法时失败）；此后四个相关套件并行 25 次全过，完整 `verify.sh` 3 次全过（647 项，36/151/356/104）。签名构建 `2026-11-22-port-pick-2` 已替换本地 App。 |
| 1 | 内核端口冲突的启动提示 | Implemented（2026-11-22，Claude），含产品修复与本地交付。复现（真实 `ProxyStore` 与随附 Mihomo，回环样例，系统代理与 TUN 关闭）：控制器端口被占用时内核照常运行、混合端口正常监听、日志报 `External controller listen error … address already in use`，启动等满约 64 秒后显示“可能正在下载 GeoIP 数据”，且超时路径留下热规则集；混合端口在启动预检之后、内核绑定之前被占用时，页面直接显示运行中（端口实际属于另一个程序）。修复：就绪等待每轮读取内核日志，发现控制器或混合端口 `bind: address already in use` 立即停止，并在判定就绪前再查一次（内核先绑代理端口再绑控制器）；就绪探测的 `/version` 请求限 2 秒，防止占用端口的程序只接受不应答；失败启动统一清理进程、控制器、访问信息、运行端口、热规则集与 TUN 标记（60 秒超时路径同样清理）。新文案（控制端口）：“内核的控制端口 N 被其他程序占用，启动已停止。重试时会换一个端口。”／“The core's control port N is used by another app, so the start was stopped. Trying again picks a different port.”；混合端口沿用原有提示。正常的慢规则集与 Provider 等待保留：新增回环慢规则集（3 秒）测试，启动等到规则集后才运行；临时跳过 Provider 等待时该测试失败（0.16 秒即就绪）。新增 `StartPortConflictTests`（控制端口占用约 2 秒失败、进程退出、释放后重新启动成功；混合端口晚占用给出端口提示且可重新启动；预检占用立即失败；慢规则集）与 `PortConflictLogTests`；修复前前两项失败。相关四个套件并行 10 次全过；完整 `verify.sh` 3 次全过（654 tests each, 36/151/356/111）。中英文、浅深色、标准与最小窗口失败界面已看截图，设计复审无 Critical/Major，Minor（中文提示对应“重试”按钮）已改。签名构建已替换本地 App。 |
| 1 | 规则集计数器的控制端口冲突 | Implemented（2026-11-22，Claude）。说明：`RuleSetCounter` 目前在 App 源码中没有调用方（只有测试使用），此问题不影响现有界面。复现（随附 Mihomo，回环规则集服务，占住计数短时内核选中的控制端口）：计数等 20.5 秒后把下载集报为“超过 15 秒仍未下载完成”；内联与本地集结果保留，短时内核与临时目录已清理。修复：把内核日志里“该端口 `bind: address already in use`”的识别提到 `VeerCore` 的 `Ports.listenFailed(on:in:)`，应用启动与计数器共用（只认选中端口的监听错误，Provider 日志和其他端口不算）；计数器每轮先查日志，发现冲突立即对未计数的集报“内置 Mihomo 的控制端口 N 被其他程序占用，未能计数。请重试。”（英文已加），已有结果保留；`/providers/rules` 轮询请求限 2 秒。新增回环测试：正常计数（2 条，且不留进程和临时目录）、慢规则集（3 秒后才返回仍计数）、控制端口占用约 2 秒报冲突并保留内联与本地结果、释放后重试计数成功；`Ports.listenFailed` 单元测试。修复前占用测试失败（20.5 秒，下载超时文案）。相关测试重复 10 次全过；完整 `verify.sh` 3 次全过（658 tests each, 36/151/360/111）。新文案目前没有界面显示，未做截图与设计复审。签名构建已替换本地 App。 |
| 3 | 设置 → 代理 → 内核：编辑端口时直接退出 | Verified in isolated active app（2026-11-22，Claude）；无代码改动、无新构建。隔离探针 `com.yamax.veer.probe.quitedit`（当前源码，App 自己的场景与退出路径，`applicationWillTerminate` 照常执行；固定的临时存储与独立 defaults 域，重开后可读；无内核、系统代理为空操作、不注册快捷键与更新），活动窗口，macOS 27.3。每例先用 Return 存入 8899，再输入新值且保持输入框焦点，然后退出并重开读取。合法端口：⌘Q（7 次）、应用菜单“退出 Veer”（7 次）、Apple 事件退出（1 次），中英文，均在退出后保存并在重开的设置里显示新端口；输入期间始终保持 8899（未逐字保存）。超范围 70000 与清空：⌘Q 与菜单退出（中英文）均保持 8899，重开后输入框显示 8899。Return 与切到主窗口（中英文）立即保存，退出重开后保持。观察：退出时合法值在 `applicationWillTerminate` 之后才写入（窗口在退出过程中失去焦点或关闭时触发保存），15 次全部写入，未见丢失；这是依赖 SwiftUI 退出顺序的时机，记为风险而非缺陷。未验证：强制退出或崩溃、退出时 Settings 不是当前窗口但仍在编辑、全键盘控制、VoiceOver 实际朗读、macOS 14。 |
| 5 | Liquid Glass 第二阶段 | 全部纳入 1.1.0。十个方面均已完成首轮改进并交付（至设计系统 ①）。已随 1.1.0 发布（见下方第 6 阶段）。剩余为各项列出的实机核对（全键盘控制、VoiceOver、减弱动态效果、macOS 14 等）。 |
| 5 | 第二阶段 · 编辑器控件 ① | Claude 实现域名例外的无效输入提示，以及策略组名称长度校验与表单布局修复。Codex 复核并修正两处浅色提示的文字对比度（3.90:1 → 14.13:1，深色至少 10.35:1）。macOS 27.3 中英浅深 12 张隔离截图已查，警告、选择器和按钮均完整。独立设计复审无 Critical 或 Major。实机键盘操作、VoiceOver、有效值提交、最小父窗口的表单与 macOS 14 待验。 |
| 5 | 编辑器验收期间发现的规则集测试卡住 | Claude 与 Codex 分别复现。进程采样定位到规则集计数器等待临时内核退出。改为在后台等待退出通知并限制清理时间。拒绝 SIGTERM 的回归用例旧代码约 8.1 秒失败，修复后约 3.1 秒通过，规则集套件连续 10 次通过。此次全量验证共 662 项全部通过，已替换本地签名包并备份旧版。证据见[交接记录](../../.codex/HANDOFF.md)。 |
| 5 | 第二阶段 · Agent 工作区 ① 输入框选项按钮改为系统控件 | Implemented（2026-11-22，Claude），已交付本地签名构建 `2026-11-22-glass2-composer`。核对：停靠面板、独立窗口与输入框的结构和材质符合 DESIGN_SPEC（面板一层玻璃、输入框自有玻璃、窗口用系统工具栏）；首个缺口是输入框里的四个选项（执行模式、模型、附件、联网搜索）仍用自绘的 `PillButtonStyle` / `ToggleChip`（自定透明度底色与悬停、联网搜索是带“已选”特征的按钮），旁边的停止与发送已是系统按钮。实现：新增 `composerOption()`（`secondaryAction()` 圆形、大号，macOS 26 为玻璃、之前为 bordered），四个选项与停止一致；联网搜索改为按钮样式的系统 `Toggle`，开启时用 `accentFill` 着色（只在开启时，否则玻璃会把关闭也染绿）；完整权限只把符号设为警告色，其他模式用系统标签色；模型按钮缺少 API Key 时辅助功能标签也说明（原来只有颜色圆点）。删除不再使用的 `PillButtonStyle`、`ToggleChip`、`AdaptiveLabelStyle`，更新 COMPONENTS 与 DESIGN_SPEC。新增截图场景 24o-panel-composer-full-access、24o-panel-composer-local。`verify.sh` 658 项通过（36/151/360/111）。中英、浅深色、面板标准与最窄、独立窗口最小、Agent 页附件的隔离截图已看（多为非活动窗口；一张活动窗口渲染确认玻璃圆钮）。独立设计审查：Major 1 项（开启时为系统蓝而非 Veer 绿）已修，Minor 缺少 Key 只靠颜色已修，余下 Minor 为非活动窗口开启态较淡（系统行为）、警告色对比度未测。待实机：最终代码在活动窗口中联网搜索开启的绿色、键盘焦点环与全键盘控制、VoiceOver 读作开关、macOS 14/15 的 bordered 回退。 |
| 5 | 第二阶段 · Agent 工作区 ② 面板标题栏按钮分组与点击范围 | Implemented（2026-11-22，Claude），已交付本地签名构建 `2026-11-22-glass2-header`。核对：面板标题栏五个图标（撤销、新对话、在 Agent 页打开、独立窗口、隐藏面板）间距 4 pt 连成一排，混合对话操作与位置操作；点击范围只有图标本身（实测“隐藏 Agent 面板” 15 × 12 pt，低于 HIG 的 20 × 20 pt 下限）。独立窗口工具栏已把撤销 / 新对话与停靠分开。实现：按功能分为两组（撤销、新对话 | 在 Agent 页打开、独立窗口、隐藏面板），组间 8 pt；新增 VeerUI `.labelStyle(.iconTarget)`（`Metrics.iconTarget` 28 pt，框放在标签内，因为 macOS 上无边框按钮按标签大小，外加 frame 不扩大点击范围——设计审查发现并修正了首版的这一问题）；仍为无边框次要色图标。试过系统 `.accessoryBarAction`：静止时每个图标都有灰底且最窄宽度下标题被截断，未采用。TOKENS、COMPONENTS 已记录。验证：`verify.sh` 658 项通过；中英、浅深色、面板标准 / 最窄 / 窄 / 宽屏截图已看，320 pt 时标题不截断。隔离探针 `com.yamax.veer.probe.headertarget`（当前源码、示例数据、无内核与 helper、系统代理与 TUN 关闭、停靠 Agent）真实指针点击：五个按钮均为 28 × 28 pt，在“隐藏 Agent 面板”中心偏 (11, 11) 处点击，中英文均隐藏了面板；同样的点击在旧包（15 × 12 pt）落空。独立设计审查：Major 1 项（点击范围未生效）已修，Minor：组内图标间距约 10–12 pt（与旁边工具栏密度一致）。待实机：键盘焦点环（28 pt 方框在胶囊栏上）、VoiceOver 朗读新标签样式的按钮名、macOS 14。 |
| 5 | 第二阶段 · 概览主按钮 | Implemented（2026-11-22，Claude），已交付本地签名构建 `2026-11-22-glass2-overview`。核对：概览状态卡的 64 pt 圆形按钮在所有状态都是绿色强调（`primaryAction()`），运行时最醒目的绿色操作因此是“停止”，而停止会断开所有连接；工具栏的启动 / 停止在两种状态都是中性的。HIG Buttons：强调样式给最可能的操作，不要把主要角色给破坏性操作。实现：停止或失败时仍为页面唯一的主要操作（绿色 `primaryAction()`）；运行时改为中性玻璃 `secondaryAction()`（同样大小、位置、⌘R、辅助功能标签与 `CoreStateRing`）。两种系统样式在 SwiftUI 里是两个按钮，状态切换改为整个按钮淡入淡出（Motion.quick，减弱动态效果下仍是淡入淡出），删除无法生效的符号替换过渡并在注释说明。DESIGN_SPEC（组件与交互）已记录。验证：`verify.sh` 658 项通过；中英、浅深色的运行、停止、启动中、宽窗口、失败（失败时不显示大按钮，“重试”是唯一强调操作）、停靠 Agent 截图已看：停靠 Agent 时页面只有面板里的“应用”一个绿色操作。独立设计审查无 Critical / Major；Minor（两种样式互换导致按钮重建）已改为淡入淡出并修正说明。待实机：开启全键盘控制时按停止后焦点是否留在按钮上（辅助功能无法在未开全键盘控制时把焦点放到按钮上，本机未改系统设置；若丢失属 Major，需用 FocusState 还原）、VoiceOver 停止后读“启动”、macOS 14 的 bordered 外观。 |
| 5 | 第二阶段 · 系统动态过渡 ① 减弱动态效果与动画令牌 | Implemented（2026-11-22，Claude），已交付本地签名构建 `2026-11-22-glass2-motion`。核对（全部动画点）：DESIGN_SPEC 要求“减弱动态效果时只淡入淡出”且只用 Motion 令牌或有记录的弹簧。发现：Agent 撤销提示（面板 / Agent 页）始终从底部滑入，而主窗口同样的提示已按设置改为淡入；其外层 `.animation` 也未判断设置，会让同时到来的新回合滑入（设计审查发现并修正）；对话滚到最新回合的三处动画滚动、引导步骤标记的宽度变化未判断设置；工具栏玻璃组的弹簧和概览涟漪的曲线是写在页面里的字面值。实现：VeerUI 新增 `Motion.unlessReduced(_:_:)` 和令牌 `Motion.toolbar`、`Motion.ripple`、`Motion.step`；上述各处在减弱动态效果时立即切换或直接跳到最新回合，提示与主窗口一致；工具栏按钮按下时的缩小在该设置下也去掉；新增 SwiftLint 规则 `no_literal_animation`（页面代码禁止字面动画曲线，已确认能拦截）；DESIGN_SPEC 与 TOKENS 已记录。其余移动（面板展开、侧栏、地图视口、切换器选中、工具栏组替换、内核圆环、主按钮交叉淡入）原本已按设置处理。验证：`verify.sh` 659 项通过（新增 `MotionTests`，37/151/360/111）；引导三步、撤销中、撤销提示、停靠面板、概览运行的中英、浅深色静止截图无变化。独立设计审查：Major 1 项（提示外层动画未判断设置）已修；Minor（工具栏按下缩小）已改。附带：活动窗口渲染（09e）确认 Agent 输入框联网搜索开启时为绿色，补上 ① 的待验项。待实机：开启“减弱动态效果”后实际观察提示、对话滚动、引导标记、工具栏；macOS 14。 |
| 5 | 第二阶段 · 导航 ① 页面名称一致与菜单前置主窗口 | Implemented（2026-11-22，Claude），已交付本地签名构建 `2026-11-22-glass2-nav`。核对：侧栏两组、⌘1–⌘5、工具子页的玻璃返回按钮与“显示 → 后退” ⌘[、子页时侧栏保持“工具”选中、选中态保持强调色（已记录的偏离）均符合。发现两处：① 工具页的“DNS 查询”打开后标题栏、窗口标题和“显示 → 工具”菜单都叫“DNS”，其他三个工具行与页面同名；② 在 Agent 窗口或设置里按 ⌘1–⌘5、选“显示 → 工具”子项或 ⌘[，主窗口在后面换页却不到前面（设计审查 Minor，隔离探针确认：设置窗口仍为当前窗口，主窗口在其后变为“代理”）。实现：`Page.dns.title` 改为“DNS 查询”（英文 “DNS Lookup” 已有），工具行用同一名称；菜单换页改为先换页再把主窗口带到前面（与全局“打开窗口”快捷键同一路径）。验证：`verify.sh` 659 项通过；DNS 页、失败态、工具页、860 宽日志页中英浅深色截图已看，标题胶囊容纳新名称。隔离探针（当前源码、示例数据、无内核与 helper、系统代理与 TUN 关闭，按键只发给探针）：打开设置后按 ⌘2，修复前设置仍在前，修复后主窗口到前面并显示“代理”。独立设计审查无 Critical / Major；其余 Minor：显示菜单中“工具”同时是页面项和子菜单（措辞决定，保留）、侧栏点“工具”返回只靠指针（⌘4、⌘[ 已覆盖键盘）。待实机：键盘与 VoiceOver 走一遍侧栏、返回按钮与显示菜单；引导进行中按 ⌘1–⌘5 的表现；macOS 14。 |
| 5 | 第二阶段 · 代理操作 ① 策略组测速与切换节点、地区测速 | Implemented（2026-11-22，Claude），已交付本地签名构建 `2026-11-22-glass2-proxyactions`。核对：重复触发已防止（测速中按钮禁用）；收起的策略组标题行仍有当前节点菜单，可直接切换；当前节点以“→ 节点”显示；切换后从内核读回并在失败时提示；单个节点失败在卡片上显示原因。标准、860 宽、停靠 Agent 下控件均可见。发现：① 配置切换进行中“测速”仍可点，但 `testNodes` 静默不执行（地图地区测速已在此时禁用）；② 策略组测速时转圈出现在“问 Agent”前面，把标题行往左推；③ VoiceOver：每个组的按钮都只读“测速”，转圈无标签，节点菜单读出箭头且不带组名。实现：新增 `ProxyStore.canStartLatencyTest(_:)`（内核运行、无配置切换、该范围未在测速），策略组与地区的按钮禁用状态和 `testNodes` 的启动条件共用；没有可测成员（只有 REJECT、PASS 等）的组也禁用；策略组的转圈改为占按钮原位（与地区测速一致），标题行不再移动；辅助功能标签改为“为“组名”测速”、“正在测速”，节点菜单为““组名”使用的节点”加当前节点值。验证：`verify.sh` 663 项通过（新增 `LatencyAvailabilityTests`，37/151/361/114）；新增截图场景 05g（标准宽度测速中）、05h（860 × 560 停靠 Agent 测速中），与 05、05b、05e 及地图 18 系列在中英、浅深色下已看，转圈在按钮原位、其余控件不动。独立设计审查无 Critical / Major；Minor：无可测成员时按钮（已修）、禁用时提示未说明原因、英文“Test latency in %@”沿用地区措辞（保留）。待实机：全键盘控制下标题行（宽 / 两行）与地图地区面板的焦点顺序、按测速后焦点去向；VoiceOver 读节点菜单、测速与转圈，及测速结束是否可感知；真实网络下的测速与切换。 |
| 5 | 第二阶段 · 筛选器 ① 连接页按进程、应用、策略组筛选 | Implemented（2026-11-22，Claude），已交付本地签名构建 `2026-11-22-glass2-filters`。隔离样例复现：① 已选进程（zoom.us）不再有实时连接时，选项只来自实时连接，选择器标题变成空白，筛选仍在生效、显示 0 个连接（41a）；② 进程 git 加策略组 DIRECT 无结果时只剩空表格，没有说明和恢复方式（41b）；③ 860 × 560 停靠 Agent 时三个选择器溢出，策略组选择器被面板边缘切掉、无法使用（41c）。实现：`ConnectionFilters`（进程、应用、策略组；`options(live:chosen:)` 让已选值始终留在选项里；应用记住所选名称）；筛选或搜索无结果时以 `StateView` 显示“没有符合筛选条件的连接”、现有连接数和“显示全部连接”（清除全部筛选与搜索）；三个选择器放不下时合为原生“筛选（N）”菜单（含三个子菜单与“显示全部连接”），连接数先让位。设计审查发现首版在 1080 宽停靠 Agent 时也过早合为菜单（`ViewThatFits` 按选择器理想宽度测量），已按整行测量修正。SPEC 5.5 已更新。一致性：日志级别空结果“没有匹配的日志 / 显示全部级别”、代理网格与地图搜索“没有匹配… / 清除搜索”与连接页同为标题加一个恢复全部的操作，英文标题统一为句首大写。验证：`verify.sh` 665 项通过（新增 `ConnectionFiltersTests`，37/151/361/116）；41a、41b、41c、09e、24d、09m 与日志、代理搜索场景中英、浅深色截图已看：1080 停靠显示三个选择器，860 停靠显示“筛选（1）”。独立设计审查：Major 1 项（过早合并）已修；Minor：菜单子项名称不一致（进程 / 按应用筛选 / 策略组，需新文案，保留）、英文单数“1 connections”、Agent 面板移动中的切换未做稳定处理、宽窗口选择器居中留空（原有）。已验（源码）：控件均为系统 Picker、Menu、Button，空状态标题带标题特征、图标对 VoiceOver 隐藏。待实机：全键盘控制能到“筛选”菜单与“显示全部连接”、VoiceOver 读子菜单和选中项、Agent 面板移动时筛选栏的切换、macOS 14。 |
| 5 | 第二阶段 · 菜单和表单 ① 菜单命令前置主窗口、设置说明归位 | Implemented（2026-11-22，Claude），已交付本地签名构建 `2026-11-22-glass2-menus`。核对菜单栏（文件、编辑、显示、代理）与设置各面板。发现并修复：① “显示 → 网格 / 地图 / 应用分流”在设置或 Agent 窗口里选择时，主窗口在后面换页、不到前面（与导航 ① 同类）；② 设计审查发现“文件 → 新对话”（⌘N）和“添加图片或文件…”在 Agent 停靠时只在后面的面板里新建，主窗口关闭时完全看不到结果，已改为同时把主窗口带到前面（Agent 在独立窗口时除外）；③ 设置 › 通用“启动与菜单栏”的分区脚注只说明“打开 Veer 时恢复上次的代理状态”却位于四个开关之下，改为该开关自己的第二行，与代理面板逐行说明一致。隔离探针（示例数据、无内核与 helper、系统代理与 TUN 关闭，按键只发给探针）：打开设置后选“显示 → 地图”、按 ⌘N，修复前设置仍在前，修复后主窗口到前面；⌘O 导入在修复前后都会随表单把主窗口带到前面，因此未改。验证：`verify.sh` format, lint, build and all 665 tests passed (37/151/361/116)；通用、代理设置中英浅深色截图已看。独立设计审查：Major 2 项，⌘N 已修；另一项为既有问题，未修，待决定：编辑菜单用 `CommandGroup(replacing: .textEditing)` 换出 ⌘F，探针读到的编辑菜单因此缺少“拼写和语法”“替换”“转换”“语音”子菜单（导入、DNS 服务器等文本框无法关闭智能引号等），需选择恢复系统组并接管“查找…”、用 AppKit 修补，或记为偏离。Minor：“在独立窗口中打开 Agent”放在显示菜单、代理菜单里“允许局域网设备连接”为句子大小写、⌘F 在设置或 Agent 窗口在前时仍可用但无效、通用里的语言选择与系统按应用设置语言重复（产品决定）。待实机：真实设置窗口九个面板是否溢出到工具栏“»”、是否回到上次面板；VoiceOver 读开关第二行；macOS 14。 |
| 5 | 第二阶段 · 菜单和表单 ② 恢复系统“编辑”菜单的文本编辑组 | Implemented（2026-11-22，Claude，用户选择恢复系统菜单），已交付本地签名构建 `2026-11-22-glass2-editmenu`。原状：`CommandGroup(replacing: .textEditing)` 只放一个自定“查找 ⌘F”。系统限制（隔离探针确认）：仅去掉替换并不能恢复——SwiftUI App 的编辑菜单本来就没有查找、拼写和语法、替换、转换、朗读，必须在场景上加 `TextEditingCommands()`。实现：主窗口场景加 `TextEditingCommands()`；`AppDelegate`（响应链末端）实现 `performTextFinderAction(_:)`、`performFindPanelAction(_:)`，“查找…”（tag 1）把光标放进当前窗口顶部的工具栏搜索，`NSMenuItemValidation` 只在页面可搜索且当前窗口有该搜索框时启用“查找…”、其余查找项关闭；自带查找的文本视图先处理。DESIGN_SPEC 工具栏、SPEC 已更新，删除不再使用的“查找”文案。隔离探针（示例数据、无内核与 helper、系统代理与 TUN 关闭，按键只发给探针，菜单经辅助功能点按）：编辑菜单有“查找”（查找… ⌘F、查找并替换… ⌥⌘F、查找下一个 ⌘G、查找上一个 ⇧⌘G、用所选内容查找 ⌘E、跳到所选内容 ⌘J）、拼写和语法、替换、转换、朗读，只有一个 ⌘F；主窗口代理页焦点在侧栏时，菜单“查找…”与 ⌘F 都把焦点移到工具栏搜索；导入表单文本框用自己的查找，文本命令可用；设置端口输入框文本命令可用、查找不可用；独立 Agent 窗口输入框文本命令可用、查找不可用。验证：`verify.sh` 665 项通过。独立设计复审：通过，无 Critical / Major；Minor：没有文本焦点时转换等系统项仍显示可用（系统行为）、主窗口内其他文本框有焦点时 ⌘F 可能由该框处理（未验证）。待实机：主窗口其他文本框有焦点或日志 / 连接页选中文字后按 ⌘F；中文菜单名；VoiceOver 读查找子菜单；macOS 14。 |
| 5 | 第二阶段 · 工具控件 ① 日志窄宽度排版、DNS 取消快捷键 | Implemented（2026-11-22，Claude），已交付本地签名构建 `2026-11-22-glass2-tools`。核对请求、DNS 查询、分流测试、日志（标准宽度，新增 860 × 560 停靠 Agent 场景 42a–42d）：请求与日志“清空”都可撤销；分流测试 TCP/UDP 选中为系统蓝，符合 DESIGN_SPEC 颜色约定；端口输入框有辅助功能标签；分流测试与 DNS 在窄宽度下正常换行；请求页像连接页一样横向滚动列。缺口：日志在窄宽度下每行仍是“时间、固定 56 pt 级别、消息”一排，消息只剩约 125 pt，每条换行 8–9 次。实现：列表宽度小于 480 pt 时时间与级别放在消息上方；设计审查发现切换按实时宽度会在 Agent 面板动画中途整列表重排，已改为动画开始前按较窄一端选定、动画中保持、静止后再跟随宽度（同 `SteadyChoice`），新增 `LogsLayoutTests` 2 项；审查顺带给 DNS 查询的“取消”加上 Esc（与分流测试一致）。验证：`verify.sh` 667 项通过（37/151/361/118）；42a–42d、09f、09i 中英浅深色截图已看，窄宽度日志每条 2–4 行，标准宽度不变。独立设计审查：Major 1 项（动画中途重排）已修；Minor：DNS 解析器选择器在窄宽度下截断、分流测试结果标题换两行、DNS 清空历史无撤销、若干固定尺寸未用令牌（原有）。待实机：在约 900–1000 宽窗口里开关 Agent 面板观察日志排版、DNS 取消的 Esc、键盘与 VoiceOver、macOS 14。 |
| 5 | 第二阶段 · 设计系统 ① Agent 输入框补全列表改用令牌与系统选中色 | Implemented（2026-11-22，Claude），已交付本地签名构建 `2026-11-22-glass2-design`。核对 VeerUI 令牌与组件在页面代码中的使用：圆角、颜色、动画、间距均已由 SwiftLint 规则约束，页面代码无字面圆角或具名颜色；唯一手绘阴影在 Agent 输入框的 `@` 出口与 `/` 命令补全列表，该组件也未登记在 COMPONENTS。新增截图场景 24q（320 pt 最窄面板、标准面板、Agent 页命令）复现：列表固定 340 pt，在 320 pt 面板中超出面板与窗口边缘，“策略组 / 节点 / 内置”标签被切掉；高亮为 16% 绿色，深色下几乎看不出。实现：列表不宽于输入框（最多 340 pt）；高亮改为系统选中色 `selectionFill` 加 `onAccent` 文字；去掉 `.black.opacity` 手绘阴影，保留实色背景与分隔线边（DESIGN_SPEC：面板内除输入框外不用玻璃）；指针悬停移动高亮；高亮行带“已选中”辅助功能特征；COMPONENTS 登记 `CompletionList`。验证：`verify.sh` 667 项通过（37/151/361/118）；24q 中英、浅深色修复前后截图已看。独立设计审查无 Critical / Major；按其 Minor 增加：键盘上下移动高亮时向 VoiceOver 播报所选名称（文本框保有焦点，选中特征本身不会被读到）。试过让名称优先占宽，窄面板里长节点的地区被挤成残字，已撤回，保持名称中间省略、地区与标签完整。其余 Minor：输入筛选时指针停在列表上可能抢走键盘高亮（与菜单类似，未验）、窗口失去焦点时选中色不转为非活动色（列表是否能在后台保持打开未验）。其余记录（未改）：DNS 与路由测试的内容宽度用字面 720，工具列表用 `Metrics.readingWidth`（760）；日志与 DNS 的 56 pt 类型列、各表单宽度（480–680）未成令牌。待实机：键盘上下选择与悬停交替、VoiceOver 读出选中行、活动窗口下列表与对话的层次、macOS 14。 |
| 6 | 1.1.0 发布 | Released（2026-11-23，Claude；发布记录见下方“1.1.0 已发布”）。准备阶段：版本改为 1.1.0、构建号 10（`Resources/Info.plist`）。`verify.sh` 与 `VEER_MIHOMO_BIN=vendor/mihomo swift test` 均 667 项通过（37/151/361/118；24 项跳过为需真实网络、真实数据或 AI 评测的套件，与以往相同）。全部 418 个截图场景的中英、浅深色共 836 张已渲染（隔离副本）并以缩略拼图逐张过目，未见裁切、重叠或空白；文字细节以各项审查为准。第三方声明与打包一致（Mihomo 1.19.29、Sparkle 2.9.6、Yams 6.2.2）。更新说明 `dist/notes-1.1.0.html`（中英）。`scripts/release.sh --notes dist/notes-1.1.0.html`（未带 `--publish`）生成 `dist/Veer-1.1.0.dmg`（26,262,779 字节，SHA-256 `449f3f5a…f52a3a`，Apple Development 签名，未公证）和 `dist/appcast.xml`（1.1.0 / 10，最低 macOS 14.0，下载地址 `macos-v1.1.0/Veer-1.1.0.dmg`）；`hdiutil verify` 通过，DMG 内 App 与 `dist/Veer.app` 一致且严格验签通过，Sparkle 签名用 `com.yamax.veer` 密钥验证通过，公钥未变。DMG 由未提交的工作区构建，源码指纹见 `.codex/local/release-1.1.0/source-manifest.txt`，发布提交须与之一致。待用户：RELEASE 第 2 节实机检查、从 DMG 安装并启动、macOS 14 虚拟机；发布（提交、打标签、`--publish`）须另行确认。 |
| 6 | 集成验收 | In Progress。2026-11-22 在隔离环境通过两项实测。端口编辑中正常退出共 15 次，合法输入均保存，越界或空输入保留原端口，Return 和窗口切换仍可保存。英文 860 × 560 概览与简中 1030 × 720 停靠 Agent 的代理页均通过真实指针验收，左栏按钮开合时窗口不动，从标题行空白处可拖动窗口，默认双击可放大和还原。当前工作区完整验证通过（658 项），隔离签名构建 `2026-11-22-integration` 已替换本地 `macos/dist/Veer.app`（1.0.8，构建 9），新旧包均通过验签，旧包已备份。改动已完成本地审查和提交。系统减弱动态效果、全键盘控制、VoiceOver、真实网络与 macOS 14 待验。 |

**当前分流路径。** `AgentStore.write` 持久化「我的分流」修改，`ProxyStore.addEdit` 在队列中判断是否可使用 `HotRuleSets`。热规则路径写规则文件、刷新目标 Provider，最后识别并仅断开受影响的旧连接。其他规则调用 `reloadRunningCoreNow`，在 `PUT /configs` 获内核确认后保存运行配置，再按匹配规则处理旧连接并刷新界面。`ProxyStore.choose` 切节点使用 `PUT /proxies/{group}`、读回 Selector，再按已有连接条件重连。订阅可同时下载，保存、应用和回滚按顺序完成。配置切换重载后检查策略组和 Provider 就绪并清理旧测速。`ChangeTimeline` 记录合成、写 YAML、控制器回应、连接处理等分段时间。

**配置重载顺序。** 修复前，设置可在切换检查前加载目标配置。针对切换目标的订阅更新也能先覆盖本地文件，导致有效目标被无效下载拖回原配置。现有 `SerialWork` 管理内核启动、切换、重载、热规则和订阅回滚。订阅若赶上同一目标的切换，先让内核确认磁盘上的可用配置，再单独处理下载。应用规则的回滚只恢复自己的字段，保留同时保存的节点和分流修改。构建有效配置时，较旧的缓存结果会被丢弃。复现日志与验证记录在 `.codex/local/core-reload-20261120/`。

**本地替换。** 按用户要求重新构建并替换 `macos/dist/Veer.app`（1.0.8，构建 9）。签名验证通过，旧版已备份。运行验证仍以隔离内核和上轮 610 项测试为准。

**2026-11-21 本地集成构建。** `macos/dist/builds/2026-11-21/Veer.app` 包含当前未提交工作区的功能修复、应用分流第 1 阶段、侧栏动画，以及订阅提示修复。保留版本 1.0.8（构建 9），Apple Development 签名验证通过。全量 612 项测试本轮重新通过，日志在 `.codex/local/integrated-build-20261121/`。按用户要求替换了 `macos/dist/Veer.app`，旧包已备份，替换后签名通过。新构建待用户实机验收。以后本地新构建默认按 WORKFLOW 的约定替换。

**隔离测量。** `verify-final.log` 的 12 次切换中，本地节点选择 P50/P95 为 22.7/333.4 ms，确认后建立连接并读到新链路为 28.3/51.3 ms。小配置热规则及匹配连接处理 3.6 ms，另一项完整重载 7.4 ms。这批数据验证 localhost 路径，真实网页首个请求仍待实测。

## 应用分流第 1 阶段（测试版，2026-11-20，Claude，未提交）

- **内容：** 按应用分流（SPEC 5.3.1，设计、审计和测量见 [APP_ROUTING.md](APP_ROUTING.md)）：`VeerCore/AppRouting.swift`（规则生成、按路径识别连接）、`AppRoutingAgent.swift`（Agent 的 `apps` / `appRoutes`）；`VeerProxy/AppDiscovery.swift`（找应用、辅助进程、缓存）、`AppRuleBlock.swift`、`RoutingLayer.appRules`、`EffectiveConfigCache` 格式 2；`VeerApp` 的 `AppRoutingView`、`ProxyStoreAppRouting`、连接页筛选和右键菜单、`Agent/AgentAppRouting.swift`。`AnonymizedConfig` 把进程路径里的用户目录换成 `~`。
- **Mihomo 审计：** v1.19.29 源码（`e26714a`）。strict 只在第一次遇到进程规则时查找；全局和直连模式不查找；路径是内核的真实路径（`/private/tmp`），所以用 `realpath(3)`。保留 `always`。
- **验证（本次）：** verify.sh 通过（575 项，含随附 Mihomo）。测试内核（只绑 127.0.0.1，目标都以 REJECT 结尾，不对外连接）上进程识别 10/10（always、strict 各 5 种，含路径带空格、逗号、括号的包内辅助进程、应用加域名、局域网保护）。每个新连接查找进程约 3.7 ms，500 条应用规则另加 0.3–0.6 ms；吞吐、UDP 往返、重载时间无明显变化。截图（隔离副本 `.build/probe/approuting`，bundle `com.yamax.veer.approuting`，macOS 27.3，窗口不活动）：`snaps3`、`snaps6`，中英文、深浅色，标准、860 × 560、1440 × 900、面板旁、280 pt 页面。`/macos-visual-audit` 和 `/apple-design-review` 已做：修了出口菜单过宽、最小窗口里详情把列表挤没、面板旁行溢出、只能拖动排序、窄宽度截断、域名例外行 VoiceOver 合并；Minor 记在 APP_ROUTING.md。
- **第 2 阶段：** 只做了可行性报告 [PER_APP_PROXY_FEASIBILITY.md](PER_APP_PROXY_FEASIBILITY.md)，没有实现。
- **未验证：** 在真实应用里启动内核后的实际流量（没有启动 Veer 的内核，FlClash 占着系统代理）、键盘和 VoiceOver、活动窗口外观、两个没有截图的表单、真实 AI 回合、macOS 14 虚拟机。`dist/Veer.app` 没有改动。

## Agent 独立窗口（实验，2026-11-19，Claude，已提交到分支 feat/macos-agent-window，未推送、未合并）

- **状态：** 隐藏 / 停靠 / 独立窗口三种位置（`AgentPresentation`，`ProxyStore.agentPresentation` 和 `lastAgentPresentation`，记在本机；旧版本的 `agentPanel` 照常读写）。切换在 `AgentStore` 上（`detach`、`dock`、`toggleFromToolbar`、`showAgent`、`windowClosed`、`windowAppeared`），面板和窗口共用一个 `AgentStore`，不新增 store。草稿、附件、模型、思考、联网搜索本来就在 store 里；唯一需要移进 store 的视图状态是滚动位置：`ConversationView` 记录最上面的那一轮和是否跟随最新（`scrollSpot`，不被观察），切换时交接一次（`scrollHandoff`，5 秒内有效），新视图滚到那一轮，等布局稳定后才确认（`pendingTop`）。
- **窗口：** `Window(id: "agent")` + `AgentWindow`（工具栏：对话菜单、撤销、新对话、停靠至主窗口）+ `AgentWindowBridge`（AppKit：首次位置、记住和夹回屏幕内的位置 `agentWindowFrame`、保持在最前 `NSWindow.level`、不恢复、不合并标签页、全屏）。位置算法 `AgentWindowPlacement` 有单元测试。窗口关闭后内容不再构建（`isOpen`）。打开窗口用 `MenuBarLabel` 设置的 `store.openAgentWindow` / `openMainWindow`。
- **主窗口：** 窗口模式下面板不再留在正文下方（`keepsPanelMounted` 为假，收起动画结束后移除），对话里的表单在窗口里弹出（`AgentPresentationScope`），Agent 页右栏显示“对话在独立窗口中”。面板顶部加“在独立窗口中打开”，“显示”菜单加“在独立窗口中打开 Agent / 停靠至主窗口”，“窗口”菜单加“Agent 窗口保持在最前面”。工具栏 ✦ 按钮改用 `ToolbarToggle`（设计审查 Major，已修），VoiceOver 名称随位置为“Agent 面板”或“Agent 窗口”。
- `ProxyStore.swift` 超过 1600 行的 lint 上限，把“出口 IP”一节原样移到 `ProxyStoreExitIP.swift`（`exitCheck` 从 private 改为 internal），没有放宽规则。
- **测试：** `AgentWindowTests` 13 项：保存与迁移、工具栏按钮、生命周期、滚动交接、位置算法，以及用假的流式 AI 服务（请求挂起不返回）在回复进行中来回切换 5 次：始终只有 1 次请求、1 轮对话，草稿、附件、模型、思考、联网搜索、执行模式不变，回复结束后仍只有 1 轮。verify.sh 通过（549 项：35 + 141 + 315 + 58）。
- **真实窗口场景（隔离副本，`.build/probe/agentwin`，bundle id `com.yamax.veer.agentwin`，样例数据、无内核、不激活、窗口在后面且大部分在屏幕外）：** 记录在 `run4/log.txt`，帧在 `run4/*.png`（两窗口拼在一起，约 12 帧/秒）。确认：只有一个窗口；关闭后为隐藏且面板不打开；✦ 按钮恢复窗口；主窗口关闭时停靠会重新打开主窗口；面板滚到第 2 轮后窗口打开在第 2 轮，停靠回来仍在第 2 轮；第一次打开 520 × 720 且完全在主窗口所在屏幕内；移到所有屏幕之外后发送屏幕变化通知会夹回屏幕；最小内容区 380 × 420；保持在最前时 level 3、关闭后 0；`isRestorable` 假、不合并标签页、`fullScreenPrimary`；关闭的窗口里没有滚动视图。
- **资源（同一副本，模拟流式回复，进程自测 CPU 占单核比例和内存峰值，粗略）：** 流式时停靠 1.0% / 144 MB，窗口 0.7% / 142 MB；空闲时窗口 2.7%（一次）/ 144 MB，停靠 0.8% / 150 MB，隐藏 0.5% / 150 MB。差别在噪声范围内。GPU 没有测（NOT VERIFIED）。
- **截图（macOS 27.3，`.build/probe/agentwin/snaps`、`snaps2`，中英文、深浅色，窗口不活动）：** 24-panel-overview（面板顶部 5 个按钮）、24w-agent-window（520 × 720）、-smallest（380 × 420，三个附件）、-wide（960 × 760，带建议卡）、-setup、24w-main-detached、24w-agent-page-detached。看过后改了：顶部空的 `safeAreaBar`（换成与 Agent 页相同的建议卡上方排列）、`toolbarTitleMenu` 不显示（换成工具栏里的菜单并隐藏窗口标题）、宽窗口里输入框栏上方的系统分隔线（输入框随窗口全宽）、关闭后视图仍在（`isOpen`）、滚动交接在新窗口里失效（`pendingTop`）、全屏行为被 SwiftUI 重置（异步再设一次）。
- **设计审查：** Critical 0；Major 1（✦ 按钮的 VoiceOver 状态和名称）已修；可能的 Major：窗口里的 ⌘Z 不撤销分流修改，没法在运行中验证，记为文档中的偏离；Minor：标题菜单的 VoiceOver 值已补，其余（窗口里撤销/新对话/停靠同组靠左、320 pt 面板里 5 个按钮、窗口顶部是系统工具栏的分隔线）记在 DESIGN_SPEC。
- **未验证：** 活动窗口的样子（所有截图都是不活动窗口）、真实拖动和调整大小、全屏和台前调度、多显示器（只用通知模拟）、减弱透明度和增强对比度、减弱动态效果、键盘和 VoiceOver、焦点是否落在窗口的输入框、窗口里 ⌘Z、GPU、macOS 14 虚拟机、日文（Veer 只有中英文，没有加）。没有更新 `dist/Veer.app`，也没有用它截图。

## 1.1.0 已发布（2026-11-23，Claude）

- 用户授权发布 1.1.0（build 10），并明确免去本次的 macOS 14 虚拟机检查（该项和其余实机核对仍为 NOT VERIFIED）。源码已在 `main`（`ede27cf`），附注标签 `macos-v1.1.0` 指向该提交并已推送。发布前核对：工作区与 `ede27cf` 一致，`.codex/local/release-1.1.0/source-manifest.txt` 的 275 个文件哈希全部吻合，即 DMG 由这个提交的源码构建。
- 发布前复核 `dist/Veer-1.1.0.dmg`：SHA-256 `449f3f5a…f52a3a`、26,262,779 字节，`hdiutil verify` 通过；只读挂载后包内为 1.1.0 / 10，`SUFeedURL` 为新 feed，`codesign --verify --deep --strict` 通过；appcast 的 Sparkle 签名用 `com.yamax.veer` 密钥验证通过。
- `gh release create macos-v1.1.0 … --verify-tag --latest` 发布 [Veer 1.1.0](https://github.com/SpectreAX/veer/releases/tag/macos-v1.1.0)，附件 DMG 和 `appcast.xml`，说明为 `dist/notes-1.1.0.html`。没有重跑 `release.sh --publish`，因为它会重建已检查过的 DMG。
- 发布后匿名下载：`releases/latest/download/appcast.xml` 与本地文件逐字节相同；按其中地址下载的 DMG 哈希和大小与本地一致；Release 为 Latest。
- 旧 feed（veer-releases）未改，仍指向 1.0.7：1.0.6 客户端先升到 1.0.7，再从新 feed 升到 1.1.0。
- 未验证：从 1.0.8 通过 Sparkle 实际升级到 1.1.0；RELEASE 第 2 节实机检查；macOS 14（用户本次免检）。
- 清理（用户要求）：删除 `.build/out` 编译缓存（1.7 GiB，可重建）、`.build/probe/apps` 64 个探针包（3.9 GiB）、`dist/builds` 40 个被 1.1.0 取代的本地交付构建（2.6 GiB；回退可用 `dist/Veer-1.0.8.dmg` 和 `.codex/local/release-1.1.0/pre-release.5WBYRl/`）、`dist/snapshots` 里 36 个文档未引用的截图批次（约 1.3 GiB，保留被 PLAN/HANDOFF 引用的批次和最新一批），以及 1.0.0–1.0.7 的本地 DMG（均在 GitHub Release 上）。`.build` 13 → 7.3 GiB，`dist` 5.2 → 1.0 GiB。第二批（用户确认）：删除 `.build/probe/frames`（5.8 GiB 原始录帧）、`.build/probe/traces` 里的 `.frames`/`.gpu`/`.trace` 录制（保留 `.log` 和 `.txt` 结果）、`.codex/local` 里全部 `.jpg` 录帧（约 5 GiB）和 51 个备份 App 副本（约 3.1 GiB，含各次 `pre-replace.*`）；只保留 1.1.0 的回退副本 `.codex/local/release-1.1.0/pre-release.5WBYRl/Veer.app`（严格验签通过）。截图、日志、脚本和 JSON 都保留；探针脚本目录未动。`.build` 7.3 GiB → 824 MB，`.codex` 9.5 → 1.3 GiB，磁盘可用 58 → 80 GiB。文档中早先提到的 `pre-replace.*` 备份和原始录帧已不存在。

## 1.0.8 已发布（2026-11-20，Claude）

- 用户确认“Checks done, publish”后：附注标签 `macos-v1.0.8`（指向 `abd611f`，构建 DMG 的提交）已推送；`gh release create … --verify-tag --latest` 发布 [Veer 1.0.8](https://github.com/SpectreAX/veer/releases/tag/macos-v1.0.8)，附件 `Veer-1.0.8.dmg` 和 `appcast.xml`，说明为 `dist/notes-1.0.8.html`。与 `release.sh --publish` 最后一步的命令相同；没有重跑脚本，因为它会重建已检查过的 `dist/Veer.app`。
- 发布后匿名下载：`releases/latest/download/appcast.xml` 与本地文件完全相同（1.0.8 / build 9 / 最低 14.0），按其中地址下载的 DMG SHA-256 `4f27d1cc…31d5cf`、25,301,747 字节，与本地一致；Release 为 Latest，非草稿或预发布。
- 旧 feed（veer-releases）没有改，仍指向 1.0.7：1.0.6 客户端先升到 1.0.7，再从新 feed 升到 1.0.8。
- 未验证：从 1.0.7 通过 Sparkle 实际升级到 1.0.8。

## 1.0.8 发布准备（2026-11-20，Claude）

- 版本 1.0.8 / build 9（`Resources/Info.plist`，提交 `abd611f`，DMG 由这个提交的源码构建）。内容：PR #32–#36（Agent 检查改用分流测试的判断、“应用后的走向”及收尾、独立 Agent 窗口）。
- verify.sh（`VEER_MIHOMO_BIN=vendor/mihomo`）通过 549 项。`scripts/release.sh --notes dist/notes-1.0.8.html`（未带 `--publish`）生成 `dist/Veer-1.0.8.dmg`（25,301,747 字节，SHA-256 `4f27d1cc…31d5cf`，Apple Development 签名，未公证）和 `dist/appcast.xml`（build 9、1.0.8、最低 14.0、下载地址 `macos-v1.0.8`）。核对：`hdiutil verify`、`codesign --verify --deep --strict`、Sparkle `sign_update --verify` 通过；包内 SUFeedURL 是新 feed，Mihomo v1.19.29，许可证与 THIRD_PARTY_NOTICES 一致（Sparkle 2.9.6）。
- 更新说明 `dist/notes-1.0.8.html`，实机检查清单 `dist/checklist-1.0.8.md`。
- 构建前用户的 `dist/Veer.app` 正在运行（内核未运行），按规则正常退出，没有重新打开。系统代理当时由 FlClash 打开（127.0.0.1:7890）；读源码确认 Veer 只在自己启动内核后才把系统代理记为自己的，退出前后系统代理和 7890 端口都没有变化。
- 本次没有重新逐张看全部截图（RELEASE.md §1），新功能各自的截图在对应 PR 里看过。
- 待做：用户按清单实机检查；之后在 `abd611f` 打 `macos-v1.0.8` 标签并在用户确认后 `--publish`。旧 feed 目前指向 1.0.7，1.0.6 客户端经 1.0.7 再升到 1.0.8；是否把旧 feed 直接指向 1.0.8 由用户决定。

## “应用后的走向”收尾（2026-11-19，Claude）

- “可能命中”（走向预览和本机检查列表）和 Fake-IP 提示改用 `StatusBadge(kind: .warning, compact: true)`：警告图标加 secondary 文字，按 TOKENS.md“状态色总配图标和文字”。
- 预览超过 300 ms 才算完时，修改卡片显示“正在判断应用后的走向…”；勾选变化后重算时，标题旁显示小转圈，旧的行先留着。被取消的计算不再覆盖较新的结果；`withTaskCancellationHandler` 避免旧计时器在新结果之后重新打开转圈（设计审查 Minor，已修）。两处“正在…”行合并为一个 VoiceOver 元素。
- 计时（release 构建，一次性测试，没有提交）：3000 条规则、10 万条 domain 规则集、4 万条 classical、2 万条 CIDR、真实 GeoSite.dat：读取 0.10 s、候选配置 0.06 s、6 个域名前后各一次判断 0.48 s，共约 0.65 s，在后台任务里。耗时主要在规则集逐条匹配；常见配置小得多，暂不加索引。
- 最小窗口里预览把第一项改动推到面板标题下：是对话滚动到最新内容，向上滚动可见、“应用”位置不变，不按高度折叠。
- verify.sh 通过（537 项）。截图（macOS 27.3，`dist/snapshots/2026-11-19-213917`）：09ab、09ac、09ad、24p，中英文、深浅色，看过 09ad（中浅、英浅）、09ab（中深）、09ac（英浅）、24p（英深）。之后的两处修复不改外观，没有重拍。设计审查：Critical 0、Major 0，Minor 2 已修。
- 未验证：加载状态和 Fake-IP 提示的样子（没有截图场景）、VoiceOver 和键盘、真实配置的耗时、macOS 14 虚拟机。

## Agent 修改卡片的“应用后的走向”（2026-11-19，Claude）

- 等待确认的修改卡片新增“应用后的走向”：至多 6 个域名，现在 → 应用后的出口，以及应用后命中的规则。`RoutePreview`（VeerCore）用 `RouteTracer` 分别跑 `baseDraft` 和 `candidate`；数据用 `RouteTestSource`：地理数据读一次（`load`），候选配置只读规则和规则集（新增 `withoutGeodata`）。域名来自指令查询和 AI 检查的域名、按域名路由的改动、新增 MetaCubeX GeoSite 规则集的最短条目（新增 `GeoSiteDatabase.sampleDomains`）。不查询 DNS。两侧的确定性分开（`beforeCertain` / `afterCertain`）：截图发现只用一个标记时，新规则排在最前、本身确定的结果也显示成“可能命中”，已改。
- 出口名称显示抽成 `AgentStore.exitTitle`，修改行和预览共用；英文里地区的括号改为半角（“日本 大阪 02 (Japan)”），“Checked 1 domains”改为“Domains checked on this Mac: 1”。
- 测试：`RoutePreviewTests`（路由改动、规则集取样、上限和去重、两侧确定性）。verify.sh 通过（537 项）。
- 截图（macOS 27.3，`dist/snapshots/2026-11-19-200729` 和 `-201240`）：09c、09ad（新，含不变和不确定的行）、24-panel-overview、24p-panel-preview-smallest（新，860×560、面板 320）、09d（已应用时隐藏），中英文、深浅色逐张看过。
- 设计审查：Critical 0、Major 0。保留的 Minor：最小窗口里展开的预览把第一项改动推到面板标题下（可滚动，“应用”位置不变）；计算期间不显示加载状态，算完后内容上移；“可能命中”用警告色文字不带图标（与本机检查列表一致，TOKENS.md 写的是状态色配图标）；320 pt 面板里规则会在节点名中间换行。
- 未验证：键盘（Full Keyboard Access）和 VoiceOver 朗读、增强对比度、面板玻璃上的对比度、真实配置和大规则集下的计算耗时、macOS 14 虚拟机。

## Agent 本机检查的收尾（2026-11-19，Claude）

- 发给 AI 的“本机还没有下载地理数据”提醒改为看检查实际用到的数据：内核目录里有 GeoSite 数据也算，不再只看 Veer 自己的下载。`DomainChecker.check` 返回 `Result`（记录和 `geodata`）。新增测试 `geodataFromTheSourceCounts`。
- 不确定时的说明改为写出规则编号：“第 3、4 条规则本机无法判断。第 3 条：原因”，超过 3 条时写“第 1、2、3 条等 N 条”。说明和底部那行“结果已发给 AI”从 tertiary 改为 secondary：浅色下 tertiary 在底色上对比度只有约 1.65:1，secondary 约 3:1。
- 新截图场景 `09ab-agent-checks`（340 pt，默认面板的内容宽度）和 `09ac-agent-checks-narrow`（280 pt，最窄面板），用路由样例配置和真实的 `RouteTracer` / `DomainChecker.record` 生成记录。中英文、深浅色 8 张截图逐张看过（`dist/snapshots/2026-11-19-193438`，macOS 27.3），换行正常、无截断。
- 设计审查：Critical 0、Major 0；Minor 1（底部一行太淡）已修；其余 Minor：secondary 在浅色下约 3.05:1 属系统常规，三条时英文写成“Rules 3, 4, 6”没有“and”，截图背景不是面板的玻璃。
- 关闭 issue #15：其中描述的页面截图淡出机制已不存在（由 `PanelRevealStack` 取代，1.0.7 面板移入窗口）。
- verify.sh 通过（534 项）。为截图按发布方式重建了 dist/Veer.app：重建前按规则正常退出了正在运行的 dist Veer，没有重新打开。退出后读到系统代理为关闭、127.0.0.1:7890 无响应；退出前没有读取，无法判断是否由退出 Veer 引起。没有改动任何代理设置。
- 未验证：键盘和 VoiceOver、增强对比度下的说明文字、面板玻璃背景上的实际对比度、用真实 AI 走一次检查。

## Agent 本机检查改用分流测试的判断（2026-11-19，Claude）

- Agent 的本机检查（AI 请求检查域名，以及“域名改直连”识别专用策略组）原来用旧的 `RuleMatcher.match`，与分流测试（`RouteTracer`）可能给出不同结论。现在两者共用 `RouteTracer`；应用里检查的数据来自 `RouteTestSource`（内核目录的规则集文件、内联规则集、MetaCubeX 规则集和地理数据），与分流测试相同。没有传入数据源时（单元测试）用 Veer 自己的地理数据和 MetaCubeX 规则集。
- 每个域名按 TCP 443 判断，所以 `DST-PORT`、`NETWORK`、`AND`/`OR`/`NOT` 现在能判断；发给 AI 的结果开头写明这一点。不确定时的说明改为写出第一条无法判断的规则和原因（例如“取决于发起连接的应用或来源（PROCESS-NAME）”），仍附“很可能先命中第 N 条”。
- 旧的 `RuleMatcher.match`、`Context`、`Result` 删除；`normalize`、`namesService`、`RuleParts`、`MetaCubeXSet` 保留。无法判断的原因文字移到 `RouteUnknown.explanation`，分流测试页共用。旧匹配器的测试逐条改到 `RouteTracer` 上，断言不变（`byGeodata` 没有对应，也没有代码用它，去掉）；新增 `checksUseTheRouteTestersEngineAndSource`、`withoutTheAppsSourceVeersGeodataAndMetaCubeXSetsAreUsed`。
- verify.sh 通过（UI 46 / Proxy 141 / Core 311 / App 35，共 533 项）。
- 未验证：应用里 `AgentStore` 传入的数据源（闭包本身没有单元测试，`RouteTestSource.load` 有）；用真实 AI 和真实配置走一次检查；检查结果里较长的新说明文字的显示（没有截图场景覆盖本机检查列表）。

## 旧 feed 指向 1.0.7（2026-11-19，Claude）

- 用户选择“Point old feed here”：veer-releases 临时解除归档，只替换 v1.0.6 Release 的 `appcast.xml` 为 1.0.7 的 appcast，随即恢复归档；标签和旧 DMG 不变。匿名核对旧 feed 已返回 1.0.7 appcast，下载地址指向 Veer 仓库的 1.0.7 DMG，SHA-256 一致。详见 RELEASE.md“1.0.7 的过渡”。
- 未验证：1.0.6 客户端实际通过 Sparkle 升级到 1.0.7。

## 1.0.7 已发布（2026-11-19，Claude）

- 用户确认“发布1.0.7”后：标签 `macos-v1.0.7`（附注标签，指向 `c519670`，与构建 DMG 时的源码树相同）已推送；`gh release create … --verify-tag --latest` 发布 [Veer 1.0.7](https://github.com/SpectreAX/veer/releases/tag/macos-v1.0.7)，附件 `Veer-1.0.7.dmg` 和 `appcast.xml`，说明为 `dist/notes-1.0.7.html`。
- 没有用 `release.sh --publish`：它会重建 `dist/Veer.app`，而用户正在运行它；改为上传已构建并核对过的文件（与脚本最后一步相同的命令）。发布前核对：DMG 校验和、代码签名、大小与 appcast 一致，Sparkle EdDSA 签名用 `sign_update --verify` 通过（错误签名会失败）。
- 发布后匿名下载：`releases/latest/download/appcast.xml` 与本地文件完全相同（1.0.7 / build 8 / 最低 14.0），按其中地址下载的 DMG SHA-256 `919467d6…edf69`、25,189,916 字节，与本地一致；Release 为 Latest，非草稿或预发布。
- 未验证：用户的实机检查清单是否完成（未告知）；从旧版本通过 Sparkle 升级。1.0.6 及更早版本仍检查旧 feed（veer-releases），看不到 1.0.7，过渡方式待用户决定（见 RELEASE.md）。

## 1.0.7 发布准备（2026-11-19，Claude）

- 版本 1.0.7 / build 8（`Resources/Info.plist`）。verify.sh（`VEER_MIHOMO_BIN=vendor/mihomo`）通过 531 项。`scripts/release.sh --notes dist/notes-1.0.7.html`（未带 `--publish`）生成 `dist/Veer-1.0.7.dmg`（25,189,916 字节，Apple Development 签名，未公证）和 `dist/appcast.xml`（build 8、1.0.7、最低 14.0、下载地址 `macos-v1.0.7`）。包内 SUFeedURL 是新 feed，Mihomo v1.19.29，许可证与 THIRD_PARTY_NOTICES 一致。
- 更新说明 `dist/notes-1.0.7.html`，实机检查清单 `dist/checklist-1.0.7.md`（含已安装客户端的更新源过渡）。
- 构建时用户的 `dist/Veer.app` 正在运行（没有内核），被构建替换；之后它已退出。系统代理属于用户的另一个代理应用（127.0.0.1:7890 可连接），与 Veer 无关，没有改动。
- 待做：用户按清单实机检查；之后打 `macos-v1.0.7` 标签并在用户确认后 `--publish`；再按 RELEASE.md 处理旧 feed 过渡。

## 分流测试（2026-11-18，Claude）

- 评估 honk（daeuniverse/honk）后，借鉴它的路由模拟：工具 → 分流测试（SPEC 5.10）。honk 是 Linux eBPF、GPL-3.0、早期 alpha，不能当内核，也不能用它的代码，只借鉴想法。
- `VeerCore/RouteTrace.swift`：按 Mihomo 的规则逐条三值判断（匹配 / 不匹配 / 无法判断及原因），AND/OR/NOT 三值组合，DST-PORT、NETWORK、规则集（domain / ipcidr / classical、MetaCubeX 地理数据集）。`VeerProxy/RouteTestSource.swift`：按启动内核的方式生成配置，读内核文件夹里的 GeoSite.dat / geoip.metadb 和规则集文件（只读内核文件夹内），MRS 读不了。需要 IP 时经阿里 DoH 解析一次（隐私设置里已写明）。连接页、请求页的右键菜单和选中后的操作加“测试分流”。
- 本会话检查：verify.sh 通过（531 项，新增 RouteTraceTests 9、RouteTestSourceTests 2、RouteTestTests 3）；dist 重建并签名；截图 `dist/snapshots/2026-11-18-235250` 新增 09z-route-test、24o-narrow-route，看过中英、浅深、窄窗口和工具页；设计审查无 Critical/Major，修了 4 条 Minor（进度指示、Esc 取消、无命中时的文案、显示菜单里工具子页的顺序）。
- 未验证：键盘 Tab 顺序与 VoiceOver、面板输入框里 Return 不触发“测试”、1440 宽窗口、macOS 14；`rules/` 下按 URL MD5 找规则集文件的约定没有在本机文件上得到印证（找不到时如实报告读不到）。

## macOS 26 接口收回 VeerUI（2026-11-18，Claude）

- 设计审查指出 `TopRowBar`、`AgentPanel`、`ConversationView` 在 VeerApp 里直接调用 `safeAreaBar`、`scrollEdgeEffectStyle`（违反 CLAUDE.md 第 4 条）。新增 `VeerUI/ScrollEdge.swift`：`ScrollEdge.available`、`softScrollEdge(_:)`、`scrollEdgeBar(edge:spacing:content:)`（macOS 26 之前为普通 `safeAreaInset`）；删除未使用的 `softTopScrollEdge()`。VeerApp 里不再有 `#available(macOS 26`。
- 新增 lint 规则 `no_macos26_api_outside_veerui`（error），用临时违规文件确认会报错后删除。新增 `ScrollEdgeTests`。
- 本会话检查：verify.sh 通过（517 项）；dist 重建并签名；截图 `dist/snapshots/2026-11-18-224612` 与上一组逐像素比较，差异与同一构建两次截图之间的差异同类（光标闪烁、滚动条、玻璃折射、屏幕上其他应用的浮窗），抽查的面板场景肉眼相同。macOS 14/15 上的回退路径未在虚拟机上验证。

## 顶栏标题玻璃容器（方案 C，2026-11-18，Claude，已采用，PR #26 已合并）

- **采用（用户确认后）：** `MainView.pageTitle` 的标题和配置菜单放在一块常规玻璃胶囊上（`ToolbarCapsule.height` 40pt，左右 `Spacing.md`），删除 `TopRowFade` 及其测试，保留原生 soft 边缘。玻璃是不接收点击的背景（`.background { Color.clear.glassSurface(in: Capsule()).allowsHitTesting(false) }`）：放在内容上时探针命中测试显示标题和胶囊内边距的点击被 SwiftUI 吃掉、不再到达 `WindowDragArea`（窗口无法从标题拖动/双击缩放）；改为背景后标题与内边距命中 `Area`，配置菜单仍可点击。代价：标题文字用普通标签色，不再有玻璃的加强黑/白。
- **审查中发现并修复：** Agent 页对话列表的自身底色从窗口顶部下方 14pt 开始，原来被渐隐盖住；去掉渐隐后深色下在标题胶囊后出现台阶。`ThreadList` 加 `.scrollContentBackground(.hidden)`，改用页面底色（浅色本来相同）。
- **文档：** DESIGN_SPEC 偏差表（原渐隐行改为标题玻璃胶囊）、COMPONENTS `TopRowBar`、SPEC 5（背景、标题、Agent 左栏）。
- **本会话检查：** verify.sh 三次通过（516 项）；正常构建 dist（签名校验通过，未在真实数据上启动），截图 `dist/snapshots/2026-11-18-220522`（中英、浅深，268 张），逐张看了顶栏条带和若干整页；/macos-visual-audit 与 /apple-design-review 通过（无 Critical/Major）。系统代理每次前后都为关闭。
- **未验证：** 真实拖动/双击（只做了命中测试）、VoiceOver 与键盘、降低透明度、增强对比度、玻璃清透/着色、macOS 14/15 虚拟机、只有标题没有配置名时的胶囊。

### 测试阶段记录

- 测试副本 `.build/probe/apps/hglass.app`（补丁 `harness/patch-hglass.sh`）：页面标题与配置菜单放进同一个原生 Liquid Glass 胶囊（`glassSurface(in: Capsule())`，40pt 高，左右 12pt），移除全宽 `TopRowFade`，保留原生 soft 边缘；无着色器、无逐行模糊、无自定义阴影。
- 概览（同一测量框）：绿色保留 47/59（浅/深），现状 7/9，着色器 28/33。标题本身始终可读；但大号粗体配置名滚到标题后时透过玻璃隐约可见，干扰第二行；胶囊以外的行内文字（长配置名、Stopped、Upload、42.0 KB/s）不再被遮，对比度 102/115（现状 1/2）。
- 性能（前台，2 轮，5 个场景）：内存与现状相同（110MB 滚动、62–64MB 面板），CPU 差 0.1 秒以内，GPU 与帧节奏差异在波动范围内；着色器 238–279MB。
- 已看：浅/深、前台/后台、概览/代理/连接/工具、Agent 面板展开、720pt 窄窗口（名称 90pt 截断）、配置菜单展开、滚动录屏。未验证：降低透明度、增强对比度、玻璃清透/着色设置、拖动标题移动窗口、VoiceOver、macOS 14/15。正式源码、dist 未改；未提交。报告 `.build/probe/edge/README.md` 第四轮，图与录屏在 `.build/probe/edge/glass/`。

## 顶栏可变模糊（2026-11-18，Claude，测试副本 / 用户决定不采用）

- 经用户同意安装了 Metal Toolchain。SwiftUI `layerEffect` 着色器（公开 API）按像素位置做可变高斯模糊：半径 14pt 到 28pt，之后平滑降到 52pt 为 0；两遍一维采样（单遍网格有点状纹理）。
- 不能加在整页上：macOS 的 SwiftUI ScrollView 是 AppKit 视图，加了 layerEffect 整页空白（即使 isEnabled 为 false）；必须加在各页面的滚动内容上。加上后系统 soft 边缘不再起作用（有无逐像素相同）。
- 概览：绿色保留 22/27（浅/深），文字对比度 5/11；Overlay 50% 为 18/26 与 26/39。逐行模糊会把整行（含可见部分）一起糊掉，不可用。
- 性能（前台，2 轮）：帧节奏与现状相同（含面板开关），但滚动后内存 109 → 235–282MB（整段滚动内容离屏渲染两次），系统 GPU 占用约翻倍，CPU 每 13 秒滚动多约 1 秒。按卡片开关或单遍都更差。内存随页面长度增长，只适合短页面。
- 生产需要编译好的 metallib（`swift build` 不编译 .metal）。正式源码、dist 未改；未提交。报告 `.build/probe/edge/README.md` 第三轮。
- **决定：** 用户以内存和 GPU 代价为由不采用着色器模糊。生产保持原生 soft + `TopRowFade`（100%），dist 不变。测试副本与着色器源码留在 `.build/probe/` 备查。

## 顶栏模糊 vs 不透明度（2026-11-18，Claude，测试副本 / 待用户选择）

- 现在的效果 = 原生 soft（弱、不可调）+ `TopRowFade`（页面底色 100% 不透明到约 40pt），没有额外模糊，所以绿色按钮被盖掉。
- 遮罩降到 75/50/25%：保留的绿色和文字对比度按同一比例回来（G−R 浅色 9/18/28，文字对比度 13/26/38），不透明度无法把两者分开。
- 系统材质（ultraThin、thin、windowBackground）是唯一公开的模糊：文字被糊平、保留部分颜色，但自带约 11 级色调、顶部 15pt 不绘制形成硬边、非活动窗口变成无模糊的灰带，不符合要求。
- 真正的“模糊保留颜色”只剩：页面渲染两遍（大面积重复模糊）或按行位置模糊（逐组件几何监听），都是用户此前排除的。正式源码、dist 未改。报告 `.build/probe/edge/README.md` 第二轮。

## 顶栏后方文字可读性（2026-11-18，Claude，用户确认采用 D，已改正式源码）

- **原因：** `TopRowBar` 的原生 `.soft` 已正确作用于整条 52pt 顶栏（含标题区）；关掉后背景字更深。soft 只削掉约一半对比度（概览滚动 74pt，"已停止"最暗像素：浅色 146 → 203，背景 255；深色 170 → 111，背景 40）。公开 API 无强度参数。
- **对照：** automatic 与关闭相同；hard 遮住文字（253 / 45），但约 65pt 处有水平分界线。D = soft + 栏内按页面底色 `Color.surface` 渐隐（0–40pt 不透出，40–52pt 平滑恢复，按栏高比例）：254 / 41。
  遮罩实现会让 Requests 表格上移 14pt，弃用；覆盖层实现静止时 9 个页面与现状一致，滚动、非活动窗口、760/1500pt、面板打开与开关动画中无分界线。
- **性能（前台，A / 覆盖层 / 遮罩，各 2 轮）：** 慢速、快速滚动、概览栏下滚动、面板开关（概览、代理列表）各项差异在轮次波动内，CPU、内存相同。
- **更正：** 当时记下的“开关面板后页面回到顶部”是探针把滚动位置设到页面范围以外造成的，正式应用没有这个问题（另一会话核实，未改代码）。
- **采用：** `TopRowBar` 在 macOS 26 分支加 `.overlay(alignment: .top) { TopRowFade(height:) }`（`MainView.swift`），新增 `TopRowFadeTests`；DESIGN_SPEC 偏差表、COMPONENTS、SPEC 5 已更新。verify.sh 通过（518 项）。按规定先正常退出用户 23:34 打开的 dist Veer（无内核、系统代理关闭），重建 `dist/Veer.app`（签名校验通过，未启动），截图 `dist/snapshots/2026-11-18-002834`。
  与上一轮截图逐张比较：大差异来自窗口活动/非活动不同；顶栏内静止时的真实变化只有两处：深色 Agent 页对话列表底色原从约 13pt 起（标题后一个方框），现在从这一行下沿起；`09t` 贴底附件条不再透过胶囊。设计审查无 Critical/Major，Minor（文档措辞）已改。未提交。
- NOT VERIFIED：减弱透明度、增强对比度、Liquid Glass 样式、全屏、多显示器、VoiceOver、macOS 14/15、正式应用本体。报告 `.build/probe/edge/README.md`。

## 面板左侧竖向分割线（2026-11-17，Claude，已改正式源码 / 待视觉验收）

- **根因（实测复现）：** `PanelRevealLayout` 先放面板、后放页面，页面画在面板之上，且页面底色 `Color.surface` 不透明。活动窗口里面板玻璃的系统外阴影向左越过 8pt 间距，正好在页面右边缘（= 面板列左边缘）被页面盖住，
  形成一列阶跃：浅色 255 → 247，深色 40 → 37。用户截图在 25%/50%/75% 高度、四角都相同，阶跃距玻璃边缘 16px（8pt，`AgentPanelColumn.margin`）。非活动窗口玻璃没有阴影，所以看不到。
- **对照（独立程序 `.build/probe/seamrepro`，仿 Veer 的布局，逐项改一处，浅色和深色活动窗口）：** 阶跃一直存在：去掉 `PanelPush`、动画中途、去掉栈的 `.clipped()`、列上逐个加 `clipped`/`clipShape`/`mask`/`compositingGroup`/`drawingGroup`、去掉列底色、去掉内层玻璃。
  阶跃消失：面板画在页面上方（调换顺序或 `.zIndex(1)`，静止和动画中途都是）、页面无底色。间距 4/12/20pt 阶跃仍在（20pt 时 3.2），0pt 时没有可见阴影。材质和透明面板没有阴影，也就没有阶跃。
  面板始终在上方时，关闭后仍挂载的面板阴影会在窗口右缘留一条 247 的带，所以只能在显示或移动时在上方。
- **Veer 测试副本（空对话，活动窗口）：** 输入框柔化开/关逐像素相同，与分割线无关。补丁 `zIndex(interactive || moving ? 1 : 0)`（副本 `zfix`，正式源码未改）：打开时阴影 253 → 243 平滑过渡，无阶跃；关闭静止后右缘干净。
  开关 20 次 ×2 轮（后台窗口）：CPU 10.35–10.46 s、内存 111 MB 不变；绘制帧数 247 → 231–232，中位帧多 3–6 ms，两轮一致，是一项小的代价。
- **前台复测（同日，用户选择先测前台）：** 窗口完全在屏上，每次开关时 active/key/main 均为 20/20。A 原层级、B zIndex、C zIndex+关柔化、D 关柔化、E 始终在上，5 个场景 ×2 轮交替：
  同一副本两轮之间的差异与副本之间相当，CPU、内存相差 1% 以内，没有哪一项在所有场景都朝同一方向变化：zIndex、柔化及两者叠加在前台都没有可测成本，后台的 6% 没有复现。
  逐帧（约 15ms 一帧）：A 有面板的帧几乎全有阶跃，B 在浅色、深色、中途反向、动画中改窗口宽度时都没有；收起后右缘干净。B 的可见差别：玻璃边缘 2–10px 内会折射旁边的页面内容（最多 1 级亮度），标题文字抗锯齿略有不同。
  报告 `.build/probe/seamrepro/report/foreground/`。
- **采用（用户确认）：** `PanelRevealStack` 面板列在 `PanelPush` 之后加 `.zIndex(panelAbovePage(interactive:moving:) ? 1 : 0)`（打开或移动时在页面上方），新增测试 `panelDrawsAbovePageOnlyWhileOpenOrMoving`；DESIGN_SPEC、COMPONENTS 已更新。verify.sh 通过（516 项）；设计审查无 Critical/Major。随后按用户要求重建 `dist/Veer.app`（签名校验通过，未用真实数据启动），`scripts/snapshots.sh` 输出 `dist/snapshots/2026-11-17-232339`（268 张 ×zh/en）。
  截图逐列扫描（25/50/75% 高度）：所有面板打开的场景浅色/深色、中英文，页面边缘处阴影连续，相邻差不超过 1 级（0.8/1.4）；连接页表格斑马行与日志页卡片底色延伸到页面边缘，与面板列底色之间有颜色阶跃（内容边界，与本修复无关，修复前同样存在）。面板关闭的场景右缘无残留阴影。未提交。
- NOT VERIFIED：面板内菜单与弹出框、全屏、多显示器、正式应用本体、系统玻璃设置（读取到：减弱透明度、增强对比度未开启，外观浅色；Liquid Glass 样式设置未读到）、macOS 14/15、VoiceOver。

## 输入框后方内容柔化（2026-11-17，Claude，用户确认“优化后采用”）

- **背景：** 活动窗口里常规玻璃会把后方清晰的文字透成可读的“鬼影”，玻璃 API 没有模糊强度参数。独立诊断程序比较了 A（无栏）、E/F/G（系统底部栏，soft / automatic / 样式放在栏外，三者完全相同）、H（E + 内容柔化）、I（后方无内容）、J（E + 卡片行）。
  系统底部栏本身让透出减少约 70%；卡片行在深色下透出约为纯文字的两倍；H 再减半。
- **实现：** `SoftenedUnderComposer`：面板里（macOS 26 起）对话的每一行和每张卡片（用户气泡、步骤、思考、理解、查询记录、结果、每张修改卡片、校验、链接）按进入输入框下方的比例模糊（最多 5pt）并变淡（最多 45%），十分之一一档，
  高于 120pt 的视图不处理。按布局计算位置，不用绘制时的 `visualEffect`；直接加在每个视图上，不用逐子视图包装的容器。
- **优化过程（Veer 测试副本，正式曲线，活动窗口）：** 绘制时模糊：内存 110 → 157 MB，开关中位帧 17–20 → 25–28 ms；只淡化：内存同样 157 MB（成本来自 `visualEffect` 本身）；按布局但用包装容器：内存 115 MB，中位帧仍慢（空容器本身就慢 3–9 ms）；
  按布局并直接加在视图上：内存 111–112 MB，CPU 约 +1%。另：中途两个副本因补丁文件名不匹配实际没有打补丁，结果作废并重测。
- **结果（最终源码构建的副本）：** 输入框内透出（滚动后减空对话，均值/95 分位）：浅色 2.17/13 → 1.28/6，深色 8.47/21 → 3.06/9；无内容时两版逐像素相同；输入框旁边距一列没有阶跃。
  面板开关：中位帧 17.6、20.5 ms（正式版 17.1–19.6），最慢 5% 帧 108–118 ms（正式版 102–103），即仍有约 5–16 ms 的增加；流式回复在波动内。
- **检查：** verify.sh 通过（515 项，新增 3 项 `ComposerSofteningTests`）。`dist/Veer.app` 已重建并通过签名校验，含该实现、无测试代码，与验证副本源码一致（除测试入口）；未启动。系统代理关闭，未改动。未提交。
- **NOT VERIFIED：** 正式应用本体（只验证了同源码的隔离副本）；系统 Liquid Glass 设置、减弱透明度、增强对比度（需用户改设置，脚本 `.build/probe/minrepro/run-glass-test.sh`）；macOS 26、14、15；VoiceOver（模糊变淡不影响辅助功能树，但未实测）；文本选择跨越输入框边缘时。

## 输入框边缘与阴影：保留系统原生（2026-11-17，Claude）

- 用户在 `dist/Veer.app` 的截图里指出的“分割线”是输入框玻璃自己的边缘和阴影（标注为 A）。逐像素：输入框上方一直平到 254.2，顶边 1 像素边线（236.5），上方没有阴影；
  下边以下阴影从 248 平滑回到 254.2，约 17pt，没有阶跃，不是被裁掉的阴影。面板背景其他位置没有阶跃。
- 独立的最小复现（约 30 行 SwiftUI，一块常规玻璃圆角矩形放在白底上，活动窗口，不含 Veer 代码）画出同样的特征：顶边 1 像素边线（238），上方无阴影，下方阴影约 15pt 从 249 回到 255。
  公开 API 的 `Glass` 只有 regular / clear / identity、tint、interactive，不能调这条边线和阴影。比较了常规、clear、常规加四周应用阴影三种，用户选择保留系统原生，不加应用自己的阴影。代码没有改动。
- 测试中发现：系统代理在测试期间被打开，指向 `127.0.0.1:7890`，该端口无人应答；例外列表不是 Veer 写的格式，当时运行着 ClashMac 的辅助进程。Veer 和测试都没有启动内核或改代理，未做任何更改，已告知用户。

## 面板底色分割线（2026-11-17，Claude）

- **根因（实测，不是推断）：** 分割线是系统滚动边缘效果自己画的 `Separator` 图层（delegate `_UIScrollEdgeEffectLayerDelegate`，0.5pt 高，贯穿整宽），在面板的两条栏的边上各有一个，下面那块区域同时显得深一些。
  它在栏的边缘没有玻璃贴近时显示，与 `.soft` / `.automatic` 无关，`scrollEdgeEffectHidden` 也去不掉：标题栏没有玻璃时一直显示；有建议卡片时在卡片下显示；
  输入框长到两行以上、用户滚动后“回到最新”按钮出现时（按钮画在栏里、越出栏的边界）在输入框上方显示；Agent 页输入框两侧留 24pt 时一直显示（12pt 不显示；宽窗口里输入框止于 760pt 阅读宽度也显示）。
  另外对话在面板里画了自己的窗口底色，和面板玻璃是两层底，色调在栏的边界处变化。
- **单变量实验（同一副本，环境变量切换，每次一个）：** 去掉对话底色、底部边缘 hidden / automatic / hard、safeAreaInset 代替 safeAreaBar、去掉输入框玻璃、去掉面板玻璃、顶部边缘三种设置、标题上玻璃、去掉“回到最新”、Agent 页去掉底色、Agent 页 12pt 边距、宽窗口。
  每次记录图层树里 Separator 的位置与不透明度、面板边距一列的亮度。没有 Footer 底色、输入框外层容器材质或额外遮罩——这些在当前代码里本来就不存在。
- **修改：** 面板里（macOS 26 起）对话不画底色，面板玻璃作为唯一的底；标题行（连同建议）放在一块玻璃上，单独时是胶囊形；“回到最新”移到对话的叠加层，按栏的实测高度放在输入框上方；
  Agent 页（宽度不定）改回普通底部安全区加页面底色渐隐。macOS 14 / 15 不变。
- **验证（真正的活动窗口，关闭按钮为红色，标明了；macOS 27.3，1080×720 等，中文）：** 修改前：标题下一条线、两行草稿滚动后输入框上方一条线、建议卡片下一条线、Agent 页输入框上方一条线，浅色深色都有。
  修改后：面板（浅 / 深、空对话、长对话、两行草稿滚动后、建议、配置提示、520pt 宽面板）Separator 不显示或不存在，边距一列从标题到底部只有柔和渐变、没有阶跃；Agent 页（浅 / 深、1600pt 宽窗口）没有 Separator，一列亮度不变。
  性能与上一版在轮间波动内（流式回复开关 hitch 49 → 52，帧间隔 P95 相同）。
- **检查：** verify.sh 通过（512 项）。`dist/Veer.app` 已重建并通过签名校验，未启动；副本与正式版这三个文件逐字节相同。`scutil --proxy` 前后一致，没有启动内核。未提交。
- **NOT VERIFIED：** 正式应用本体；macOS 26、14、15；系统 Liquid Glass“透明 / 着色”、减弱透明度、增强对比度（需要改系统设置，没有改）；输入框获得焦点时；流式输出中途；VoiceOver。
  Separator 的显示规则是测出来的，不是公开文档，系统更新后可能变化。

## 输入框改为玻璃并放进底部栏（2026-11-17，Claude）

- **根因：** 上一轮为避免玻璃叠玻璃，面板里的输入框改成了 5% 底色加细边（`ComposerSurface`），没有任何模糊，后面的对话文字清晰地透过来，和占位文字叠在一起；
  输入框所在的底部是普通 `safeAreaInset`，系统不对它做滚动边缘效果，底下另有一层手画的页面底色渐变。用户截图里输入框以外没有横向色差（逐像素扫描，输入框外一直是 `FE`），看到的“分割”就是这块灰色矩形的上边。
- **修改：** 输入框在面板和 Agent 页都用 `glassSurface`（macOS 26 起 `glassEffect(.regular)`），加在内边距之后，覆盖输入、按钮和内边距。macOS 26 起用 `safeAreaBar(edge: .bottom)` 放置（`ComposerBar`），
  对话已有的 `.soft` 底部边缘随之生效，手画渐变只留在 14 / 15。“回到最新”改为圆形玻璃图标按钮，按自身测得的高度放在输入框上方 8pt。
  另修了一个旧问题：示例或“问 AI”放进的草稿在输入框还没有宽度时测量，停在一行高、第一行被裁掉；面板拉宽拉窄后也不重算。现在输入框宽度一变就重新测量（有测试，去掉修复时失败）。
- **截图（隔离副本，macOS 27.3，1080×720，中文，标明窗口状态）：** 修改前后、浅色 / 深色、活动窗口，以及浅色非活动、两行草稿、滚离底部出现“回到最新”、Agent 页。**更正（同日）：** 这一节标为“活动窗口”的截图其实都是非活动窗口（关闭按钮是灰色）：后台启动的副本调用 `NSApp.activate()` 不会成为活动应用。见下一节。
  修改后输入框后面的卡片和文字是模糊的，占位文字和草稿清楚，输入框外没有色差；Agent 页输入框上方那条线是下一张卡片的上边框（随内容移动），不是背景分割。
- **性能（后台副本，正式曲线，20 次开关）：** 概览、连接（100 条每秒更新）在轮间波动内。流式回复同时开关面板：hitch 前 64 / 80 / 79，后 108 / 85 / 105，帧间隔 P95 高 7–12 ms，
  可能是玻璃随身后流式内容的变化重新采样。没有找到不放弃玻璃又能消除它的办法，保留并记录。
- **检查：** verify.sh 通过（512 项）。`dist/Veer.app` 已重建并通过签名校验，未启动；副本与正式版的输入框和对话源码逐字节相同。`scutil --proxy` 前后一致，没有启动内核。未提交。
- **NOT VERIFIED：** 正式应用本体；macOS 26（只在 27.3 上看过）、14 / 15；系统 Liquid Glass 的“透明 / 着色”设置、减弱透明度、增强对比度（都需要改系统设置，没有改）；VoiceOver；输入法输入；输入框获得焦点时的样子（截图中未确认焦点状态）。

## 玻璃面板：原型与正式版的外观差异（2026-11-17，Claude）

- 用户对比的“原型”截图是隔离副本的截图，和正式版是同一份源码（测试文件只注入样例数据、摆放窗口，没有任何外观代码），没有另一套原型实现。
- 差异来自窗口状态：测试副本按用户要求在后台运行，窗口不是活动的。macOS 对非活动窗口里的 Liquid Glass 不画阴影、边缘更淡；活动窗口里有柔和阴影和更深的边。工具栏的玻璃同样如此。
  在用户截图同样条件下（860×720pt、中文、内核停止、配置提示）截取后台副本，排版与用户截图一致，外观与“原型”一致。SDK 的 `Glass` 只有 `regular` / `clear` / `identity`、`tint`、`interactive`，没有控制这一点的接口。
- 用户决定：保留系统原生玻璃，活动与非活动时的外观都交给系统。代码未改动。
- 以后看玻璃外观时注意：后台截图代表非活动窗口，不能当作活动窗口的样子。

## Agent 面板改为浮动 Liquid Glass（2026-11-17，Claude）

- **实现：** `AgentPanelColumn` 原来是页面底色 + 细边 + 裁剪的圆角容器。改为：内容先裁剪到圆角形状，再用已有的 `glassSurface(in:)` 加系统常规玻璃（macOS 26+ 为 `glassEffect(.regular, in:)`，14/15 为 `.regularMaterial` 加细边），
  去掉自己的底色和边框；“增强对比度”时另加一圈分隔线色的边。圆角 16pt、上 / 右 / 下及与页面的间距 8pt 不变，仍计入 `PanelRevealLayout` 的面板宽度，玻璃是面板视图的背景，随 `PanelPush` 变换和内容一起移动。
  没有用 `GlassEffectContainer`、`.interactive()` 或 `.clear`。输入框在面板里改为低对比度底色加细边（`ComposerSurface`），避免玻璃叠玻璃；在 Agent 页仍是自己的玻璃。标题栏、软滚动边缘（`safeAreaBar` + `.soft`）、配置提示、建议堆叠没有改动。
- **逐帧（2 秒线性，隔离副本，后台运行）：** 概览深色 / 浅色开收、连接 100 条每秒更新（深色、浅色）、代理 650 节点深色、请求 100 条、中途反向、动画中改窗口宽度。玻璃外壳与内容在每一帧一起移动，没有看到玻璃闪烁、边缘错位或采样异常；
  连接和请求表格的列相对边缘额外位移 0 pt、表头与单元格相差 0 pt。看了开、收、中途、静止各帧。
- **性能（正式曲线，1080×720，同一台机器、同样的样例数据；每种 2 轮 × 20 次开关）：** Instruments hitch 计数（18 次开关、开关后 320 ms 内，开+关合计）：
  概览 31 / 35 → 26 / 27；650 节点 22 / 28 → 25 / 30；连接 100 条 17 / 37 → 25 / 21；流式回复 62 / 49 → 47 / 40。
  不挂 Instruments 的帧间隔（开关后 0.6 s 内，P50 / P95 / P99 ms）：概览 19.6/102.4/118.8、16.7/93.2/103.0 → 16.7/94.3/102.0、16.7/88.8/100.6；
  节点 27.3/106.0/128.7、32.7/88.1/106.0 → 28.6/88.1/116.8、28.7/88.0/105.4；连接 17.4/80.6/97.0、16.7/79.7/90.7 → 16.7/80.2/93.1、16.7/83.6/104.6；
  流式 21.5/113.3/128.4、16.7/104.2/116.4 → 19.1/104.9/111.6、19.9/110.5/137.1。CPU 时间和内存占用在 2% 以内。结论：在轮间波动之内，玻璃没有带来可测的开销。P95 约 90–110 ms 是改玻璃前就有的每次开关一次的停顿。
- **检查：** verify.sh 通过（511 项）。`dist/Veer.app` 已重建并通过签名校验，未启动。测试前后 `scutil --proxy`、DNS 一致，没有启动内核。未提交。
- **NOT VERIFIED：** 真实应用；macOS 14 / 15 的材质回退（只编译通过）；macOS 26（本节所有截图和测量都在这台 macOS 27.3 上，用 27.2 SDK 构建）；减弱透明度、增强对比度、减弱动态效果、VoiceOver、全屏、左侧边栏收起时；
  配置不匹配提示和多条建议展开在玻璃面板里的逐帧（只看了静止帧中建议堆叠的样子）；GPU 占用（没有可用的测量方法）。

## 请求表格与节点网格（2026-11-17，Claude，接上一节）

- **请求页表格：** 原来是 SwiftUI `Table`，面板一动就按终点宽度隐藏列并用 `.id(hiddenColumns)` 整个重建。改为和连接页共用原生表格（`ConnectionsTable(rows:closed:…)`），列结构固定、边缘淡出。
  逐帧（2 秒线性，隔离副本，模拟 100–300 条已结束请求）：静态、每秒新增一条、选中并纵向滚动、中途反向、动画中改窗口宽度、横向滚到头后收起、浅色，
  各列相对边缘的额外位移都是 0 pt，表头与单元格相差 0 pt，表格实例始终一个。看了开、收、面板旁静止各帧。
- **代理页节点网格：** 试过把 `SteadyGrid` 换成逐帧过渡的 `BlendedGrid`（非懒加载）。650 个节点、正式曲线、18 次开关：懒加载 31–39 次 hitch / 1.65–1.73 s，
  逐帧过渡 73 次 / 5.3 s（1 轮有效，另 1 轮窗口被完全遮住作废）。代价是三倍，已放弃，保留 `SteadyGrid`：列数仍在动画开始前（展开）或结束后（收起）换一次。
- **测试方式改动：** 用户要求测试窗口不要显示在最前。探针副本改为后台启动（`open -g`）、不激活、不置顶，窗口移到屏幕右缘只露出一条；每轮记录窗口是否在绘制，被完全遮住的轮次作废。
  原先放探针脚本的临时目录被系统清空，已从会话记录重建到 `.build/probe/`（git 忽略）。
- **检查：** verify.sh 通过（511 项：33 UI、139 Proxy、300 Core、39 App）。`dist/Veer.app` 已重建并通过签名校验，未启动。测试前后 `scutil --proxy` 一致，没有启动内核。未提交。
- **NOT VERIFIED：** 真实应用和真实请求数据；请求表格的 hitch 没有单独测；12 小时制下时间列会被截断（需要 78–84 点）；中文界面、VoiceOver、减弱动态效果、macOS 14。

## 连接表格的面板动画（2026-11-17，Claude，重开问题 04 / 08 的连接部分）

**之前的验证范围错了：** 只测了内核未运行的空状态。这次全部用带行的表格测（隔离样例副本、模拟连接 0 / 10 / 100 / 1000 条，稳定 ID，每秒或每 250 ms 更新流量、速率，可选增删行）。

**实现：** `ConnectionsTable` 是 `NSViewRepresentable` 包的 `NSScrollView` + `NSTableView`（`.firstColumnOnlyAutoresizingStyle`），不是 SwiftUI Table。

**根因（逐帧记录 AppKit 几何，2 秒线性动画，1080×720）：** 面板一动，页面就按“终点宽度”一次性隐藏时长、规则、代理链三列并把列宽重置（`ConnectionsTable.update` 里按 `hiddenColumns` 设 `isHidden` 和 `width`，
调用处是 `ConnectionsView.table` 的 `targetWidth.map(hiddenColumns(forWidth:))`）。第一帧主机列从 177 pt 变成 542 pt，其余各列一帧内右移 365 pt，然后再随面板连续收回；
收起时第一帧三列一次性回来、主机列回到 150。筛选栏用 `ViewThatFits` 在“带标签”和“不带标签”两种排法间切换，选择器在动画中途换位置。
SwiftUI 每帧都在改 `NSScrollView` 的 frame，AppKit 没有另做一套动画，不存在二次插值；实时数据更新不重启布局，但每次刷新重新生成可见单元格。

**修改：** 列结构固定，随视口每帧给越过边缘的列淡出（`ConnectionsTable.trailingAlpha`、`ConnectionTableView.fadeTrailingColumns`、`FadingHeaderCell`），横向可滚动；
筛选栏选择器固定在左侧、去掉外置标签；刷新时原地更新单元格文字。

**逐帧结果（最终源码构建的副本）：** 相邻两帧之间，各列相对边缘自身位移的额外移动：修改前 365 pt（开）；修改后 10 个场景均为 0–0.5 pt
（10 条、100 条每秒更新、1000 条带增删、中途反向、动画中改窗口宽度、选中一行并纵向滚动、横向滚到头后收起、浅色，线性 2 秒；100 条和 1000 条的正式曲线）。
表头与单元格的列边界在全部约 1000 帧里相差 0 pt；表格实例始终是同一个；没有隐藏列，除主机列外列宽不变。实际画面看了深色开 / 收、浅色中途、选中行、横向滚动、正式曲线收起各帧。

**Hitch（正式曲线，18 次开关，开关后 320 ms 窗口内，次数 / 总时长）：** 空状态 23 / 0.83 s；10 条静态 25 / 0.97 s；100 条每秒更新：改单元格刷新前 44–45 / 1.45–1.55 s，之后 34 / 1.22–1.23 s；
1000 条带增删 44 / 1.93 s。线性 2 秒下修改前后（100 条、250 ms 更新）32 / 0.90 s → 28 / 0.47 s。正式曲线没有“修改前”的数据。

**检查：** verify.sh 通过（510 项：33 UI、139 Proxy、300 Core、38 App）。`dist/Veer.app` 已重建并通过签名校验，未启动。测试前后 `scutil --proxy`、DNS 一致，系统代理和 TUN 没有动过，没有启动内核。未提交。
**NOT VERIFIED / Not Visually Verified：** 最终 `dist/Veer.app` 本体连真实 Mihomo 和真实连接时的动画（只在同源码构建的隔离副本上用模拟连接验证）；筛选已选中某进程 / 策略组时的动画；
减弱动态效果；中文界面下的筛选栏；VoiceOver；macOS 14。表格没有排序功能，不适用。`/macos-visual-audit` 和 `/apple-design-review` 这轮没有跑。

## 启动性能（2026-11-16，Claude，问题 03）

**结论：** 慢的不是内核，是 Veer 启动内核之前准备配置的那几秒。内核本身 25–160 ms 就绪。

**测量方法：** 独立的基准程序调用 Veer 自己的 `VeerProxy`/`VeerCore`，在数据副本上跑（两份真实配置的副本，独立目录，随机端口，随包 Mihomo），
每个阶段用 `ContinuousClock` 计时，就绪用 2 ms 轮询。没有启动 Veer 应用，没有改系统代理或 TUN。每组 10 次（切换配置 5 次，Provider 场景各 3 次，冷 geodata 1 次）。

| 场景（到控制器就绪，ms） | 修改前 P50 / P95 | 修改后 P50 / P95 |
|---|---|---|
| 小配置（74 节点、9263 条规则、7 条“我的分流”修改），首次启动 | 3213 / 3236 | 1138 / 1212 |
| 大配置（247 节点、4110 条规则、1 个 provider） | 4457 / 4652 | 147 / 162 |
| 切换配置后启动（每次新进程），小 / 大 | 未测 | 1099 / 1107，139 / 152 |

修改后到“首次经代理的请求成功”：小配置 P50 1686 ms、P95 1951 ms（修改前 3727 / 4275）。大配置的副本没有带上节点选择记录，默认节点不通，这一项没有数据。

**各阶段（ms，P50，修改前 → 修改后）：** 小配置：应用“我的分流” 2843 → 882，生成运行配置 149 → 35，其余合计约 55 不变；
大配置：生成运行配置 4365 → 63，其余合计约 70 不变。进程创建 0.6，内核从启动到应答：小配置约 165，大配置约 22。

**原因与修改：**
- `ConfigImporter.readableUnicode` 每替换一个 `\U` 转义都从头重新定位，国旗 emoji 多的订阅是平方级：大配置每次启动、每次重载 4.3 秒。改为一次扫描。
- 重放“我的分流”时对每条规则单独做一次 YAML 解析，而 Yams 每次解析都读一遍整个进程环境变量（0.2 ms）：9263 条规则 × 7 条修改。默认编码改为只读一次。
- `ConfigDocument.parse` 和 `SourceLines` 用 Foundation 的字符串搜索找 Tab 和 CRLF，大文本每次 30 ms，每条修改约 5 次。改为按字节查。
- 运行配置里每条置顶规则各扫一遍全部规则行，改为一次放入。
- 就绪轮询 100 ms 一次且就绪后多问一次版本，改为前 2 秒 20 ms 一次，不再重复询问。

**新发现并已修：** Provider 链接慢或不通且没有缓存时，内核 30 ms 就应答并监听端口，但 10–16 秒内丢弃所有连接（先读节点列表再读规则集，不通的每个等 5 秒）。
原来 Veer 这时已显示运行中并打开系统代理，所有应用在这段时间断网。现在等内核真正承载流量（见 SPEC 4.3）。实测 Veer 的判定时刻与真实可用时刻：
8 秒慢链接 16.1 s / 16.7 s，不通 10.1 s / 10.3 s，有缓存 0.03 s / 0.3 s，两份真实配置在控制器就绪后 5–20 ms 内判定可用。冷 geodata（空目录、大配置，1 次）：下载 MMDB 0.77 s，控制器就绪 0.9 s。

**检查过、没有问题或没有改：** 没有固定 sleep 等内核；geodata 只在缺失时下载；启动不触发 provider 更新；测速、出口检测、服务检测都在就绪之后且不阻塞；
配置准备都在后台线程。策略组检查做了两次（合计 7–24 ms），保留：第一次要在 TUN 服务之前拦住坏配置。停止内核 25–50 ms。

**生效配置的磁盘缓存（同日追加）：** 带“我的分流”修改的配置原来在应用启动后的第一次启动还要约 0.9 秒重放修改。现在结果存在
`cache/effective/<id>.json`（仅用户可读，不进备份），键是配置文本、分流层文件和程序本身（大小与修改时间，每次构建和更新都变）的 SHA-256；
任何一项变了就重算，文件损坏或读写失败只是重算一次。没有分流层的配置不缓存。实测小配置（每次新进程，10 次）：应用“我的分流” 882 → 26 ms，
到控制器就绪 P50 260 ms、P95 264 ms（未命中 1 次：1219 ms），到首次经代理的请求成功 P50 770 ms、P95 857 ms。

**检查：** verify.sh 通过（509 项：33 UI、139 Proxy、300 Core、37 App）。`dist/Veer.app` 已按此版本重建并通过签名校验，未启动。未提交。
**NOT VERIFIED：** 真实应用里的启动（时间线日志、`startup.txt`、慢 provider 时保持“正在启动”且系统代理不动）；TUN 开启时的启动和 TUN 服务检查耗时；
系统代理设置耗时；整机断网；真实的 233 节点配置（这里的大配置是 247 节点）；P95 只来自 10 次样本。

## Agent 面板改为加宽窗口（2026-11-14，Claude，替代附属侧窗）

用户试用后选定 Telegram Desktop 第三栏的做法（参考其 `resizeForThirdSection` / `closeThirdSection`）：面板回到窗口内的原生分栏，
打开时窗口一次性向右加宽一个面板宽度，正文宽度不变；右侧放不下时同时左移，最宽到屏幕宽度；关闭时恢复原位置和大小，
期间移动或改过大小则只收回面板宽度。全屏、已缩放或已占满屏幕宽度时不改窗口，面板占用正文宽度并保留分隔条动画。
附属侧窗 `AgentSideWindow` 已删除；保留面板“隐藏”按钮和截图模式不写回真实数据的修复。规则在 `PanelWindowGrowth`，有单元测试。

**测量（本会话，独立样例，每种 18 次开关 × 2 轮，1080×720 深色中文）：** 概览/节点地图 hitch 次数：
压缩正文 24、17 / 27、30；附属侧窗 28、28 / 23、24；逐帧加宽窗口 137、140 / 138、142（每帧重建窗口表面，已放弃）；
一次性加宽 18、18 / 18、18，即每次开关一次约 85–100 ms 的停顿。各次记录的正文宽度恒为 1079pt，窗口在 1080/1460 间切换，
靠近屏幕右缘时左移后关闭恢复原位。一次性加宽不是最顺滑的方案，选择它是为了单窗口且正文不重排。

**检查：** verify.sh 通过（466 项：27 UI、111 Proxy、294 Core、34 App）。已按此版本构建并替换 `dist/Veer.app`（签名通过，未启动）。
**审查后（同日）：** 设计审查发现切到 Agent 页再切回会让窗口缩小再变宽（Major），已改为只有亲手开关面板才改窗口大小，启动恢复也不改；关闭时按实际加宽量收回（屏幕宽度可能截断过）；SPEC 动画说明改为一次性改大小。新增 24k 场景（可缩放窗口中点开面板）：截图宽 1460pt，正文保持 1080 时的一行排法。截图前后真实 threads 修改时间不变。verify.sh 通过（466 项）。dist/Veer.app 已按修复后版本重建。已知未处理：平铺窗口会被加宽越过分块；进入引导页时窗口不收回。NOT VERIFIED：真实窗口中的加宽与恢复、平铺窗口、多显示器、VoiceOver、macOS 14。

## Agent 面板改为附属侧窗（2026-11-14，Claude）

用户选定：普通窗口中 Agent 面板是主窗口右侧的附属窗口（`AgentSideWindow`，AppKit 子窗口），随主窗口移动、
最小化和关闭，打开时不压缩正文；右侧空间不足时靠屏幕右缘覆盖主窗口右侧，从主窗口控件行下方开始，
工具栏的面板开关和启停按钮仍可见；全屏仍用原分栏。面板顶部新增“隐藏 Agent 面板”按钮；`⌘W` 在侧窗中只隐藏侧窗；
侧窗顶部拖动主窗口，撤销走主窗口的撤销栈；随窗口恢复时不抢键盘焦点。截图模式退出时不再写回真实对话和代理状态
（此前每次 snapshots.sh 都会重存真实 threads），截图可合成主窗口与侧窗。

**检查：** verify.sh 通过（465 项：20 UI、111 Proxy、294 Core、40 App；新增位置/宽度、覆盖、截图退出保护测试）。
截图看过 24、24c、24j（新覆盖场景）、25（全屏分栏）、05e、09q、18g、04，中英、浅深按场景；截图前后真实 threads
修改时间不变。Apple 设计审查：4 个 Major 中启动抢焦点、文档缺偏差已由审查修复，覆盖遮挡工具栏已改为从控件行下方开始并加隐藏按钮；
保留 Minor：侧窗标题行与全屏分栏顶部差约 14pt。
NOT VERIFIED：真实窗口中拖动/缩放主窗口时侧窗跟随、⌘W、侧窗聚焦时“显示/隐藏边栏”等菜单命令、启动焦点、
多显示器、VoiceOver、macOS 14。

## 开发进度核对（2026-11-14，Codex）

本轮核对时，本地与远端 main 均为 `6a697cb`（PR #23），已包含发布仓库归并、公开访问及概览/节点地图动画优化。
工作区另有未提交的 Agent 独立侧窗实现：普通窗口使用附属 NSPanel 保留正文宽度，屏幕右侧空间不足时覆盖窗口右侧，
全屏使用原分栏；包含位置/宽度测试、截图合成及截图退出时不写回真实数据的保护。该实现尚未交付，不记作完成。

本轮实际运行 `bash .claude/scripts/verify.sh`，格式、严格 lint、构建及全部测试通过；App 层 38 项，
其中侧窗位置 4 项与截图退出保护 1 项为新增。构建保留未改动的 `PageToolbar.swift:13` 编译警告。
本轮未改产品源码、未启动真实应用、未替换安装包或发布。侧窗的截图审查、独立设计审查、真实窗口交互、
macOS 14、VoiceOver、全屏/多屏仍为 NOT VERIFIED；下一步先完成隔离样例验收，再提交这项改动。

## 概览与节点地图随面板换排（2026-11-14，Claude）

分支 `fix/macos-panel-heavy-pages`。Agent 面板开关时，概览卡片行和节点地图按面板停下后的目标宽度排：
概览只在动画开始时换排一次；地图地区卡片列数按目标宽度固定，图例按地图卡片停下后的内宽换行，
不再途中在一行和两行之间来回；国家轮廓和覆盖色画成图片后缩放（按停下后的宽度画，每次开关画一次），
选中国家描边实时画，增强对比度下整张地图实时画。`NodeMapLayout` 收拢三条宽度规则并有单元测试。

**测量（本会话，独立样例）：** HEAD 与本改动各建一个探针 app（独立 Bundle ID、临时 Store、无内核、
Agent 不落盘），代码驱动 20 次开关、去掉 2 次预热，Instruments 只录 Hitches + os_signpost，
统计每次开关 320 ms 窗口内的 hitch；1080×720、深色、中文、macOS 27.3，基线与改动交替运行。
概览：36/37 次（1200/1250 ms）→ 22/20 次（983/950 ms）。节点地图（10×65 个唯一节点）最终版：
61/54 次（1367/1300 ms）→ 32/29 次（1150/1067 ms）。约减半，但每次开关仍有约一次 hitch，尚不顺滑。
单机两轮，不是统计结论。

**检查：** verify.sh 通过（458 项：20 UI、111 Proxy、294 Core、33 App）。截图看过 18c/18e/18f/18g/18h、
04j、24、24c（浅深、中英按场景），修掉了 18c 图例撑宽整页的问题；新增 1440×900 的 18h、04j 场景。
Apple 设计审查无 Critical/Major，按其 Minor 修了线宽随缩放变细、增强对比度不重画和 1180 常量。
保留 Minor：窄宽度下图例分隔线可能落在行尾（改动前已有）。
NOT VERIFIED：增强对比度实机、面板移动中的实际画面、VoiceOver、macOS 14、全屏/多屏。

## 发布仓库归并（2026-11-14，Codex）

`SpectreAX/veer-releases` 的 1.0.0–1.0.6 共 7 个 Release、14 个附件已迁入 Veer Releases，
最新保持 1.0.6。DMG 原字节、原签名不变，迁入 appcast 只改下载仓库路径。原始说明、appcast、
发布日期和校验值保存在 [发布归并记录](releases/README.md)，README 和 Git 历史以非压缩 subtree 保留。
旧仓库已更新迁移说明并确认 archived=true；旧公开 feed 和最新 DMG 仍返回 HTTP 200、摘要不变。

发布脚本和源 Info.plist 已切换到 Veer；后续发布要求远端已有 `macos-v<版本>` 源码标签。
用户随后明确选择公开 Veer，仓库已改为公开，新附件和 feed 无需登录即可访问。
旧安装包仍检查旧地址，不会因本次归档自动切换。迁移已安装客户端需另行安排新版本/过渡版本
或手动安装，不伪造 1.0.6 升级。公开访问的本轮验证见发布归并记录和交接文档。
公开后重新匿名下载全部 14 个附件，HTTP 200、摘要和大小均正确；新 feed HTTP 200，7 个 DMG
的 Ed25519 签名通过。最新 DMG 校验、只读挂载及包签名通过，确认随包仍是旧 feed；未启动应用。
旧归档迁移提示已更正为公开访问并恢复 archived=true。本次重新运行完整 verify，仍为 448 项通过。
下次获授权发布新版时，可只更新旧 latest appcast 指向 Veer 新包来过渡，具体步骤见 RELEASE.md。

本轮完整 verify 通过 448 项（20 UI、111 Proxy、294 Core、23 App）；14 个新附件实际下载并校验，
7 个原 DMG 的 Ed25519 签名验证通过。脚本隔离检查、plist、语法和 diff 检查通过。
未发布新的开发构建，未启动真实应用；Sparkle 端到端升级与实机项 NOT VERIFIED。
交付分支为 `codex/unify-releases`，基于 main@0533e50；主线交付见该分支的提交/PR 记录。
此前动画修复安全保存在 `codex/macos-motion-profile`（源码6b2b6ff，交付文档至87c6501），未混入历史发布。
## 动画定位方案（2026-11-13，Codex）

执行分支 codex/macos-motion-profile，基线 main@0533e50。本轮已实现并验收：概览按当前proposal同帧排版，提问栏移到原生safeAreaInset底部独立保留区，配置名交给系统Text截断；连接指标仅刷新prepared∪visible单元格并保留全缓存/固定列。没有截图遮罩、逐帧高度状态或分栏驱动改动。

最终完整verify PASS454（20UI+111Proxy+294Core+29App），日志 .codex/local/motion-20261113/native-title-final-verify.log。独立查看52张inset状态图+40张最终标题图及新动态关键帧，Critical0/Major0，保留底部滚动锚点偏移Minor。轻量呈现对照18次热开合含100ms收尾：hitch45→14（749.99→233.33ms），这是本轮单次样例改善，仍有偶发掉帧，不保证所有页固定FPS。无收益/退化的高度动画、Layout.Cache、逐帧panel比例实验均已撤回。

详细修改、证据、未覆盖项与下一步见 [审查报告](reviews/2026-11-13-panel-motion.md)、根plans/README.md及.codex/HANDOFF.md。macOS14、VoiceOver、全屏/多屏和最终650节点压力场景仍NOT VERIFIED。修复源码已提交为6b2b6ff并推送到origin/codex/macos-motion-profile；用户要求的开发构建已完成，Apple Development签名/深度严格校验和本次重跑454项检查通过。构建交付记录见.codex/HANDOFF.md。用户随后要求替换，已于23:40将已签名构建安装至原Developer/Veer/macos/dist/Veer.app，原包按时间戳备份，签名和摘要一致；未启动应用、未更改代理/TUN或发布Release。

## Android 仓库归档迁移（2026-11-13）

用户要求将 GitHub 的 `SpectreAX/veer-android` 合并到 Veer 的 `android/deprecated/`，并归档原仓库。
采用不压缩历史的 Git subtree 导入默认分支 `main@7f1af61ded6785d366629227047832a6327268e2`；
原始提交和文件保留，Git LFS 对象迁往 Veer，其他分支继续保留在原只读归档仓库。
根 README、AGENTS、忽略规则和共用工作流同步更新。Android 历史树不参与当前 macOS / iOS 构建。
本地独立 Android 检出的未提交改动，以及原工作区内未完成的 macOS 修复，均不混入本次迁移。
本次验证范围为迁移树一致性、源提交可达性、LFS 对象完整性和文档路径；不把迁移当成应用构建或运行验收。

## AirBuild 导入基线（2026-11-11）

保留现有 macOS 14+ SwiftPM 客户端，没有转换为 iOS，也没有改功能、版本号或测试。
AirBuild 的本地构建配置位于 `.airbuild/airbuild.yaml`，沿用原打包和验收脚本，自动准备固定版本的 Mihomo。
本次在 macOS 27.2 / Xcode 27.2 / Swift 6.4.2 / Apple Silicon 上：原生应用构建和深度严格签名检查通过；
原始 `verify.sh` 的格式、严格 lint、构建和测试通过，421 项通过、17 项可选测试跳过、0 失败。
真实发布内核集成测试已运行。测试产物为临时签名，未公证，不能验收 TUN；没有推送、打标签或发布。
证据与具体运行编号见 `.codex/HANDOFF.md` 的 AirBuild 段和 `.airbuild/artifacts/independent-native-verification.json`。
隔离示例数据截图检查通过：9 个主窗口场景的中英文、深浅色共 36 张，加 8 张静态 TUN 提示；
实际查看了其中 8 张主窗口代表图，未发现阻塞性的静态渲染问题，其余图片未逐张审阅。
截图不代表真实联网或交互验收。真实窗口交互、键盘、VoiceOver、macOS 14、系统代理 / TUN 仍为 NOT VERIFIED。

## iOS 原型的许可例外（2026-11-12）

Owner 批准：`ios/` 里的 iOS 原型把固定版本的 Mihomo（v1.19.29，GPL-3.0）编进 App 进程内运行（`ios/core` → `MihomoCore.xcframework`）。
这个例外**只适用于这个不对外分发、只在模拟器里评估的原型**：不上 TestFlight、不进 App Store、不发给任何人。
Mac 版“Mihomo 作为独立进程运行”的规则不变，这里不改 Mac 的任何做法。
在任何形式的分发之前，必须先换掉内核（App 只通过 `ProxyCore` 协议使用内核，就是为了能替换），或者重新做许可决定。
2026-11-11 暂停 iOS / Android / App Store 的决定仍然有效；这个原型只用于评估。

## Agent 面板真实分栏重构（2026-11-11，Codex）

用户随后明确要求正文与面板都完整可见，直接重构。当前采用 SwiftUI HSplitView 保留同一视图树，由 AppKit 驱动真实分栏。移除页面截图叠加；连接、代理按目标宽度选择列集，概览按实际宽度换排。回归测试 441 项通过（含中间 SwiftUI 宽度提案），隔离 Computer Use 验证三页开关、反向、配置 AI 后的关闭焦点、Agent 页往返与 600 连接 / 400 节点压力样例。直接 frame 优化虽回调快但实际画面未移动，已撤回。保留真实更新 SwiftUI 的原生 setPosition 路径，大列表与首次切换仍有卡顿，约 16ms 完整帧门槛未通过验收；修复后的用户真实窗口尚待验收。源码和并行继承改动尚未提交。

实现与证据边界见[真实分栏重构记录](reviews/2026-11-11-panel-restructure.md)。[此前 issue 方向交接](reviews/2026-11-11-animation-handoff.md)保留作调研记录。

## 连接表改为幕布式裁切（2026-11-12，用户选定）

Issue #15 的 B（真实分栏）落地后，连接表仍在动画开头跳一次：打开时三列同时消失，关闭时七列挤回窄表格、文字被截断。
重新选型后用户选了“列不动、页面右缘遮住或露出靠右的列，保留并可横向滚动”。列顺序改为主机、进程、流量、速率、时长、规则、代理链；
不再隐藏列，`ConnectionsView` 里按宽度选列的代码已删除；表格用 `firstColumnOnlyAutoresizingStyle`，主机列最窄 150。
样例逐帧（1080×720、深色、中文）看过打开和关闭：列位置不变，无跳变。verify.sh 通过，新增列顺序和宽度不变的测试。
请求页仍是 SwiftUI 表格加按宽度隐藏列，未改。NOT VERIFIED：真实窗口、浅色、英文、860×560、VoiceOver、macOS 14。

## Claude 接续（2026-11-12）

Claude 恢复工作时没注意到 Codex 已在同一未提交分支上改成真实分栏，直接在其上继续改。最终保留：节点网格列数变化时原地替换
（`.id` + `.transition(.identity)`），避免每个节点卡片各自飞过其他卡片；`PanelResizeTests`。概览“按目标宽度提前换排”的改动已撤回
（即 Codex 关闭的竖排文字 Major）。样例逐帧（1080×720、深色、中文）看过连接、代理、概览两个方向：单层、清晰、连续。
真实内核 + 配置副本：连接、概览每帧 15–17 毫秒；代理页打开 14–19 毫秒，关闭前 6 帧 30–49 毫秒（截图本身占主线程）。
verify.sh 通过（447 项）。与 Codex 的重构一并合并。更正：连接页用的就是 Codex 的原生表格 `ConnectionsTable`，之前写“尚无视图使用”是错的。
- **压力样例跟进（2026-11-12）：** 10 组 × 65 个唯一节点，不截图直接量主线程间隔。代理页每次开关开头有一个 107–191 毫秒的间隔，
  之后 3–8 个 24–83 毫秒；连接页一个 59–67 毫秒；概览 4–6 个 25–77 毫秒。代理页开头那一下部分来自网格重建，改为同一个网格上
  关掉列数变化的动画后降到 73–90 毫秒（首次 176），其余不变。采样显示时间分散在 AttributeGraph 更新、排版和渲染，没有单一热点。
  大列表下仍未达到 16 毫秒。
NOT VERIFIED：中途反向、860×560、浅色、英文、真实窗口、全屏、多显示器、VoiceOver、macOS 14。

## 2026-11-11 主线进度核对（Codex）

- 本地与远端 `main` 均为 `76acb0f`。公开版为 1.0.6（build 7，`eac6e21`），已含左边栏动画与空策略组启动防护。其后合入的 PR #13、#14 改善右侧 Agent 面板开关时的页面跳变、连接表格重影，尚未随新版本发布。
- 本轮在 `76acb0f` 指定随附 Mihomo 重跑完整 `verify.sh`，格式、严格 lint、构建、438 项测试通过（UI 15、Proxy 111、Core 294、App 18）。本地 `dist/Veer.app` 仍标作 1.0.6 / 7，严格签名校验通过，二进制含发布后新增的 `PictureLeaving`。未启动或替换应用。
- 左边栏三页切换的逐帧检查、Agent 面板修正后的深色代理页和连接页采样见下方 Claude 记录。本轮未重复采样。真实窗口、全屏及多显示器下的最新 Agent 面板观感、macOS 14 仍待实机验收。

## 1.0.6（2026-11-11）

**已发布 1.0.6 / build 7（未公证测试版，tag `macos-v1.0.6`，合并提交 `eac6e21`）。** 包含 TUN 下分流热更新（后台服务版本 3，
兼容版本 2）、Agent 面板滑过页面、去掉帮助菜单里隐藏的 ⌥⌘S。带真实内核的 verify.sh 通过；应用 SDK 27.2、最低 14.0、
签名严格校验通过；DMG 校验并挂载确认为签名正确的 1.0.6；线上 appcast 返回 1.0.6，DMG 下载 200 且长度一致。
NOT VERIFIED：从 1.0.5 通过 Sparkle 升级、RELEASE.md 第 2 节实机检查、TUN 下热更新、macOS 14 VM。

## 续修边栏与失败恢复（2026-11-10 Codex 开始，2026-11-11 Claude 收尾）

**状态：已合并（PR #4，`0fb5108`），2026-11-11 发布为 1.0.5 / build 6（未公证测试版，tag `macos-v1.0.5`）。** 线上 appcast 已确认为 1.0.5；Sparkle 从 1.0.4 升级、RELEASE.md 第 2 节的实机检查和 macOS 14 VM 均 NOT VERIFIED。

- **边栏动画（Codex 实现，Claude 验证）：** 不再用 `NavigationSplitView` 自带的收起，`SidebarAnimator`
  逐帧移动原生分栏的分隔条；页面按途中实际可见的宽度排版，右缘不再被裁切；快速反向不再把
  860 宽的窗口撑到 1040。偏差已记入 `DESIGN_SPEC.md`。
- **菜单命令（Claude 修复）：** “显示 / 隐藏边栏”（⌃⌘S）改用 `FocusedValue` 跟随前台窗口，去掉了
  监听窗口通知的可用状态。Codex 记录的“菜单禁用”是探针没有模拟打开菜单时的刷新；补上后菜单可用、
  标题随状态切换，按 ⌃⌘S 能切换三页的边栏。
- **失败卡片（Codex 实现，Claude 修复设计审查 Major）：** 增加“管理配置 / 更新订阅”和更新进度。
  端口被占用、缺少内核这类失败会同步写回同样的错误，重试后画面和 VoiceOver 都没有变化；现在
  这种情况会显示并朗读“仍然失败（第 N 次重试）”，只在结果出来后才报。代理页上不再显示无效的
  “管理配置”。
- **概览状态卡（Codex 实现）：** 启动 / 停止按钮只保留一个，局域网地址单独一行，跨断点直接换排。
- **2026-11-11 本次会话实际验证：**
  - 全量 `verify.sh` 通过：15 UI + 105 Proxy + 294 Core + 13 App，共 427 项。
  - 隔离示例副本（独立 Bundle ID、示例 Store、启动 guard，截取本进程窗口，不需要屏幕录制权限）
    逐帧查看：860 深色、1080 浅色、860 带 Agent 面板、以隐藏边栏启动、减弱动态效果、全屏，
    概览 / 代理 / 连接的隐藏、显示和中途反向。窗口尺寸全程不变，没有裁切和闪跳。
  - 全部 121 个场景重新渲染，查看了 86（宽度、面板、边栏端点）、87（失败恢复）、07g、04* 的
    中英文、深浅色代表图。
  - 独立设计审查：Critical 0、Major 1（已修）、Minor 2（已修）。修复后没有再审。
- **11 月 11 日追加（用户反馈）：**
  - 切换页面时，收起的工具栏组在动画后段缩成两条细竖线。按用户要求改为和切到 Agent 一样的
    切换：留下的组换内容、宽度弹到新尺寸；要走的组不再单独缩小，而是借 `glassEffectID` 流进
    相邻的玻璃，出现时从相邻玻璃里流出。隔离副本逐帧确认（连接→工具 / Agent / 概览、
    工具→连接、代理→连接；1080 浅色中文，860 深色英文）。没有找到 macOS 27 关于工具栏切换的
    官方规范（HIG Toolbars 最后更新于 2025 年 12 月），依据的是 Liquid Glass 容器的出现/消失方式。
  - 窗口在后台时，边栏选中项没有蓝色底，图标却固定为白色而看不清；现在只在有蓝色底时为白色。
    隔离副本截图确认（浅色）；深色后台未能截到，NOT VERIFIED。
  - 用户再反馈：切到“工具”时，要走的组流进右侧玻璃像“弹走”，和出现时的原地淡入不对称。
    现在组的玻璃用 `glassEffectTransition(.materialize)`，出现和收起都在原地淡入淡出加模糊。
    隔离副本逐帧确认（连接→工具、工具→连接、连接→Agent；1080 浅色中文）；verify.sh 通过。
    深色、英文和窄窗口的这次改动 NOT VERIFIED，真实窗口 NOT VERIFIED。
  - 用户要求：对话所属的配置删除后自动归档、不能再发消息。`AgentStore.isArchived` 由配置是否存在推算；
    发送、应用、放弃、撤销、重做、重新生成和澄清选项都被挡住，列表有“已归档”一节，输入框换成说明和“新对话”。
    新增 `ArchivedConversationTests`，快照场景 09w、09x（中英、深浅、1080 和 860）已看过；verify.sh 通过。
    键盘、VoiceOver、真实窗口、macOS 14 NOT VERIFIED。
  - 随后改为“已归档（N）”折叠组（`DisclosureGroup`，默认收起，选中归档对话时展开）；快照 09y/09w/09x 已看过，verify.sh 通过。
- **已修（1.0.5 之后）：** SwiftUI 自动在“帮助”菜单放的隐藏“隐藏边栏 ⌥⌘S”（走原生 `toggleSidebar:`，
  绕过动画器）现在由 `StraySidebarItems` 在加入或变化时立即去掉快捷键和动作，再移出菜单。隔离副本确认：
  帮助菜单只剩“Veer 帮助”，⌥⌘S 不再响应，⌃⌘S 照常切换；verify.sh 通过，新增 `StraySidebarItemsTests`。
  真实窗口 NOT VERIFIED。
- **TUN 下分流热更新（1.0.5 之后）：** 之前 root 内核的目录 Veer 写不了，TUN 下每次改分流都重载配置。现在后台服务
  （版本 3）代写 `veer-hot/` 里的规则集文件（`HotRuleSetFiles` 校验名称、数量和大小），`HotRuleSetWriter` 按模式选本机
  或后台服务；版本 2 仍兼容，退回重载。`start()` 拆出 `launchCore`、`coreDidStart`、`controllerAnswers`，热更新代码移到
  `ProxyStoreHotRuleSets.swift`。带真实内核的 verify.sh 通过（新增 `HotRuleSetWriterTests`）。TUN 下的实际热更新
  只能由你开 TUN 验证：NOT VERIFIED。
- **Agent 面板开关时页面同步变化（1.0.5 之后）：** 之前面板用 SwiftUI 过渡滑入，旁边的分栏一开始就拿到最终宽度，
  概览立刻换成上下排列、右侧留出空白，面板再滑进来。现在 `ColumnReveal` 逐帧改变面板宽度，页面每帧按实际宽度排版；
  跨过断点时卡片用 0.22 秒移到新行列，左侧卡片在上层，右侧卡片从它下面经过。隔离副本逐帧查看概览（打开、关闭）、
  代理、连接；面板场景静态截图正常；verify.sh 通过，新增 `ColumnRevealTests`。真实窗口、减弱动态效果下的实际观感 NOT VERIFIED。
- **用户反馈：代理、连接页仍乱跳（真实数据）。** 用你的配置副本在隔离副本里启动真实内核（独立 Bundle ID、端口 17890、
  系统代理调用被替换为必然失败、TUN 关闭、不带 state.json；前后检查系统代理都是关闭）。发现逐帧重排每帧 30–70 毫秒，
  节点网格和连接表格逐级跳。改为面板滑过页面、页面只变一次宽度（见 DESIGN_SPEC）。概览试过排列交叉淡化，
  有重影和偏移，改回一步换好。复测：滑动中每帧 11–18 毫秒，代理、连接、概览打开和关闭各一次排版变化，无重影。
  真实窗口仍 NOT VERIFIED。
- **用户反馈：1.0.6 的面板动画仍不够顺滑（末尾页面一步跳变）。** 试过 SwiftUI 的 padding 动画（同样逐帧重排，23–53 毫秒）和
  不可插值布局（滚动内容不做几何插值，直接跳），都不行。现在改为页面快照淡化：开关变化前拍下页面（窗口自身像素，
  `CGWindowListCreateImage` 按名字查找，无需屏幕录制权限；`cacheDisplay` 画不全 SwiftUI 图层），页面在图下一次排好，
  图淡出、面板滑动。真实内核 + 配置副本复测（独立 Bundle ID、端口 17890、系统代理调用必然失败、TUN 关闭；前后系统代理均关闭）：
  动画期间每帧 11–16 毫秒，开销只在动画开始前的一两帧；代理、连接、概览开关各看过。概览因提问栏消失整体上移，
  淡化中段有短暂重影；用户反馈连接页的重影像花屏，图改为停留 0.06 秒后用 0.15 秒边模糊边淡出（表格要几帧才收敛到最终的列）。`ColumnReveal` 已删除。真实窗口、全屏、多显示器、macOS 14 NOT VERIFIED。
- **已知、未处理：** 探针看不到“进入全屏幕”（它在菜单真正打开时才插入），改动前后相同，
  未能证实。
- **NOT VERIFIED：** 真实应用窗口、键盘焦点和 VoiceOver、点击“重试”同步失败的实际效果、
  macOS 14 VM、系统代理 / TUN。`dist/Veer.app` 没有重建，不含本轮改动。

## 边栏动画与启动错误（2026-11-03 Codex 开始，2026-11-10 Claude 收尾，历史记录）

**状态：空组防护和标题避让已提交，两个修复提交已在远端确认；页面裁切仍未解决，
不能视为边栏 glitch 全部修复。** 版本仍为 1.0.4 / build 5，本轮未执行正式发布。

- **2026-11-10 Codex 进度核对：** 核对时工作区干净，启动防护为 `d19cf01`、标题避让为
  `e085c98`；`git ls-remote` 确认远端开发分支也指向 `e085c98`，旧的“未推送”记录已过时。
  `dist/Veer.app` 已包含 `ClearOfSidebarButton`、`requireGroupMembers`、`startableText` 符号
  和空组错误文本；深度严格签名校验 PASS，最低系统 14.0、SDK 27.2。因此交接中“仍是
  11 月 1 日旧应用”的记录也已过时。本次只核对源码、Git、二进制与签名，没有启动应用、
  重跑测试或新增动态验证；下列 417 项测试和视觉结果是 Claude 收尾时的验证记录。
  下一步优先修复三页显示边栏时的右缘裁切，再补全屏、快速反向及减弱动态效果验证。

- **启动错误（Codex 实现）：** 订阅返回 0 节点、空 Auto 组时启动报 `Auto: use or proxies missing`。
  导入和订阅更新在保存前拦截没有成员来源的策略组并保留上一份配置；已有的损坏配置在启动
  helper / TUN 之前预检，运行配置构建也拦截。不自动补 DIRECT。防护不等于修复订阅内容：
  该订阅仍须服务商返回有效节点，或用户换用其他配置。
- **边栏动画（Claude 重做）：** 隔离副本逐帧截图确认了修改前的问题：隐藏边栏时标题穿过窗口按钮。
  Codex 的未提交修复消除了穿越，但逐帧图显示两处回归（边栏列宽修饰符失效使边栏变窄、
  标题与卡片不再对齐），其关闭页面动画的 transaction 在逐帧图里看不出效果，均已撤掉。
  现在标题留在页面列里，由 `ClearOfSidebarButton` 按该列在窗口中的实际位置逐帧计算留白，
  不再有独立的动画曲线。
- **2026-11-10 本次会话实际验证：** 全量 `verify.sh` 通过（12 UI + 105 Proxy + 294 Core + 6 App，
  共 417 项）。隔离副本构建后，概览、代理、连接三页的隐藏 / 显示逐帧图（1080×720、深色、中文）
  已查看：标题不再穿过窗口按钮，边栏宽度和对齐恢复。全部场景已重新渲染，查看了 07g（空策略组
  启动失败，860×560，中英文、深浅色）及 10 张相关静态图。独立设计审查 Critical 0 / Major 0，
  2 个 Minor 已修（注释位置、英文措辞）。
- **已知未解决：** 显示边栏的动画中途，页面内容按最终宽度排版并被窗口右缘裁切约一两帧，
  修改前后相同，属于原生 split 动画行为，未处理。启动失败卡片的按钮仍是“打开设置…”和“重试”，
  与空策略组提示建议的操作不对应（设计审查 Minor，卡片为所有启动失败共用）。
- **NOT VERIFIED：** 真实应用窗口里的边栏动画、全屏且边栏隐藏、以隐藏边栏启动的首帧、
  键盘 / VoiceOver、macOS 14 VM。Codex 记录的 `/private/tmp/veer-startup-verify.log` 和
  `/private/tmp/veer-sidebar-motion/` 已不存在，其结果以本次验证为准。
- 截图时 macOS 弹出过一次屏幕录制权限对话框，没有点击，全屏场景 25b 因此被遮挡。

## 本轮开发收尾（2026-11-01，Codex）

**状态：** Claude 留下的 Agent 附件、专用策略组直连、错误建议和代理页修复已完成开发收尾，
按工作流接入与功能改动分别本地提交；没有推送、打版本标签或发布。版本仍为 1.0.4 / build 5。
接手基线是 `f122772`，当前提交以 `git log` 为准。

- 修复附件读取中按回车提前发送；补上 AppKit 图片粘贴桥测试和附件丢失后的恢复说明。
- 加强带空格的引号密码、YAML 多行密钥、JSON 配置和服务器字段的脱敏；粘贴图片同样受 25 MB
  限制。没有读取真实 API Key，也没有把原文件或图片加入持久化。
- 专用策略组改直连时，完整权限模式同样会选择 DIRECT；撤销恢复原节点，重做再次选择 DIRECT。
  延迟任务检查配置和提案状态，普通成员编辑不会误切直连。另修复本地解析把 `mini4k.net` 中的
  `mini4k` 误认作出口名并移除的问题。
- **本轮验证：** 全量 `verify.sh` 通过（12 UI + 104 Proxy + 291 Core + 3 App，共 410 项测试）。
  新的 App 测试在临时数据目录、独立端口、拒绝系统代理的 runner、TUN 关闭的条件下，使用真实
  Mihomo 验证了完整权限下的应用、撤销、重做；使用独立剪贴板验证图片粘贴桥，未覆盖用户剪贴板。
- **视觉 / HIG 复审：** 68 / 68 张相关截图已逐张查看。60 张主窗口截图通过，覆盖 860×560、
  常规及 1440×900、中英文、深浅色、四附件、加载和附件丢失状态；Critical / Major 为 0。
  8 张原生 TUN 提示框的透明背景影响判读，记为 NOT VERIFIED。详见
  [本轮审查记录](reviews/2026-11-01-agent-attachments.md)。
- **开发版交付：** `macos/dist/Veer-agent-attachments-20261101.app`，使用现有 Apple Development
  身份签名，深度严格签名校验通过，最低系统 14.0、SDK 27.2。构建交付时未替换原应用。
  随后按用户“替换应用”的指示，确认 Veer 已退出，将开发版安装为 `macos/dist/Veer.app`，旧版保留为
  `macos/dist/Veer-before-agent-attachments-20261101.app`；替换后签名和可执行文件哈希校验通过，未启动应用。
- **仍需实机验收：** 真实模型识图、真实应用中的拖放和 ⌘V、键盘焦点 / VoiceOver、窗口拖动 /
  全屏 / 实时缩放、macOS 14 VM，以及系统代理 / TUN 流程。Hooks 整轮自动触发和公证也仍未验证。
  这些是剩余验收项，不能写成已通过。

完整接续记录见 [HANDOFF.md](../../.codex/HANDOFF.md)。后续优先运行上述实机验收；若有缺陷，
以本轮测试和截图为基线修复。正式发布仍须用户单独指示。

## 接手记录（2026-11-01，历史状态）

**接手时状态：** 代码版本为 1.0.4 / build 5，分支 `feat/macos-agent-attachments`，最后提交
`f122772`。下述 Agent 增强与修复仍未提交；环境接入改动也尚未提交，没有推送或发布。

- **Claude 的中断点：** 已实现 Agent 图片和文件附件、REJECT / IPv6 错误建议修复、
  代理页布局与展开收起动画、专用策略组改直连时的询问或加入 DIRECT。做过设计审查，
  并按发现补了修复；17:16（新加坡时间）完成全量 verify 后，准备汇报和讨论提交时额度耗尽。
  交接时有 22 个已跟踪文件修改和 5 个新增 Swift 文件，不能据此认定已完成最终实机验收。
- **Codex 本轮完成：** 接入原有共享规则、项目记忆归档、4 个项目技能及参考资料入口，
  复用原格式和 lint 脚本。3 个项目 Hooks 已逐项信任，桌面内置 CLI 和终端 CLI 都能发现；
  仓库根目录与 `macos/` 均可加载入口。完整流程见 [WORKFLOW.md](WORKFLOW.md)。
- **本轮实际验证：** `bash .claude/scripts/verify.sh` 的格式、严格 lint、构建和 404 项测试
  全部通过；Hook 适配器 3 项测试通过，5 个技能定义校验通过，`git diff --check` 通过。
  日志及本机环境清单在仓库根目录忽略的 `.codex/local/`，不纳入提交。
- **构建和视觉证据：** 在隔离副本中构建发布形态应用，SDK 标记及临时签名校验成功。
  79 个场景 × 中英文 × 深浅色生成 316 张完整截图，另有 8 张全屏局部图，共 324 张。
  实际只抽查了 4 张代表截图，属于环境验证，**不代表整批功能的最终视觉 / HIG 审查通过**。
  没有替换真实 `dist/Veer.app`；原有功能源码、测试与设计文件经哈希比对保持不变。
- **仍为 NOT VERIFIED：** Hooks 在完整模型回合中的自动生命周期触发、最终修复后的独立设计
  复审、真实模型识图、真实应用中的拖放与 ⌘V、键盘 / VoiceOver、macOS 14 VM，以及系统代理 /
  TUN 实机流程。网络开关仍由用户测试。Apple Development 签名身份可用，Developer ID 缺失，
  公证未完成。
- **下一步：** 复核未提交功能差异及原审查遗留项，补隔离环境中的交互验证和最终视觉 / HIG
  复审，再安全构建交付副本、整理功能提交。功能范围没有因环境接入而扩大。

Claude 接续时先读本文、[共用工作流](WORKFLOW.md) 和
[详细交接记录](../../.codex/HANDOFF.md)，再核对实际 Git 状态。交接记录含历史会话和临时证据
的位置；临时文件若已丢失，相关项目需重新验证。此后每轮有实质进展都同步更新本文和交接记录，
区分已实现、已验证、未验证和未提交，避免只把进度留在聊天里。

## 每一步怎样算完成
1. `swift test` 全部通过。新逻辑都要有单元测试。
2. `SnapshotRunner` 输出这一步涉及的每个页面和状态，浅色、深色、中文、英文各一张，逐张检查。
3. 在 macOS 26 实机上走完这一步的实机清单。涉及界面外观的步骤，还要在 macOS 14 虚拟机上走一遍。
4. 单独提交，提交信息说明这一步做了什么。

## 进度（2026-10-29）

- 第 0 至第 3 步已完成，并在实机上验证。第 3 步之外还按反馈做了：FlClash 式仪表盘、可收起的策略组、启动后自动测速、切换配置/节点/分流后断开旧连接、出口 IP 多源检测。
- 第 4 步（TUN）已完成。免费的 Apple Development 签名下 `SMAppService` 能注册、批准和运行后台服务，不需要手动安装。实机上验证了：批准后内核以 root 运行、终端 `curl` 不设代理也走 Veer、DNS 返回 fake-ip、局域网和 Tailscale 地址走 en0、Veer 退出 10 秒后后台服务停止内核并退出、后台服务旧了会提示并能重新安装、失败时回退到系统代理并说明原因。
  - 留给你自己测（测试时我不再打开系统代理或 TUN）：开着 TUN 强制退出 Veer，10 秒后网络恢复；拒绝批准时的回退；手动安装和卸载后没有残留。
- 第 5 步（订阅增强）已完成：节点地区离线识别（你的两个订阅识别率 97% 和 100%）、手动标记、地图视图、订阅自动更新（先直连再走内核）、流量和到期提醒、Veer 标准规则模板。实机上验证了：地图按地区列出正确的节点；把一个订阅的更新时间往前改两天后，启动 30 秒内自动更新成功。
  - 没有在实机上触发：流量低于 10% 的通知（你的订阅都还有很多流量），只有单元测试。第一次发通知时 macOS 会请求通知权限。
- 第 6 步的功能部分已完成：开机启动、全局快捷键、Sparkle（EdDSA 私钥在登录钥匙串，账户 `com.yamax.veer`，请另外备份）、备份和恢复、诊断包、请求页、DNS 页、主动建议、路由图、配置体检、`scripts/make-dmg.sh` 和 `scripts/release.sh`。实机上验证了：全局快捷键在 Finder 前台时能打开 Veer；关于页显示内核版本，检查更新可用；请求页记录结束的连接；DNS 查询接口返回结果；DMG 签名正确，Sparkle 签名能校验。
  - 请求页：每秒对比一次连接列表，不到一秒的连接从内核日志的路由记录补上（日志级别要是 info 或 debug），这些没有流量数据。
  - 每次发布按 [RELEASE.md](RELEASE.md) 的清单走。
  - 公开仓库 https://github.com/SpectreAX/veer-releases 已建好，2026-10-29 发布了测试版 v1.0.0 和 v1.0.1（未公证）。实机验证了 Sparkle 升级：1.0.0 检查更新后找到 1.0.1，下载、校验签名、安装并重启，重启后是 1.0.1，签名完整、没有隔离标记。
  - 还没做：公证（要付费账号）、在另一台 Mac 上验证 DMG、从上一个版本通过 Sparkle 升级、用备份恢复到新用户。开机启动和备份恢复的界面流程留给你在实机上点一遍。

- 第 7 步（Agent 侧边面板）已完成：每页右侧的 Agent 面板（工具栏 ✦、`⌥⌘I`，默认打开）、所有“问 AI”入口改为打开面板、`⌘N` 全局新对话、概览提问栏、窄窗口下概览卡片自动改为上下排列。截图检查了概览、连接页、未配置 AI、最小窗口，中英文、深浅色。
  - 没有在实机上点过：面板的拖动调宽、关掉后重启保持关闭、在面板里应用和撤销修改。
- 2026-10-30 修复 1.0.3 实机崩溃：在有搜索框的页面之间切换时，`NSToolbar` 因重复的 `com.apple.SwiftUI.search` 抛出异常。四个页面改用自己的 `toolbarSearch`，`⌘F` 改由“查找”菜单命令处理。用临时压力程序验证（示例数据，不启动内核）：同一随机序列修复前第 234 步崩溃，修复后 3 个随机序列各 1500 步都不崩溃。
- 2026-10-30 修复第二个崩溃：`.inspector` 在收起动画完成前再次改变时，`NSSplitViewController` 因视图已被移除而抛出异常。只在旧设计模式（二进制记录的 SDK 版本低于 26）下复现过，2 次运行都在几秒内崩溃；按发布方式构建（SDK 26.5）的旧代码没有测到，但也没有做过同样密集的切换。面板改成页面旁边的普通一栏（`AgentPanelColumn`），可拖动调宽。用真实内核验证（配置的副本、端口 17890、系统代理被拒绝、TUN 关闭），按发布方式构建：1300 次页面和面板切换（其中 500 次间隔 5 到 65 毫秒）不崩溃；`⌘F` 和 Esc 在四个页面可用；在面板里应用路由走热更新，不重载配置、其他连接保留，`example.com` 改走 DIRECT，撤销后回到原来的策略组。
  - 没有测：TUN 和系统代理下的同样流程、AI 回复（测试副本里没有 Key，用的是本地解析）。

## 步骤

### 第 0 步：最低系统改为 macOS 14
- `Package.swift` 改为 `.macOS(.v14)`，`Info.plist` 改为 14.0。
- 只在 macOS 26 上存在的接口（目前只有 `.glassProminent`）用 `#available` 加上回退。
- **验收：** 编译通过，测试通过。

### 第 1 步：外壳、国际化、“我的分流”层、首次引导
- **界面外壳：**
  - 侧栏两组（代理、AI），连接、日志、Agent 先放占位页；
  - `VeerUI` 的 Glass 组件加上旧系统回退；
  - 菜单栏按 SPEC 第 7 节调整。
- **国际化：**
  - 中英文 `.strings`；
  - 键一致性测试、缺失键扫描脚本；
  - 设置里的语言切换。
- **“我的分流”层：**
  - `RoutingLayer`：存储、生效配置、重放、冲突、节点勾选；
  - 导出配置。
- **状态：** `StateStore`，包括启动时恢复上次的代理状态。系统代理改为开启前保存快照、关闭时恢复。
- **首次使用引导**（SPEC 5.1）。
- **实机清单：**
  - 删掉数据目录后启动 Veer，走完引导，能访问网站；
  - 取消勾选一个节点，代理组里不再出现它；
  - 更新订阅后，勾选状态还在；
  - 导出的 YAML 能被 `mihomo -t` 校验通过；
  - 手动设置一个别的代理，再开关 Veer 的系统代理，原来的代理会恢复；
  - 切换语言并重启后，界面全部变成英文。

### 第 2 步：Agent
- **界面：** 对话列表、对话、输入框、执行模式、模型选择，以及第一次打开时的 AI 设置引导。
- **工具调用：**
  - 显示和展开；
  - “这次发送了什么”。
- **配置修改：**
  - 差异卡片 → 写入层 → `PUT /configs` 立即生效 → 撤销。
- **运行状态操作：**
  - 扩展 AI 输出结构；
  - 解析和执行，带撤销。
- **解释路由；** 连接、规则、节点行上的“问 AI”。
- **翻译 `VeerCore` 的报错和说明**（第 1 步只翻译了应用、代理引擎和设计系统里的文案）。
- **实机清单：**
  - 说“Netflix 走日本”，应用后访问 Netflix，在连接页里看到它走的是日本节点；
  - 撤销后恢复原样；
  - 说“ChatGPT 换到最快的美国节点”，节点切换完成，撤销后恢复；
  - 问“为什么 github.com 走了代理”，回答里的规则和连接页显示的一致；
  - 展开“这次发送了什么”，里面没有服务器地址和订阅链接。

### 第 3 步：连接、日志、覆写、DNS
- 连接页（SPEC 5.5，含“为这个域名添加规则”）、日志页（5.6）。
- **覆写：** `RuntimeConfig` 加入 IPv6、进程匹配、禁用 QUIC 和 DNS 默认值（SPEC 第 3 节）。设置里加上“代理”和“DNS”两页。
- **出口 IP 检测**（SPEC 5.2）。
- **实机清单：**
  - 关闭一个连接后，它从列表中消失；
  - 日志可以暂停、搜索；
  - 开启禁用 QUIC 后，访问 YouTube 改走 TCP（可以在连接页查看）；
  - 出口 IP 和所选节点的地区一致。

### 第 4 步：TUN 后台服务
- **签名：** 测试阶段用免费的 Apple Development 证书（本机已有）。开工后先验证 `SMAppService.daemon` 在这个签名下能不能注册和批准；不能的话，改用 SPEC 4.1.1 的手动安装方式，不必为了测试提前加入付费计划。
- **内容：**
  - `VeerHelper`：注册、批准状态、XPC 签名校验、以 root 运行内核、断开后清理；
  - `CoreRunner` 协议；
  - 失败时回退到系统代理；
  - 设置里加上“TUN”页。
- **打包：** `build-app.sh` 把后台服务和 plist 放进应用包，并用 Apple Development 证书签名；发布时换成 Developer ID。
- **实机清单：**
  - 第一次开启 TUN 时，提示去系统设置批准，批准后 TUN 生效；
  - 终端里 `curl` 不设代理也能通过 Veer；
  - 局域网和 Tailscale 地址不走 TUN；
  - 强制退出 Veer，10 秒后内核停止，网络恢复正常；
  - 拒绝批准时，Veer 回退到系统代理并说明原因；
  - 如果用的是手动安装：输入一次密码后安装成功；重新编译 Veer 后 TUN 仍然能用（Apple Development 签名）；卸载后 `/Library/LaunchDaemons/` 和 `/Library/PrivilegedHelperTools/` 里没有残留。

### 第 5 步：订阅增强
- 节点地区离线识别、手动标记、世界地图视图。
- 订阅自动更新（按 `profile-update-interval`，先直连、失败再走代理）。
- 流量和到期提醒、内置规则模板（打包模板内容前，先确认 ACL4SSR 的许可证）。
- **实机清单：**
  - 用你的真实订阅检查，90% 以上的节点能识别出地区；
  - 地图上点击一个地区，列出的节点正确；
  - 把更新间隔改成 1 小时，到时会自动更新；
  - 剩余流量低于 10% 时收到一次通知。

### 第 6 步：收尾与发布
- **功能：** 全局快捷键、开机启动、Sparkle、备份和恢复、诊断包、主动建议、请求页、DNS 页、路由地图、配置诊断。
- **发布：**
  - 新建公开仓库 `SpectreAX/veer-releases`；
  - DMG 打包、公证，appcast 用 EdDSA 签名；
  - “关于”页放上赞助链接（等你开通 GitHub Sponsors 和爱发电后填入）。
- **实机清单：**
  - 从上一个版本通过 Sparkle 升级到新版本；
  - 用备份恢复到一个新用户账户；
  - 全局快捷键在其他应用里也能用；
  - 公证后的 DMG 在另一台 Mac 上能直接打开，不弹出“无法验证”的提示。

### 第 7 步：Agent 侧边面板
规格见 [SPEC.md](SPEC.md) 6.1。

- **做法：**
  1. 把 Agent 页右栏拆成可复用的 `AgentConversation`（对话、欢迎、未配置 AI、无配置几种状态），加一个紧凑模式（窄边距、简化的未配置提示）。
  2. 修改弹窗（编辑策略组、查看请求内容）、删除确认移到主窗口统一挂载，面板和 Agent 页都能用。
  3. 主窗口加 `.inspector` 面板 `AgentPanel`，开关状态存在 `ProxyStore.agentPanel`（本机设置），工具栏按钮和 `⌥⌘I` 切换；`⌘N` 移到“文件”菜单，全局可用。
  4. 统一入口 `AgentStore.open(asking:)`：在 Agent 页时只填问题，其他页打开面板再填。现有 6 处 `page = .agent` 全部改用它。
  5. 概览顶部的提问栏；概览卡片行按内容宽度自动改为上下排列。
  6. 英文翻译、截图场景（面板打开的概览、连接页、有修改卡片的对话、未配置 AI）、单元测试。
- **实机清单：**
  - 在概览、代理、连接、请求页打开面板，“问 AI”把问题填进面板的输入框；
  - 窗口缩到最小宽度时概览不重叠、不截断；
  - 面板里应用一个修改，撤销可用；点“在 Agent 页打开”后是同一个对话；
  - 关掉面板后重新打开 Veer，面板保持关闭。
- **开关动画（2026-11-15）：** 面板与正文由 `PanelRevealStack` 一个布局驱动，正文每帧得到真实宽度。动画途中不做结构性改动（面板提前建好、指针开关与换排在开始前完成、输入与焦点在停下后开启），网格和行的排法用 `SteadyGrid` / `SteadyChoice` 在动画开始前按较窄一端定好。待实机确认：真实窗口里开关的手感（含侧边栏、测速与 Agent 回复进行中、窗口缩放时）、macOS 14。
- **外观（2026-11-16）：** 面板改为独立圆角容器；概览底部的提问栏已移除（提问入口是面板和工具栏 ✦）；macOS 26 起顶部一行和面板标题下用系统的柔和滚动边缘效果。待实机确认：全屏、macOS 14/15 的回退外观、VoiceOver。

## 开工前需要你准备的
测试阶段不加入付费的 Apple Developer Program，开发和自用都用免费的 Apple Development 证书。

| 事项 | 用于 | 最晚 |
|---|---|---|
| Apple Developer Program 和 Developer ID Application 证书 | 公证、发给别人用 | 第 6 步发布（TUN 在免费签名下跑不通时，改用手动安装后台服务，不需要提前） |
| macOS 14 虚拟机（UTM 或 Parallels） | 检查旧系统界面 | 第 1 步验收 |
| GitHub Sponsors 和爱发电账号 | 赞助链接 | 第 6 步 |

## 之后再做
**2026-11-11 决定：暂停 iOS、Android 和 App Store 版，集中做 macOS 直接下载版。** 下面两项保留作记录，暂不推进。

- **App Store 版和 iOS 的内核选型：**
  - 比较 Xray-core（MPL-2.0）、leaf（Apache-2.0）、hysteria（MIT），以及 Veer 自己实现规则引擎的工作量；
  - 比较的方面：协议覆盖、性能、和 Clash 规则的兼容程度。
  - iOS 动工之前完成。
- **Android：** veer-android 目前以链接方式内嵌 Mihomo，闭源出售前要改成独立进程，或者换内核。
