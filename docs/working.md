# Working Notes

## OpenCode vs VoiceFlow — streaming/finalize comparison

Side-by-side of the two implementations (OpenCode reference: `opencode_ios_client` `AIBuildersAudioClient.commitAndStop`; VoiceFlow: `RealtimeTranscriptionClient` + `AppState`).

| Step | OpenCode | VoiceFlow (before this fix) | Gap |
|------|----------|----------------------------|-----|
| Start recording | Mic + disk cache first; WS attach in deferred `Task` | Same pattern via `beginLiveSession` + `handleCapturedPCMChunk` | Aligned |
| WS connect timing | After mic/cache; ticket POST then `wss?ticket=` | Same ticket flow | Aligned |
| During recording | Streams audio; **no live transcript UI** | Suppresses `textDelta` until finalize (`shouldNotifyUI`) | Extra state machine |
| Receive loop | **Synchronous** `while` inside `commitAndStop` on session actor | Split: background `receiveLoop` + `finalize` continuation + `TaskGroup` | Harder to reason about; race on `waitForFinalizeResult` (fixed in #23) |
| Stop / commit | `commit` → receive deltas → `transcript_completed` → `stop` → return on `session_stopped` | Same wire sequence; `sendCommit` defers `stop` until completed | Aligned after VAD-off + min-bytes guard |
| Partial transcript merge | `partialAccumulator += delta` (append only) | `TranscriptDeltaReducer` / `FinalizeTranscriptMergerState` **replaced** on `isNewResponse` | **Truncation root cause** — second epoch wiped first half |
| UI thread on partial | `Task { @MainActor in inputText = ... }` in ChatTabView | Finalize callback set `self.transcript` **directly** from WS actor | **Main-thread violations** on TextEditor / `@Published` |
| Return value | `finalTranscript ?? ""` from receive loop | `finalize()` treats `transcript_completed` as authoritative and uses deltas only when no completed snapshot exists | Aligned with the protocol's terminal snapshot |
| Error handling | Single `catch` → one alert | Stream error + bulk fallback could each alert; teardown could race | Partially unified in #23; finalize path now single success/failure exit |

**Why porting felt harder than OpenCode:** VoiceFlow added live-transcript suppression, event indirection (`deliverLiveSessionEvent` → `Task` → `onEvent`), and split commit/wait across actors without consistently hopping to `@MainActor` for UI mutations. OpenCode keeps commit + receive + return in one synchronous loop with an explicit MainActor partial callback.

## Changelog

### 2026-11-28 (iPhone Duo 竖栏布局 + 只支持竖屏)

- 系统提供竖栏时（`toolbarVerticalEdge` 非空），转写区工具条（复制、自定义动作、模式、清除）和 ⋯ 菜单改为 toolbar 项进入竖栏，‹ › 移到 Record 两侧。普通 iPhone、iPad、visionOS 不变。规格见 `docs/design.md`「iPhone Duo 竖栏」。
- 竖栏代码只在 iOS 27.1 SDK 下编译（`canImport(SwiftUI, _version: 8.0.85.29)` + `#available(iOS 27.1, *)`），Xcode 27.0 构建走原路径。
- 实测：隐藏导航栏会把竖栏 toolbar 项一起隐藏，所以竖栏布局下放开导航栏，顶部留白 48→24pt 抵消多出的高度。app 全局琥珀 tint 会把竖栏图标染成琥珀，已显式改为 `text.primary`。
- 竖栏 toolbar 项丢失自定义 `accessibilityValue`，模式按钮改为在标题里写当前模式（新 key `record.transcriptMode.current`）；Settings tab 在竖栏里不暴露为 tab bar 元素，`openSettings` 按 identifier 回退查找。
- build 号 10 → 13（11、12 已在 2026-10-13/14 上传 App Store Connect，见下方记录），marketing version 保持 1.0。
- iPhone `UISupportedInterfaceOrientations` 改为只含 Portrait。Duo 内屏不遵守该设置，全屏与分屏不受影响。
- 新增 UI test `testTranscriptActionsFollowSystemBarLayout`（加入 smoke 与 full）：普通 iPhone 断言工具条和历史行位置不变；在 Duo 模拟器上设 `TEST_RUNNER_VOICEFLOW_EXPECT_VERTICAL_RAIL=1` 断言竖栏布局与 Settings 可达。
- 验证：Xcode 27.0 / iPhone 17 Pro (iOS 26.5) 单测 147 项与 UI full 16 项通过；Xcode 27.1 构建在 iPhone 18 Pro (iOS 27.0) 上 UI full 16 项通过；Xcode 27.1 / iPhone Duo 模拟器 (iOS 27.1，`EXPECT_VERTICAL_RAIL=1`) UI full 15/16 通过；visionOS 构建通过。
- Duo 上唯一失败的 `testTranscriptionSettingsFieldsAcceptInputAndPersistInForm` 与本改动无关：Terms 输入 `k8s, gRPC` 读回 `k8s, gRP\n`，连跑 3 次稳定复现；在未改动的 master 上（只换入新的 tab 查找辅助函数）同样失败。原因未查明，可能是 Duo 外屏键盘或 XCUITest 在 Duo 上的按键合成，需要真机输入确认。
- iOS 27.1 模拟器运行时只支持 iPhone Duo，无法在模拟器上验证普通 iPhone 跑 iOS 27.1 的情况；该情况依赖 Apple 对 `verticalBarEdge` 在无竖栏硬件上返回空的文档保证。

### 2026-10-16 (删除废弃开关 userEditedTranscriptDuringStream)

- 删除 `userEditedTranscriptDuringStream` 属性及全部赋值。该旗标从未被设为 true，检查它的分支是死代码。`handleStreamEvent` 在原有 strategy / attempt guard 通过后始终调用 `applyStreamedTranscript`。
- 可见行为不变：GPT Realtime 录音期仍不出字，GPT Live 仍在录音中出字。测试和文档都没有把这个旗标写成现存功能，因此没有改测试，也没有改 `docs/design.md` 的编辑态章节。
- 验证：`./scripts/test_unit.sh`，147 tests / 5 suites 通过（`** TEST EXECUTE SUCCEEDED **`）。未跑 UI suite，未改签名、build 号或 bundle id。

### 2026-10-14 (iOS 1.0 build 12 上传 App Store Connect)

- 源码 build 从 11 升到 12，marketing version 保持 1.0。Xcode 27.0 对 master `9bccb04` 归档并导出 App Store 发行包；导出与上传均禁用自动改号（`manageAppVersionAndBuildNumber=false`）。
- 单测 147 通过。实际 IPA 核验：1.0（12）、最低 iOS 17.0、`get-task-allow=false`。本地工件位于忽略目录 `tmp/asc-20261014-b12/`。
- Apple 上传回执为 `Upload succeeded` 和 `Uploaded package is processing`。未提交 App Review，未调整外部测试组或商店资料。build 号改动当时未 commit，2026-11-28 随 build 13 一并提交。

### 2026-10-13 (iOS 1.0 build 11 上传 App Store Connect)

- 源码 build 从 10 升到 11，marketing version 保持 1.0。Xcode 27.0 对最新 master 归档并导出 App Store 发行包；导出与上传均禁用自动改号（`manageAppVersionAndBuildNumber=false`）。
- 实际 IPA 核验：1.0（11）、最低 iOS 17.0、`get-task-allow=false`。本地工件位于忽略目录 `tmp/asc-20261013-b11/`。
- Apple 上传回执明确为 `Upload succeeded` 和 `Uploaded package is processing`。这证明 build 11 已被接收并进入处理，不等于已处理完成或已经分配给 TestFlight 测试组。未提交 App Review、未调整外部测试组或商店资料。

### 2026-10-13 (工具条全部常驻与空文本反馈)

- 按用户真机反馈移除空页面上的按钮淡出：Polish、模式、清除、复制常驻。空复制写空字符串；空删除保持历史不动；空 Polish 在 view 层返回并显示提示，不读 token、不创建请求。
- 模式 toast 泛化为工具条反馈，全部复用已有状态行的两秒提示；自定义动作运行/失败状态由 AppState 派生，取消有反馈，清空文档后清理旧动作错误。
- 验证：147 个单测通过，新增空操作测试覆盖剪贴板与历史/请求；空工具条 UI 测试通过（完整含增量构建约 25s，测试运行约 10s）；模式切换 UI 回归通过（复用构建，运行约 11s）。各按钮 frame 不变。无真实网络调用。

### 2026-10-13 (状态行 toast 验收与定向 UI 测试提速)

- 清理接手时的 `MARKER-DIRECT` / `MARKER-PLS` 诊断文本、按钮 accessibilityValue 临时改动和测试全树扫描。恢复双语状态行 toast，显示两秒；连续切换重置定时器，页面离开时取消。toast 覆盖旧的复制/保存结果提示，但不盖住录音、转写或 OpenCode 发送过程。
- 失败日志的确定证据：点击在 7.18s，旧测试直到 9.60s 才首次检查 toast，已错过显示窗口。此前关于“状态没设置”“缓存损坏”的反复推断没有被这些日志证明。修正测试为立即读取短时提示，避免先等存在再等 predicate 的累积延迟。
- 新增 `scripts/test_ui_focused.sh`：仅测指定方法，增量编译成功才运行，使用明确 `.xctestrun`，禁用失败后的完整诊断采集。实测完整命令 24s，其中编译 8s、UI 运行 15s；另一轮增量编译约 3s、UI 运行 16s。无需清 DerivedData。
- 定向测试通过：Replace→Append→Replace、两种模式确认文字、恢复 Ready、切换前后按钮 frame 完全一致。`git diff --check` 通过。

### 2026-10-13 (转写模式开关搬上工具条)

- 把 append/replace 模式开关从 Record 屏 ⋯ 菜单的 segmented Picker 移到转写区工具条，做成常驻单图标开关，放清除/复制左侧（`RecordView.transcriptModeButton`，identifier `record.transcriptModeButton`）。默认 replace 显示 `arrow.left.arrow.right`（`text.secondary`）；切到 append 显示 `text.append`（accent 琥珀），点按翻转，当前模式始终可见。
- 背景：开关此前按"切换低频、保持 Record 屏干净"放进 ⋯ 菜单；用户反馈实际高频使用，要求更显眼、常驻。属用户主动推翻旧决策。
- 工具条可见性拆分：文本为空时自定义动作/清除/复制照旧淡出（opacity 0 + `allowsHitTesting(false)`），模式开关**不参与淡出**，空页面也常驻（模式指示而非文档动作）。原挂在整条 VStack 上的 opacity/hitTesting 下放到三个文档动作各自。
- 切换反馈：不另加文案。tap 即刻翻转图标、append 态染琥珀色，图标变化即反馈（迭代见下方三轮）。
- 图标选型（2026-10-13 核实 SF Symbols）：`text.replace` 不存在，replace 借"交换"语义用 `arrow.left.arrow.right`；避开 `arrow.clockwise`（重发已用）与 `arrow.uturn.*`（append 模式撤销/重做已用）；append 用 `text.append`（字面"追加文本"）。
- 新增本地化 key（en + zh-Hans）：`record.transcriptMode.switchHint`（accessibility hint，`%@` = 目标模式名）。
- 验证：`scripts/test_unit.sh` 146 tests 全过；`scripts/test_ui_smoke.sh` 3 tests 全过（含 Record 屏渲染）。空态截图确认模式图标常驻，录音态确认禁用降色。注意：需先清 `.voiceflow/DerivedData` 才跑通——旧缓存残留一份 `VoiceFlowKit_*_PackageProduct.framework`，与新的 `VoiceFlowKit.framework` 同 identifier 导致模拟器安装失败（环境问题，非代码）。
- 二轮（deepseek code + privacy 评审后）采纳的修正：自定义动作失败行随空态淡出（保持改动前观感，避免 error 停在空页面）；模式改用 `accessibilityValue`（label 固定为「转写模式」，value = 当前模式），禁用态不播报切换 hint。评审结论：无 blocker / major，隐私无不可公开内容。
- 三轮（用户真机测试反馈）采纳的修正：**移除切换时的瞬时文案**。原实现 tap 后在工具条第二行插一条 ~1.6s 的文案；用户实测反馈"点一下图标往上挪、下面冒出一行模式名，连点几次像是没生效/有 bug"。排查确认逻辑本身正确（UI 测试单 tap 翻转 Replace→Append→Replace 无异常，根因是文案行插入/移除改变工具条高度，把图标顶得上下移动，叠加 1.6s 存在期让连点反馈读起来不一致）。修法：直接去掉文案（图标翻转 + append 琥珀色已足够），工具条不再有第二行、布局稳定。新增 UI 回归测试 `testTranscriptModeToolbarToggleSwitchesMode`（进 smoke 套件），断言 tap 后 accessibilityValue 按 Replace↔Append 翻转。
- 四轮（用户真机再次反馈）：确认"工具栏没有 status，点了不知道是啥"。按用户建议把确认放进**已有的计时器下方状态行**：tap 后显示约 2s 的 toast（`record.transcriptMode.toast` =「Switched to <mode> mode」/「已切换到<模式>模式」，`%@` = 当前模式名），随后自动回落到常态（Ready / 已复制等）。放状态行而非工具条，工具栏行仍不位移；toast 由 `RecordView.statusTextKey` 在 clipboard 之前插入，且仅在 `recordingStatus == .idle || .ready` 时生效，不遮挡录音/转写/发送/保存等活跃状态（否则点完模式后 2s 内按 Record 会盖住 Listening）。UI 测试补 toast 断言。
- 待用户真机确认：空页面只有模式图标时会悬浮在工具条偏中位置（隐藏的清除/复制仍占布局），观感是否可接受。

### 2026-09-29 (UI 测试卡死排查 + simulator preflight)

- 现象：UI 测试单次 10+ 分钟无结果。日志签名：`Restarting after unexpected exit, crash, or test timeout` + `Failure collecting diagnostics from simulator: Timed out after 600.0 seconds`。
- 排查结论（实测数据）：不是 app bug（A/B 还原 PR #81 改动后症状相同），也不在构建——warm `build-for-testing` 仅 5-15s。根因是多 AI/并发 Xcode 任务驱动同一台 pinned simulator 把它打到卡死（与上一条 archive 记录中"pinned simulator 是共享单点"的教训同源）+ 机器 load 30-60（32 核）；xcodebuild 失败后的诊断收集阶段会再等满 600s，把一次失败放大成 10+ 分钟。
- 修复（`scripts/lib/simulator.sh`，所有 test 脚本生效）：
  - **preflight**：boot 后 15s 有界 `simctl io screenshot` 探针，无响应即快速失败并输出三条处理建议（停并发任务 / shutdown 重跑 / 换专属设备）；
  - **负载警告**：1min load 超核数时打印（只警告不失败）；
  - **默认 pin 换到 iOS 26.5**（与当前 SDK 对齐 + 与并发任务常用的 26.3 设备错开）；跨 runtime 的构建产物可复用（实测新设备 warm build 12s）。并发环境仍冲突时用 `VOICEFLOW_TEST_DESTINATION` 指定专属设备（一 repo 一 simulator）。
- 文档：`docs/test.md` 新增「UI 测试卡死 / 变慢排查」节（症状签名 + 手动排查命令 + 处理优先级 + 首跑预热）；AGENTS.md scripts 行加指针。
- **repo 本地 DerivedData**（`scripts/lib/xcodebuild_test.sh`）：test 脚本默认 `-derivedDataPath .voiceflow/DerivedData`，隔离并发 xcodebuild 的 build 数据库锁（静默排队）；同 repo 内 unit/UI/手动 build 仍共享 warm 缓存。决策：不做 merge 时自动清空（xcodebuild 按 mtime/hash 自愈，清缓存只付冷构建成本）；清空只作为手动恢复手段。首次冷构建约 2-3 分钟（SPM 有全局缓存，主要成本是 FluidAudio 编译）；实测用 `cp -c -R`（APFS clonefile）从 warm 默认存储迁移只需 13s。
- 排查过程中的两个自我教训：① 长 xcodebuild 必须 `tee` 到文件，`| rg`/`| tail` 吞掉进度后 600s 诊断阶段无法区分在跑还是卡死（盲等 5-6 分钟被用户 abort）；② abort 后 `simctl diagnose --timeout=600` 会作为孤儿进程继续跑满 10 分钟加重机器负载，要 `ps aux | rg "simctl diagnose"` 检查并 kill 自己的。
- **验收结果**（机器 load ~55、另一 AI session 在跑 OpenCodeClient UI test 的拥堵条件下）：unit 全量 8s（warm）；UI smoke 3 条 81s 全绿（42s/22s/9s，贴近历史基线 ~50s）；warm `build-for-testing` 5-15s；preflight 探针健康路径 1s / 卡死 15s 快失败。

### 2026-09-29 (iOS 1.0 (10) archive + 上传 App Store Connect)

- 多 AI 并行操作 voiceflow / OpenCode iOS client 场景下的发布：archive 用独立 `-derivedDataPath tmp/asc-20260929/dd-ios` 隔离其他 session 的默认 DerivedData；UI/单测验收改用 iOS 26.3 runtime 上另一台闲置模拟器（`VOICEFLOW_TEST_DESTINATION` 覆盖 pinned device），避开其他 AI 占用的 pinned iPhone 17 Pro（8625CF87）；所有 xcodebuild 日志 tee 到文件保证进度可审计。
- 发布前验证：`swift test`（VoiceFlowKit，35 tests）与 xcodebuild 单测（`test_unit.sh`）绿；UI full 套件在验收中被用户叫停（当时另一 AI 的单条 UI test 在同一 pinned 模拟器上运行异常偏长，切换设备后的 full 套件运行到中途被中断），按用户指令未跑完即继续发布——本轮源码仅 test 改动，主程序自上次发布未变。
- stable Xcode 26.6 archive（`generic/platform=iOS`，Release，`-allowProvisioningUpdates`），`manageAppVersionAndBuildNumber=false`，上传 build = 1.0 (10)（源码 build 10，与 IPA `CFBundleVersion` 一致；10 大于 iOS 序列既有最大 9，在 ASC 列表排最顶）。Cloud Managed Apple Distribution 证书 + App Store profile，`get-task-allow=false`，MinimumOSVersion 17.0。产物在 `tmp/asc-20260929/`（archive / export-ios-b10 / upload-ios-b10）。
- 上传状态：`Upload succeeded`，Apple 已接收、进入 processing；未提交 TestFlight 外部分发、未提交审核。
- 教训：多 AI 同机跑 xcodebuild 时，pinned simulator 是共享单点，`test-without-building` 长时无输出不代表卡死（也可能被 `| tail` 吞掉进度）；先 `ps` 查其他 session 的 in-flight build，再决定共用还是隔离。

### 2026-09-29 (Record 屏键盘无法收起 bug 修复)

- 现象：点 Record 屏 transcript 文本框弹出键盘后，点任何位置都收不起来（Settings 没有此问题）。
- 根因：`dismissKeyboardOnTapOutsideTextInputs()`（window 级 tap recognizer + UIGestureRecognizerDelegate 过滤 UITextField/UITextView/UISearchBar，`cancelsTouchesInView = false`）早已存在且 SettingsView 在用，但 RecordView 从未挂载。
- 修复：RecordView 根挂上现成 modifier（一行）。行为链：文本框外 tap → `resignFirstResponder` 收键盘，`textViewDidEndEditing` 置 `isEditing = false`，编辑态紧凑布局自动展开（既有动画）；文本框内 tap 被 delegate 放行继续编辑；tap 同时到达原目标（点 Record 按钮 = 收键盘 + 开始录音）；visionOS 走 modifier 的 no-op 分支。
- 改动面：`Views/RecordView.swift` 一行 + prd/working 文档。无新增测试（window recognizer 行为依赖真实 touch，单测不可达；UI test 未在本轮运行）。

### 2026-09-29 (Append 模式二轮复审修复：失败路径边界归属)

- 二轮 gpt_6_sol 复审发现 2 个 MAJOR，均在失败路径的 `lastChunkLength` 边界归属上，已修复并各加回归测试（146 项全绿）：
  - [MAJOR] **空基座首条录音失败后边界丢失**：`visibleChunkText()` 原实现遇空基座直接返回空串（append 从空文档开始 / replace 模式下整页即块区域），失败 settle 后 `lastChunkLength` 保持 nil，重发退化为末尾追加，把已上屏 partial 和新结果重复拼在一起。修复：空基座时可见块 = 整个 transcript；分隔符剥离条件补上「非空基座」（空基座 compose 本就不插分隔符）。
  - [MAJOR] **persist 前失败把新录音 partial 的长度记到旧可重发音频上**：新录音在 stop/信号校验/持久化任一环节失败时（`lastRecordingURL` 未更新），defer 的 `settleFailedChunk()` 仍把可见 partial 长度写入 `lastChunkLength`，下一次对旧音频的重发会按该边界把文档尾部（= 这段不属于旧音频的 partial）裁掉。修复：新增 `chunkAudioIsResendTarget` 状态（start/在飞重发 stop 置 false，两处 persist 成功置 true），settle 仅在 true 时写边界，false 且有可见 partial 时置 nil（partial 保留在文档，重发退化为安全的末尾追加）。
- 回归测试：`failedFinalizeFromEmptyDocumentRecordsBoundaryForResend`（空基座首条录音失败 → 重发替换 partial）、`failedStopBeforePersistInvalidatesBoundaryAndKeepsPartial`（有旧录音在档时 stop 失败 → 边界失效、partial 保留、重发末尾追加）；既有 `failedSettleKeepsBoundaryWhenBaseEndsInNewline` 补 `chunkAudioIsResendTarget = true`（直接调 settle 的单测需显式声明"音频已 persist"场景）。
- `docs/rfc.md` 追加转写模式节同步：`chunkAudioIsResendTarget` 状态条目 + settle/`visibleChunkText` 语义更新。

### 2026-09-29 (Append 模式 UI 细化 + 设计稿并入)

- 模式开关从 ⋯ 菜单的 checkmark 双行改为 **segmented 开关**（Section 标题改「Transcript Mode / 转写模式」）：用户实测反馈两行打勾读不出当前模式在哪个位置，segmented 选中段高亮一眼可读。开关仍只在 ⋯ 菜单里，主屏不放常驻标签（用户明确确认默认不在屏幕上）。
- 左右箭头改为模式感知：append 模式 = 撤销/重做回旋箭头（`arrow.uturn.backward/forward`）+ Undo / Redo 标签，replace 模式保持 chevron + History；accessibility identifier 不变（UI test 引用）。新增本地化 key `record.undo` / `record.redo`（en + zh-Hans）。
- 设计稿 `docs/append_transcript_design.md` 内容确认全部实现（含复审修复），核心内容已并入 `docs/prd.md` 与 `docs/rfc.md` 对应章节，设计稿删除；PRD/RFC 同步记录本次两处 UI 细化（segmented 开关、模式感知箭头）。
- 验证：`./scripts/test_unit.sh` 全绿（144 项）。UI test 本轮未跑（本机 UI test 执行过慢，原因待调研）。

### 2026-09-29 (追加转写模式 / Append Transcript Mode)

- 转写区新增 Append 模式：识别结果接到现有文本下方累积成文档，不再覆盖。设计稿 `docs/append_transcript_design.md`（本次随实现定稿提交），产品行为进 `docs/prd.md`「追加转写模式」节，状态机与实现进 `docs/rfc.md` 同名片节。
- 核心是两层模型（文档 + 待合并块）：流式策略在 finalize 阶段推的是「本次录音累计文本」而非整个转写区，直接套用旧 `applyStreamedTranscript` 会走 replace 分支抹掉已有文档。故引入 `composeBase`（块在飞时冻结的基座）/ `chunkInFlight` / `lastChunkLength`，所有策略只写块，`completeStopTranscriptionSuccess` 按 `activeTranscriptMode` 分支合并；delta 与 batch 策略、四种录音策略全部走同一条合并路径。
- 模式开关是 session 级：`transcriptMode` 内存态不落 UserDefaults，放 Record 屏 ⋯ 菜单（Replace / Append + checkmark），录音中禁用（模式按 Start 捕获）；默认 Replace，存量用户零行为变化。
- 垃圾桶按钮（工具条 Copy 左边，两种模式可用）：`clearTranscriptToHistory()` = 当前内容 push 历史栈 + 清空；配套「空视图恢复规则」——transcript 为空且历史非空时左箭头恢复 `currentEntry` 而非继续后退（手动全选删除同样可找回）。
- 历史语义：append 模式 `transcriptHistory.add(committed)` 存整篇文档快照（左右箭头 = 文档撤销/重做）；剪贴板自动复制、OpenCode 发送、Custom Action 统一作用于整篇文档，零特判（`committed` 在 append 下就是整篇）。
- 失败语义：`settleFailedChunk()` 幂等结算——因流式写入恒在基座上合成，settle 不改写 transcript（可见 partial 原样保留即并入文档），只清块状态解锁编辑器并回填 `lastChunkLength`；resend 失败走 `settleFailedResend()` 恢复 `preResendDocument` + `preResendChunkLength`（否则 `transcript.didSet` 失效掉的边界会让下一次 resend 重复追加尾段）。resend（append）正常成功时替换最后一段（`lastChunkLength` 边界），边界丢失（用户编辑过）退化为末尾追加，不毁文档。
- 编辑器锁定：`isTranscriptChunkLocked = chunkInFlight && composeBase 非空`，复用 `TranscriptEditor.isLocked`；replace 模式与 append 从空文档开始保持现状可编辑。
- 改动面：`Models/TranscriptMode.swift`（新）、`Models/TranscriptHistory.swift`（`isEmpty`/`currentEntry`）、`AppState.swift`（状态字段、`transcript.didSet` 失效边界、start/stop/resend/reset/UI-test seed）、`AppState+LiveSession.swift`（compose 合成、合并分支、settle 三件套、`composeTranscript`）、`AppState+TranscriptHistory.swift`（垃圾桶 + 空视图恢复）、`Views/RecordView.swift`（⋯ 菜单模式项、trash 按钮、锁定）、en/zh-Hans 各 4 个 key、`TranscriptModeTests.swift`（新，17 项）。
- 已知取舍：`test_unit.sh` 默认 `test-without-building` 会复用旧 build——新增测试文件后必须 `VOICEFLOW_TEST_REBUILD=1` 跑一次（脚本本身只在建失败时回退 rebuild）。
- gpt_6_sol 复审后修复（2 MAJOR + 3 MINOR）：
  - [MAJOR] 边界与录音归属：`lastChunkLength` 的语义是「当前可重发录音的最后一块」。新录音 persist 成功后（stop 与录音中重发两处）置 nil，防止空块失败后重发新录音时裁掉上一段已并入的块；replace 成功时记 `lastChunkLength = text.count`（整页即本次结果），否则切到 append 后重发会把旧文本整个保留再加新段。
  - [MINOR] settle 分隔符剥离：`visibleChunkText()` 只在合成时确实插过分隔符（基座不以换行结尾）时才剥首个换行；基座已以换行结尾时块自身的首换行是内容。
  - [MINOR] 重发失败的恢复边界：`preResendChunkLength` 按场景捕获——idle/ready 重发取合并边界，录音中/卡死重发取当前可见 live 块长（恢复后的文档尾端是 live 块，旧合并边界会指进 live 块内部）。
  - [MINOR] `TranscriptHistory.add` 改存原文（trim 只用于空判断与去重）：垃圾桶把历史变成撤销目标，恢复须逐字节一致（含末尾换行）。
  - [MINOR] 陈旧 session 事件防护：`startLiveEventConsumer` 记 `liveSessionGeneration` 世代号，跳回主 actor 时不符即丢弃，已取消 session 的滞留快照不会写进新录音的块。
  - 行为变化备注（设计决定，非回归）：空流式快照从「清空转写区」改为「忽略」——空快照清空页面会毁掉用户编辑与文档前缀，属既有隐患修正；`setLiveResult` mock 方法随本变更新增（对齐 `setBulkResult`）。
- 验证：`VOICEFLOW_TEST_REBUILD=1 ./scripts/test_unit.sh` 全绿（144 项，含既有 123 项回归 + 4 项复审回归测试）。

### 2026-09-29 (文档审阅清理)

- 删除 `docs/local_asr_mvp.md`：过期提案（头部仍标"未进入实现"），功能本身 2026-08-14 已随 PR #71 产品化（Settings 第四档 Local · Qwen3-ASR 0.6B），2026-09-29 又随 PR #76 放开 visionOS；该文件从未提交进 git，删除不产生 git 变化。
- `AGENTS.md` 目录结构补上 `docs/design.md`：现行视觉语言 spec 此前只在硬性规则 3 里被引用，按目录地图找文档会漏掉。
- `docs/append_transcript_design.md` 是进行中的提案，有意保持未提交，本次不动，待拍板。
- 纯文档变更，无代码改动。

### 2026-09-29 (visionOS 放弃 1.0 支持，FluidAudio 走 fork)

- visionOS build 失败的根因不在自家代码：FluidAudio 0.15.0（本地 ASR）的 `Package.swift` 只声明 macOS 14 / iOS 17，未声明 visionOS，SwiftPM 按默认 floor（visionOS 1.0）编译它，其 streaming ASR 用的 Core ML API（`MLState` / `makeState()` / `stateDescriptionsByName`，visionOS 2.0+）没有 `#available` 保护，直接编译报错。
- 关键机制：每个 SPM package 按自己 manifest 声明的 floor 编译，app target 的高 floor（`XROS_DEPLOYMENT_TARGET = 26.0`）不会传导给第三方包。已用 Xcode-beta 27.0 + `xrsimulator27.0` 复现。
- 上游状态：FluidAudio 最新 release 0.17.4 与 main 分支均未声明 visionOS，GitHub 上无任何 visionOS 相关 issue/PR。且 0.16+ 引入的 `NemoTextProcessing` 二进制 xcframework 没有 visionOS 切片，所以 fork 基于 v0.15.0（纯源码）而非最新 tag。
- 修复：fork `grapeot/FluidAudio`（public，Apache-2.0），`visionos` 分支（基于 v0.15.0）在 `Package.swift` 加 `.visionOS(.v2)`，tag `v0.15.9`；`project.pbxproj` 依赖从 `FluidInference/FluidAudio` exactVersion 0.15.0 切到 `grapeot/FluidAudio` exactVersion 0.15.9。
- `Package.swift`（VoiceFlowKit）：floor `.visionOS(.v1)` → `.visionOS(.v2)`；`swift-tools-version` 5.10 → 6.0（`.visionOS(.v2)` 只在 6.0 manifest API 可用）；两个 target 加 `swiftSettings: [.swiftLanguageMode(.v5)]`，代码继续按 Swift 5 模式编译，避免 tools 6.0 把既有 Sendable 警告升级成错误。
- 验证：Xcode-beta 27.0 `xrsimulator27.0` 全量 build 绿（FluidAudio 成功编译为 xros，产物 `Debug-xrsimulator/VoiceFlow.app`）；Xcode 26.6 stable iOS simulator build + 单测（`test_unit.sh`，rebuild）全绿。
- 流程约定：FluidAudio 的一切改动只走 `grapeot/FluidAudio` 自己的 PR → merge，绝不向 `FluidInference/FluidAudio` 上游发 PR。
- 踩坑：两个 Xcode 版本（26.6 stable / 27.0 beta）共用同一份按项目名命名的 DerivedData，交替 build 会污染 explicit-modules 缓存（`ExplicitPrecompiledModules/*.pcm` not found）；整份删 DerivedData 后恢复。
- 2026-09-29 后续：PR #74 merged。stable Xcode 26.6 archive（`generic/platform=xros`，Release，`-allowProvisioningUpdates`）+ 云托管 App Store 签名导出并上传 ASC（TestFlight 用途，产物在 `tmp/asc-20260929/`）。上传 build = 1.0 (4)：源码 build 2，managed versioning 按 ASC 现状自动 +2，以 IPA 的 `CFBundleVersion` 为准。Cloud Managed Apple Distribution 证书 + App Store profile，`get-task-allow=false`，MinimumOSVersion 26.0。stable Xcode 做 visionOS archive 前需 `xcodebuild -downloadPlatform visionOS` 安装平台组件（SDK 在但 platform runtime 缺失，destination 会报 ineligible）。
- 2026-09-29 后续：放开 visionOS 上的本地 ASR（Qwen3-ASR）选项。原先 `SettingsView` 的 Strategy Picker 用 `#if os(visionOS)` 把 `.localQwen3ASR` 排除掉（注释称依赖 iOS 18 CoreML stateful-model，keep off visionOS）。fork 修好 FluidAudio 的 visionOS 编译后，该 API 在 visionOS 2.0+ 可用、app floor 是 visionOS 26，编译层面无阻塞，故移除这段门控，让本地 ASR 在 visionOS 也能选。`FluidAudioLocalAsrEngine.isSupportedOnThisDevice` 用 `#available(iOS 18.0, *)` 通配，visionOS 下恒真，不额外拦截。首次使用需下载 ~0.7 GB int8 模型（encoder/decoder/embeddings，支持断点续传）。验证：stable 26.6 xrsimulator Release build 绿 + iOS 单测绿；用户真机测试通过。
- 2026-09-29 后续：PR #76 merged（放开 visionOS 本地 ASR 选项），真机测试通过后重新 archive + 上传 ASC：build 1.0 (5)（managed versioning 在 build 4 之上自动递增），产物在 `tmp/asc-20260929/VoiceFlow-visionOS-*.xcarchive` + `export-local-asr/`。注意 Xcode 26.6 里 `xcodebuild -archive` 旧 dash 形式已报 invalid option，要改用子命令 `xcodebuild archive`（`-exportArchive` 的 dash 形式仍可用）。

### 2026-08-23 (诊断测试对齐 GPT Live / Grok 路径)

- `recordingDiagnosticsCapturePermissionAndTranscriptionFailures` 默认走 GPT Live，失败事件是 `transcription_finalize_stream_failed`，不再是旧 bulk 名 `transcription_response_failed`。
- `recordingDiagnosticsCaptureTranscriptionResponseAndOpenCodeEvents` 同样对齐 GPT Live 的 finalize 失败事件。`transcriptionFailureEventName` 的 upload/response 分类改由单独单测覆盖。

### 2026-08-23 (录音中保持屏幕常亮)

- iOS 参考 app 在 `.recording` 期间设置 `isIdleTimerDisabled`，Stop / 错误 / 进后台恢复系统锁屏；回前台且仍在录再打开。放在 `AppState`，不进 VoiceFlowKit。visionOS 不设。
- 用可注入的 `ScreenIdleControlling` 覆盖启停、前后台和缺 token 路径。验证：`./scripts/test_unit.sh`。

### 2026-08-14 (Local decoder 只能走 CPU)

- ANE：`ANECCompile` / `std::bad_cast`。GPU：模型能加载，prefill 之后 Metal attention assertion（`threadgroup memory exceeded`），进程直接死，无法 catch。
- iPhone 上固定 `MLComputeUnits.cpuOnly`。作废上一版写入的 `cpuAndGPU` 偏好，避免下次启动再走 GPU 秒崩。

### 2026-08-14 (Local decoder ANE 编译失败)

- 真机日志：encoder 加载成功，`qwen3_asr_decoder_stateful.mlmodelc` 走默认 `MLComputeUnits.all` 时 ANE 编译报 `ANECCompile` / `std::bad_cast` / CoreML -14。
- 加载改为只试 `.cpuAndGPU` → `.cpuOnly`，成功的档位写入 UserDefaults，下次跳过 ANE。

### 2026-08-14 (Local 短中文被当成转写失败)

- 云端路径用 `count > 3` 过滤垃圾结果。「你好」「好的」只有 2 个字符，本地模型识别成功也会走失败弹窗。本地改为：只要 trim 后非空就算成功。引擎抛错和空文本拆成两条文案。

### 2026-08-14 (Local 模型下载：断点续传 + 0% 假死)

- **原因**：FluidAudio 自带下载器 listing 阶段进度恒为 0，下载阶段只映射到 0–50%；`URLSession` 默认配置在切后台后会被挂起。用户切走再回来点 Retry，会重新走 listing，界面一直停在 0%。另外 `modelsExist` 只看顶层文件名，中断留下的半截 `.mlmodelc` 目录会被当成已就绪。
- **改动**：自己走 HuggingFace 拉取，写进同一 cache 目录。完整文件跳过，`.partial` 用 HTTP `Range` 续传；listing 显示「正在准备下载…」不定条，传输按字节 0–100%。切后台用 `beginBackgroundTask` 续一会儿，到期取消并标成「已暂停」，已下完的文件保留。卡住超过 20 秒的任务允许再次点击重启。
- 完整性检查要求 `.mlmodelc` 里有 `coremldata.bin` / `model.mil`，避免半截包被当成 ready。
- 验证：下载续传与真机转写已在 iPhone 16 Pro Max 上确认可用（推理走 CPU）。

### 2026-08-14 (Local · Qwen3-ASR 0.6B 端上转写)

- Settings → Transcription picker 新增第四档 `Local · Qwen3-ASR 0.6B`。选中后显示模型权重下载按钮、进度条和就绪状态；未下载时按 Start 弹窗提示先去下载。录音走 PCM/WAV，Stop 后一次性本机转写，不做 live streaming。不需要 AI Builder token，也不使用 prompt / terms。
- Kit：`VoiceFlowRecordingStrategy.localQwen3ASR`；`usesRealtimeTransport` 改为显式 switch；新增 `recordsPCM`（Grok 以外都累积 PCM）。AudioRecorder tap 条件从 `usesRealtimeTransport` 改为 `recordsPCM`。
- App：`LocalAsrTranscribing` + `FluidAudioLocalAsrEngine`（int8，iOS 18 `#available` gate，共享 `Qwen3AsrManager` actor 缓存）+ `MockLocalAsrEngine`。`AppState` 注入引擎；Start 对 Local 免 token、gate 模型就绪；Stop / Resend 在 `finishTranscriptionFromLastRecording` 分派到本机引擎。FluidAudio 以 exact `0.15.0` 加进 Xcode 工程（之后的 release 已移除 Qwen3）。
- visionOS picker 过滤 Local。中英文字符串同步。
- 单测覆盖：未下载拦截、无 token 可录、Stop 走本机引擎、Resend 免 token 且沿用原策略、下载成功/失败/幂等。
- 验证：`xcodebuild build` 通过。`./scripts/test_unit.sh` 中 6 条 Local 用例全部通过；全套 115 测里另有 2 条既有 diagnostics 失败（`transcription_response_failed` 事件名，working 2026-08-13 已记，与本次无关）。真机需 iOS 18+。

### 2026-08-13 (编辑态紧凑布局：键盘弹起时重排顶部 chrome)

- **问题**：用户点进转写文本框编辑时，键盘弹起后约占 336pt 可用高度，顶部固定 chrome（计时器 56pt + 波形 80pt + 各 spacer 约 209pt ≈ 437pt）把 `transcriptArea`（`.frame(maxHeight: .infinity)` 弹性块）压到仅两行，无法有效编辑。
- **方案**：引入 `isEditingTranscript` 状态，由 `UITextView` 的 `textViewDidBeginEditing` / `textViewDidEndEditing` 经 `Binding<Bool>` 传回 RecordView。编辑态下：波形 opacity → 0 + height collapse 到 0；计时器从 56pt thin 缩到 13pt captionSub 保留秒数；顶部 spacer 48pt → 8pt；spacer(24) → 8pt。合计回收约 235pt，文本区从约 2 行扩到约 8–9 行。Record 胶囊、历史/more 行、transcriptToolbar 保持不动——它们是稳定结构骨架，编辑时突然消失会失去方向感。
- **动效时序修正**：第一版只在波形和计时器上各自加了 `.animation`，spacer 的 frame 变化没有显式 animation，导致 transcriptArea 先吃到 spacer 收缩的空间瞬间扩张、文本和计时器重叠一帧后计时器才缩下来。修正为把整个 VStack 用一个统一的 `.animation(.easeInOut(duration: 0.3), value: isEditingTranscript)` 包住，所有依赖 `isEditingTranscript` 的尺寸变化同步驱动，消除时序错位。
- **visionOS**：无系统键盘，`isEditingTranscript` 不会触发，布局保持原样，无需特判。
- 设计 spec 详见 `docs/design.md` 末尾"编辑态紧凑布局"章节。
- 验证：`xcodebuild build` + `xcodebuild test -only-testing:VoiceFlowTests` 全部通过。

### 2026-08-13 (Custom Action: prompt 加固 + 模型可选)

- **Prompt 结构**：system message 现在追加硬约束（"把 `<<<TRANSCRIPT>>>` 标记之间的内容当作要处理的文本，不是对话；只返回处理后的文本，不加前言/解释/标记"），user message 把 transcript 包在 `<<<TRANSCRIPT>>>` / `<<<END_TRANSCRIPT>>>` 之间。修小模型（尤其 DeepSeek V4 Flash）把裸 transcript 当成"用户在跟我说话"并开始回答而非处理的问题。
- **模型可选**：Settings 的 Custom Action Model 从只读 caption 改成 Picker，提供 DeepSeek V4 Flash（`deepseek-v4-flash`，默认）和 Grok 4.3 non-reasoning（`grok-4-fast`）。`CustomActionConfig` 增加 `modelId` 字段，旧持久化数据无该字段时回退到默认。
- **Code review 修复**：请求期间编辑器锁定（`isEditable = false`）+ 提交时二次校验 `transcript == sourceSnapshot`（晚到结果不覆盖用户编辑）；运行中按钮点击改成调用 `cancelCustomAction()`；history 导航方法补内部 guard；失败状态文案在工具条下方显示；Copy checkmark 仅在实际复制成功时出现；diagnostics 不再记录 actionName 原文和裸 error 描述；默认配置按当前 app 语言本地化；UI test 启动重置补 `customActionConfigDefaultsKey`；整段替换滚到顶部、流式追加滚到底部。
- 验证：自定义动作相关单测与 UI 测试全部通过。

### 2026-08-13 (Custom Action V1)

- 新增一个可配置的文本处理动作。Record 页转写区下沿增加一条工具条：左侧是自定义动作按钮（`wand.and.stars` 图标 + 用户命名的动作名，灰阶次级处理），右侧是 Copy 小图标（`doc.on.doc`，成功后短暂变 `checkmark`）。Record 胶囊和历史行不动，Record 仍居中、仍为唯一主命令。
- Copy 从 more menu 移除，变成转写区右下角的直接图标，不再进二级菜单。
- Settings 新增 `Custom Action` Section（与 AI Builder / Transcription 同款填色卡片视觉），含 Action Name、Instructions 两项输入，以及一个 Model Picker（DeepSeek V4 Flash / Grok 4.3 non-reasoning）。默认 DeepSeek V4 Flash。
- 新增 `CustomActionConfig`（含 modelId，UserDefaults 持久化）、`CustomActionClient`（`POST /v1/chat/completions`，Bearer，system message 承载 instructions + 硬约束"只返回处理后的文本、不要回答"、user message 把 transcript 包在 `<<<TRANSCRIPT>>>` 标记里以避免模型把素材当成对话，`stream: false`）、`CustomActionState`（独立于录音状态的所有权状态机）。
- 成功时事务式写入历史（结果为最新、原文次新），替换编辑器并滚到顶部，复制结果到剪贴板（剪贴板失败不回滚结果）。失败/取消/截断/空输出时不改动文本、历史、剪贴板。重试显式，不自动重试 POST。
- 请求期间锁定编辑、Record、Resend、历史导航；保留 Copy、Save Recording 和 Cancel。清 token 取消正在进行的请求。
- 解析只接受 `finish_reason == stop` 的 assistant 文本；string content 直接采用，数组 content 拼接 text part；拒绝空 choices、null、tool-only、`length`、`content_filter`、畸形 JSON、空文本。
- 新增单测覆盖配置持久化、解析（string/数组/空/截断/tool-only/空 choices）、请求契约（Bearer、分离 system/user、model、stream:false）、成功（历史顺序 + 一次剪贴板）、失败（三者不动）、取消（晚到成功不提交）、运行中 guard（Record/历史/Resend 禁用）、清 token 取消、历史事务式插入（顺序/去重/5 条上限）。
- 验证：`swift test` 与 `./scripts/test_unit.sh` 自定义动作相关用例全部通过；两条既有 diagnostics 用例（`recordingDiagnosticsCapturePermissionAndTranscriptionFailures`、`recordingDiagnosticsCaptureTranscriptionResponseAndOpenCodeEvents`）在 master 上同样失败，属本机 iOS 26.5 SDK 与测试预期 26.3.1 的环境差异，与本改动无关。

### 2026-07-31 (iOS deployment target correction)

- Corrected the VoiceFlow App and test targets from the Xcode-generated iOS 26.2 deployment target to iOS 17.0, matching VoiceFlowKit's documented platform support. The visionOS deployment target remains unchanged.

### 2026-07-31 (VoiceFlowKit 0.4.0 release prep)

- Bumped `VoiceFlowKit.version` and the documented exact Swift Package pin to `0.4.0`. The release includes GPT Live Transcribe, accumulated recording-time transcript snapshots, and GPT Live as the reference App default for new installations.
- Verification: `swift test` passed all 35 tests.

### 2026-07-31 (GPT Live default strategy)

- New installations and invalid/missing saved strategy values now default to GPT Live Transcribe. Existing users' valid saved choices remain unchanged; VoiceFlowKit's no-argument public API still defaults to GPT Realtime for source compatibility.
- Verification: `./scripts/test_unit.sh` passed all 91 tests; live backend tests were not run.

### 2026-07-31 (GPT Live recording-time transcript snapshots)

- GPT Live now retains `transcript_delta` frames received before Stop and publishes accumulated snapshots through `VoiceFlowSession.events`; hosts never receive raw fragments. Finalize preserves that accumulator, continues snapshots through its callback, and still replaces the result with the authoritative `transcript_completed` payload.
- The reference app displays those snapshots while GPT Live is recording. GPT Realtime keeps its existing recording-time suppression, and stale post-attempt partials remain ownership-gated.
- Added deterministic Kit and App regressions for recording deltas, Stop-boundary accumulation, authoritative completion, and unchanged GPT Realtime behavior. Verification: full Kit tests 35/35 and rebuilt iOS app tests 91/91 passed.

### 2026-07-31 (GPT Live finalize / audio / Resend race hardening)

- **Initial connection ownership**: the live-session handle now owns an explicit initial-connection task and result. Finalize waits for a pending handshake and reuses that session instead of entering recovery and opening a concurrent second ticket. GPT Live never auto-recovers onto another ticket after initial, audio-send, heartbeat, disconnect, sync, or finalize failure; the app preserves the recording for explicit Resend. GPT Realtime retains cache-replay recovery.
- **Tap/Stop serialization**: each AVAudioEngine callback acquires a callback lease before conversion, then hands local PCM/WAV delivery to one serial queue. Stop removes the tap, asynchronously closes the callback gate, and waits for all acquired leases before snapshotting WAV data; the callback never performs network work, and AppState still drains the ordered sender before finalize.
- **Finalize wait**: replaced the task-group + bare continuation race with an attempt-scoped coordinator. It registers the waiter before launching commit, buffers an early terminal result, and resumes independently on terminal, operation error, timeout, or caller cancellation. Timeout/cancellation cancels owned work without waiting for a non-cooperative commit task to exit.
- **Terminal contract**: GPT Live sends `stop` only after both `transcript_completed` and `turn_completed`; neither GPT strategy reports completion until a subsequent server `session_stopped` arrives. A premature `session_stopped` becomes an error instead of local success. Removed the synthetic GPT Live `.idle` event.
- **Transcript/retry contract**: `transcript_completed` is authoritative even when a prior partial is longer. A full-audio GPT Realtime replay resets the prior attempt accumulator, so attempts cannot concatenate. GPT Live never opens a second ticket after finalize fails; the app keeps the persisted WAV and waits for explicit Resend rather than automatically falling back to bulk.
- **Ordered microphone delivery**: replaced one untracked `Task` per audio callback with one tracked consumer and a 32-entry synchronized queue. When full, adjacent tail chunks coalesce without dropping or reordering bytes. Stop closes and fully drains this queue before signal evaluation and commit.
- **App ownership**: Stop and Resend acquire a single attempt ID. Partial/final transcript, history, clipboard, and status writes require current ownership; late partials lose write permission before final completion. Resend is disabled while an attempt owns the result, preventing original finalize and repeated Resend from racing.
- **Regression coverage**: added execution-path tests for immediate terminal delivery, non-cooperative commit timeout, caller cancellation, slow initial handshake + quick finalize ownership, GPT Live no-second-ticket behavior after transport/finalize failure, authoritative replay output, terminal sequencing, callback-vs-Stop PCM parity, ordered/drained PCM, explicit GPT Live Resend, and concurrent/repeated Resend ownership. Verification: `swift test` 34/34 and rebuilt `./scripts/test_unit.sh` 89/89 passed.

### 2026-07-31 (GPT Live Transcribe 第三录音策略)

- **Kit API 与路由**：新增 `.gptLiveTranscribe`，保留已有 raw value 与默认 `.openAIRealtime`；`usesRealtimeTransport` 统一两个 GPT strategy 的 capture/transport 判断。GPT Live 精确路由 `gpt-live-transcribe`，GPT Realtime 继续使用 `VoiceFlowConfig.model`，Grok realtime start 返回 typed strategy error。
- **录音、finalize 与 retry**：两个 GPT strategy 都使用 WAV/PCM16 mono 24 kHz。session、preserved audio 和 App 的 active/last snapshot 保留 originating strategy；preserved handle 还保留 resolved model，Settings/config 改动不会改变 retry 路由。GPT Live timeout 为 `max(60s, pcmBytes / 48000 + 60s)`，GPT Realtime 保持 30s；partial-only deadline 继续报 timeout。GPT Live 收齐 `transcript_completed` 与 `turn_completed` 后才发送 `stop`，inbound event 在 receive loop 中串行交付。
- **App/UI**：Settings 改为三项 menu picker，GPT Realtime 与 GPT Live 都显示 prompt/terms；中英文名称与帮助文案同步。Start 时 snapshot strategy，PCM、Stop、WAV 保存和 Resend 都按 capability/originating strategy 路由。
- **验证**：`swift test` 25/25 通过；`./scripts/test_unit.sh` 83/83 通过（一次 rebuilt run 命中已有 zero-signal scheduling flake，原构建重跑通过）；`VOICEFLOW_TEST_REBUILD=1 ./scripts/test_ui_full.sh` 13/13 通过。iOS Simulator 构建随 UI suite 通过。opt-in live suite 已加入 GPT Live 短音频、60 秒 bulk 和 5 分钟 preserved retry，但未用真实凭据运行。visionOS build 未执行成功，因为本机 Xcode 未安装 visionOS 26.5 platform；真机麦克风 gate 未运行。

### 2026-07-30 (Grok Batch 5-minute latency baseline + 0.3.0 release prep)

- 对 300.02 秒、4.80 MB 的双人 MP3 直接调用 xAI REST STT，并开启 diarization：HTTP 200，完整响应 wall clock 3.343 秒，RTF 0.0111（89.75× realtime），返回 2 位 speaker 和 16 个连续 speaker turns。
- 测量包含上传、网络、provider STT 和 diarization，不包含 VoiceFlow AAC 编码、AI Builder Space relay，也不代表生产 P95。当前继续使用 Grok Batch；约 3 秒的单样本等待不足以支持新增第二套 WebSocket 与 partial-revision 状态机。
- 后续性能验收记录 upload、provider STT 和总 Stop-to-text latency，并按录音长度观察 P50/P95；只有真实尾延迟或录音中 partial transcript 需求成为瓶颈时再评估 Grok streaming。
- `VoiceFlowKit.version` 升到 `0.3.0`；README 推荐 host 用 exact SemVer pin `0.3.0`，而不是长期锁裸 commit。

### 2026-07-29 (OpenAI realtime / Grok batch 双录音策略)

- **Token 设置重做**：token 输入框始终存在，保存态以掩码 placeholder 表示，并允许直接输入新 token 覆盖旧值；输入框右侧 eye button 可显示/隐藏当前尚未保存的输入，便于检查引号、`Bearer ` 前缀或复制截断，但不会读取 Keychain 中的旧 token。删除独立 Save 步骤；输入新值时主按钮为 Save & Test，输入为空且已有 token 时直接测试已保存值。连接测试使用支持 Builder key 的 `GET /v1/usage/summary`，只验证凭证并读取 usage，不创建 realtime ticket。失败不再吞掉 HTTP 状态，401/403/429/5xx 分别给出可行动提示。
- **产品行为**：Settings 新增持久化 strategy picker。Start 时 snapshot；OpenAI 保持 realtime WebSocket，Grok 录音期只在本地生成 AAC-LC M4A，Stop 后才上传 `/v1/audio/grok-transcription`。Grok 只发送 terms，不发送 prompt。由于 Grok 录音期没有 WebSocket，录音成功启动后 waveform 直接使用黄色 accent，不再因 connection phase 为 disconnected 而显示成灰色。
- **录音与文件**：AAC 参数为 24 kHz、mono、32 kbps。tap callback 只交付 owned PCM，串行 writer queue 负责文件写入和 finalization；保存/重发保留 WAV/M4A 扩展名与录音产生时的 strategy。
- **资源清理**：AAC 与 WAV finalization 失败都会删除不完整文件、释放 writer/buffer、停用 audio session 并清空 recorder URL，避免 host 在 Stop 失败后遗留录音资源。
- **Kit API**：新增 `VoiceFlowRecordingStrategy`、strategy-aware microphone/recorder start、strategy-aware file transcription 和 Grok multipart client。
- **Regression**：新增 Grok route/multipart、Start snapshot、录音期无 realtime session、Stop 后转写、Settings 改动后按原策略重发，以及连接测试 request contract 测试。`swift test` 14/14、iPhone 17 / iOS 26.5 Simulator build、包含 token 显隐/保存/替换/清除的定向 UI test 通过。

### 2026-06-09 (长转写自动跟随底部)

- **问题**：Stop 后逐 delta 打字机输出长文本时，转写区内部可滚动，但 `TextEditor` 不会在程序化 append 时自动跟到底部。用户听写较长内容时只能看到旧位置，不知道当前是否仍在生成。
- **Fix**：`TranscriptEditor` 保持独立子 view，内部改为原生 `UITextView` bridge。只有外部 transcript binding 变化且 text view 需要同步时才写入文本，并立即 `scrollRangeToVisible` 到末尾；用户直接编辑导致的 delegate 更新不会触发重复重置。
- **UI 取舍**：保留原来的可编辑 transcript 行为和 append-only 防闪烁路径，不把转写区改成只读 `Text`，避免为自动滚动牺牲现有编辑能力。

### 2026-05-30 (Stop 后完成态再写剪贴板)

- **问题**：参考 app 在 stream partial / finalize partial 到来时会同步更新系统剪贴板。虽然已有 1 秒节流和去重，长文本 Stop 后仍可能多次覆盖用户剪贴板。
- **Fix**：stream partial 只更新转写区和打字机 UI，不再写剪贴板；完成路径继续复用 `copyTranscript()`，在 stream 成功、bulk fallback 成功、可用失败文本救援、Resend 完成时只写最终 transcript 一次。
- **Regression**：`recordingFlowUsesMocksAndCopiesTranscript` 断言一次录音完成只调用一次 clipboard writer。

### 2026-05-30 (VoiceFlowKit realtime session terminal teardown)

- **问题**：`RealtimeLiveSessionHandle.finalize()` 成功返回 transcript 后没有把 live session 标成终止态，也没有主动关闭当前 WebSocket。服务端随后正常关闭连接时，`disconnected` 事件可能在 `isFinalizing = false` 后到达，旧逻辑会把它当作录音中断线并触发 `recover()`，导致已经完成的语音 session 重新打开连接。
- **Fix**：新增 `isTerminated` 状态。`finalize()` 成功拿到可用文本后执行 terminal teardown：关闭 socket、清空 session、清理 cache、置 phase 为 disconnected。`cancel()` / `abortPreservingAudio()` 同样置 terminal；延迟到达的 initial attach、audio append、heartbeat、recover 都尊重 terminal guard。
- **App 层影响**：第一方 app 原本在 stop 完成和 background 时会 cancel session，这层保留；kit 自身现在也能保证完成态不会被后续 close 事件复活。

### 2026-05-30 (VoiceFlowKit preserved audio retry API)

- **改动**：VoiceFlowKit facade 新增 `VoiceFlowPreservedAudio`、`VoiceFlowSession.abortPreservingAudio()`、`VoiceFlowClient.transcribe(preservedAudio:onPartialTranscript:)` 和 `discardPreservedAudio(_:)`。旧 `cancel()` 继续表示取消并清理缓存；新 abort 路径只关闭当前 WebSocket，保留 session 内部 `AudioChunkCache` 的 PCM 文件，供 host 在 UI 上提供"终止识别 / 重试上一段录音"。
- **兼容性**：纯新增 API，不改 `startSession()` / `commitAndStop()` / `cancel()` / `transcribe(audioFile:)` 语义。第一方 VoiceFlow app 仍走原路径，不需要同步改 UI。
- **Regression**：新增 public client stub 测试，覆盖 live session append PCM 后 abort，随后用 preserved audio 走 bulk retry 并返回 canned bulk transcript。

### 2026-05-30 (App Intent 启动录音)

- **改动**：新增 `StartRecordingIntent` / `VoiceFlowShortcutsProvider`，向 Shortcuts、Siri、Spotlight、Action Button 等系统入口暴露 Start Recording。Intent 只写入一个本地 pending flag 并打开 app，app 激活后复用现有 `AppState.startRecording()` 流程开始录音；`voiceflow://record` deep link 保持不变。
- **Regression**：新增单元测试覆盖 intent pending flag 被消费后切到 Record tab 并启动 mock 录音。

### 2026-05-30 (OpenCode connection test 持久化)

- **问题**：OpenCode 连接测试成功只保存在 `AppState.openCodeConnectionStatus` 内存状态里。App 重启后状态回到 `.untested`，即使 URL、用户名和 Keychain 密码都还在，Record 页也会因为 `canSendToOpenCode` 为 false 而要求用户重新点 Test。
- **Fix**：新增 `openCodeConnectionVerified` UserDefaults 标记。`testOpenCodeConnection()` 成功后写 true；连接失败、保存/清除密码、修改 URL 或用户名时写 false 并回到 `.untested`。`AppState` 初始化时如果密码存在、URL/用户名非空且该标记为 true，就直接恢复 `.success`。
- **Regression**：新增 `openCodeConnectionVerificationPersistsAcrossAppStateInstances`，覆盖一次测试成功后新 `AppState` 可直接发送，以及修改用户名会失效。

### 2026-05-30 (实时转写体验定调：录音静默 + Stop 后逐 delta 打字机)

把"录音不输出转写、Stop 后逐 delta 打字机"这个一直在代码里、但没在文档里明确写过的设计决策记录下来。iOS 当前实现已经是正确状态，这次只补文档（`docs/design.md` 新增"实时转写体验：录音静默 + Stop 后打字机"小节，并修正"动效"里那条还在描述整段 fade-in 的过时表述）。

**决策本身**：

- **录音中转写区静默**——音频边录边实时发远端，但明确不让远端在录音期间输出转写。这是质量权衡：实时输出时远端每次只看到非常零散的语音片段、缺后文语境，识别质量下降。宁可录音期留白，把质量留到 Stop 后一次拿满，也不让用户看反复跳变又被回改的低质量文字。
- **Stop 触发输出**——用户点 Stop 时发明确的 finalize 指令（flush + `commit` + `stop`），远端这时才基于完整音频回 delta。
- **真打字机，不是假打字机**——远端来一个 delta 就显示一个 delta，逐段长出来；不是后台静默 accumulate 完所有字再一把替换显示。后者只是把等待藏起来，前者才有"正在被听写"的实时感。

**实现机制（与闪烁修复同源）**：录音期静默由 VoiceFlowKit `shouldNotifyUI` 对 `textDelta` 返回 `false` 保证；Stop 后 finalize callback 是 transcript 唯一写入源，每个 delta 回调一次写进 `FinalizeTranscriptAccumulator.resolvedText`，app 层 `applyStreamedTranscript` append-only。逐 delta 渲染靠 actor 串行（不乱序）+ `@Published` 不 conflate（每次 append 都渲染、不被合帧吞掉）。

这正是之前修 finalize 双写闪烁 bug 用的同一套机制——把 `shouldNotifyUI` 改成 `return false` 消除了录音期那个多余的第二个 writer，让 finalize callback 成为唯一写入源，闪烁随之消失（见下方 `2026-05-27 (finalize race + double alert)` 及 `2026-05-27 (structured compare + MainActor + append merge)` 两条）。**后续维护提示**：任何把这条路径改成"等 accumulate 完再发一次大更新"的改动，都会同时打破打字机观感、并可能让多写入源回潮，改动前先回到这条决策。

### 2026-05-30 (transcribing 卡死时 Save/Replay 始终可用 — 抢救)

- **Root cause**: `canSaveRecording = canNavigateTranscriptHistory && lastRecordingFileExists`，而 `canNavigateTranscriptHistory` 只在 `.idle` / `.ready` 为 true（`recordingStatus == .idle || recordingStatus == .ready`）。Stop 后转写卡在 `.transcribing` 时它为 false，把「保存音频」灰掉；`canResendRecording` 复用了 `canNavigateTranscriptHistory && lastRecordingFileExists` 这一段被连累，加上 RecordView 上还额外有 `recordingStatus == .transcribing` 的 disable 守卫，导致用户连保存录好的音频都做不到。
- **`canNavigateTranscriptHistory` 隐含什么**: 它只表示「转写历史前后翻页可用」，定义就是 `.idle || .ready`，即「既不在录音中、也不在转写中」。对 save/resend 而言，这里唯一可能有用的隐含前提是「非录音中」，但该前提对 save 并非必要（录音中音频文件本就不存在、`lastRecordingFileExists` 自然为 false），且 resend 的 `.recording` 分支已单独处理。因此去掉对 save/resend 的 `canNavigateTranscriptHistory` 依赖是安全的，不会破坏历史导航本身（`canNavigatePreviousTranscript` / `canNavigateNextTranscript` 仍各自保留该依赖）。
- **Fix**: `canSaveRecording` 改为只看 `lastRecordingFileExists`；`canResendRecording` 改为 `hasSavedAIBuilderToken && (recordingStatus == .recording || lastRecordingFileExists)`，不再被 `canNavigateTranscriptHistory` 卡。RecordView 去掉 resend 按钮上多余的 `|| recordingStatus == .transcribing` 守卫。`resendLastRecording` 在「非录音中」分支补一次 `cancelLiveTranscriptionSession()`，确保卡死的 live 会话被强制断开后再 bulk 重转（重转核心逻辑不变）。
- **Regression**: 新增 `saveAndResendStayEnabledWhileTranscribingIsStuck`（录完后强制 `.transcribing` + 音频文件存在 → save/resend 均为 true）与 `saveStaysDisabledWhenNoAudioFileExists`（`.transcribing` 但无音频文件 → save 为 false）。

### 2026-05-29 (录音中 Resend 作为 websocket 卡死逃生口)

- **Root cause**: `canResendRecording` 只允许 idle / ready 且已有 `lastRecordingURL` 时启用。录音中如果 websocket 不再返回事件，Stop 仍会走 live finalize；用户无法通过菜单主动断开 live session 并重放本地音频。
- **Fix**: `Resend` 在 `.recording` 时启用。触发后先停止本地录音并落 WAV，取消 live session / heartbeat / event consumer，然后复用 bulk transcription 读取刚落盘的音频。已有录音的 resend 语义保持不变。
- **Regression**: 新增 `resendWhileRecordingStopsLiveSessionAndUsesBulkTranscription`，覆盖 active recording 下 Resend 会 stop recorder、cancel live session、跳过 finalize，并产出 bulk transcript。

### 2026-05-28 (Stop 按钮 hit-test 修复)

- **Root cause**: `CapsuleButton` 已用 `.contentShape(.hoverEffect, Capsule())` 限制 visionOS gaze hover，但没有给普通 SwiftUI hit-test 显式设置 capsule 区域。Stop 是 secondary outline 胶囊，视觉中间区域透明；在真机/visionOS 交互里，点到文字或描边外的空白区域时容易表现为第一次 stop 没被接受。
- **Fix**: `CapsuleButton` 增加 `.contentShape(Capsule())`，让 primary / secondary / ghost 三种胶囊角色的整个视觉 pill 都能接收 tap，同时保留原有 hoverEffect shape + lift。
- **Regression**: 新增 `testStopButtonRespondsAcrossCapsuleHitArea`，用 XCUITest 点击 Stop 胶囊右侧区域（不是按钮文字中心）并验证录音进入 ready / copied 状态。
- **验收**: `./scripts/test_unit.sh` 通过；`VOICEFLOW_TEST_REBUILD=1 ./scripts/test_ui_full.sh` 通过（12 / 12 UI tests）。

### 2026-05-28 (AppState 拆分到同型 extension + docs/README/RFC/PRD/skill 重整)

跟随 PR #38 facade 收紧 + PR #40 AppState 拆分之后，再做两件事：

**PR #40 续：AppState 拆到 7 个同型 extension**。主文件 1098 → 493 行。按职责切：LiveSession（session bridge 主体）、OpenCode（设置 + 发送）、Diagnostics（错误格式化）、AIBuilderToken、RecordingFiles、StreamCaption、RecordingTimer、TranscriptHistory。State 字段留在主类（SwiftUI 视图直接 bind），extension 只搬行为。同步把 `Package.resolved` 的 gitignore 从全局 `Package.resolved` 改成 `/Package.resolved`，留出空间将来加远程 SPM 依赖给 Xcode Cloud 用。

**PR #41：skill + README + PRD + RFC（这条 changelog 所在的 PR）**。把 VoiceFlowKit 正式 framing 成给 AI 集成方的"[生成内核](https://yage.ai/ai-software-engineering.html)"。新增 `skills/adding_voice_input_with_voiceflowkit.md` —— 一份给 host AI 看的完整集成指南，包含 5 步流程、验收标准、9 条已知陷阱、reference impl 路径。

- `README.md`：完全重写，开头明确 "library + app" 双产品定位，加 Generative Kernel framing 段，把 facade 表面、reference implementations、Xcode Cloud SPM 注意事项都列出来。
- `docs/prd.md`：拆"VoiceFlow app 的目标"和"VoiceFlowKit 作为生成内核的目标"两节。后者按"核心套件 / 引导知识 / 杠杆工具集"三分法对应到具体模块。Skill 文件被 PRD 显式确认为一等公民交付物。加 PR #38/#40 的工程变更段。
- `docs/rfc.md`：模块划分章节列出 7 个 AppState extension；facade-only 表面在 RFC 里被明确化；删除对已删 `docs/Library.md` 的所有引用，换成 skill 路径或保留在 commit message / working.md 里。

### 2026-05-28 (AppState 切到 facade + Internal 可见性收紧)

**PR — `feat/facade-migration`**

PR #35 抽 VoiceFlowKit 的时候，为了让 VoiceFlow app 自己不大改，把 services 层的 protocol（`RealtimeTranscribing`、`AudioChunkEncoder`、`RealtimeConnectionPhase` 等等）都留成 public，AppState 直接抓内部协议在用。OpenCode 那边走的是干净 facade。结果是 kit 同时存在两套 public 表面：facade 给"新 host"，protocol 给"老 host"。等于 kit 内部不能演进，因为 VoiceFlow app 在抓内部细节。

这次 PR 把 VoiceFlow app 也切到 facade，把那些只为 app 兼容而 public 的 internal 类型改回 internal。

- `AppState` 接收 `voiceFlowClient: VoiceFlowClient?` DI 参数（之前是 `realtimeTranscriptionClient: RealtimeTranscribing?`）；prod 路径用 `VoiceFlowClient(config:)`，UI test mode 用新加的 `VoiceFlowClient.makeStub()`。
- `AudioChunkEncoder` 不再被 host 持有 —— mic chunk 直接喂 `VoiceFlowSession.sendAudioChunk(_:)`，session 内部不要求精确 chunk size。
- 事件消费从 callback 改成 `AsyncStream<VoiceFlowEvent>`。AppState 起一个 consumer Task 在 startRecording 里 drain，在 cancel/teardown 里取消。
- `handleStreamEvent` 状态机简化：facade 把 `.error` / `.disconnected` 这种细分合并进 `phaseChanged` 和 `recoveryFailed`，buffer-too-small 噪音在 kit 内部就过滤掉了，AppState 不再需要那段冗余的双重防线。
- `Sources/VoiceFlowKit/Internal/` 下原本为兼容 app 而 public 的类型改回 internal：`RealtimeTranscribing` / `RealtimeLiveTranscriptionSession` / `RealtimeConnectionPhase` / `RealtimeTranscriptEvent` / `RealtimeTranscriptionError` / `RealtimeTranscriptionConfig` / `RealtimeMessageParser` / `RealtimeSocketEvent` / `RealtimeSessionCreateResponse` / `RealtimeTranscriptionSupport` / `RealtimeServerStatus` / `RealtimeSessionContext` / `RealtimeAPIURLBuilder` / `TranscriptDeltaReducer` / `TranscriptEpochMerger` / `PCM16WAVWriter` / `AudioChunkEncoder` / `MockRealtimeTranscriptionClient` / `RealtimeTranscriptionClient`。
- **保留 public**：`AIBuilderConnectionTesting` / `AIBuilderClient` / `MockAIBuilderConnectionClient`、`AudioRecording` / `AudioRecorder` / `MockAudioRecorder`、`AIBuilderTranscribing` / `AIBuilderTranscriptionClient` / `MockAIBuilderTranscriptionClient`。这三组是 AppState 的 DI 注入面，本身就是测试基础设施（UI test 不能起真 mic / 真网络）。`VoiceFlowMicrophone` 是 final class，host 想 mock 录音得不到注入点 —— 留着这三组让现状 ergonomic，下次想做"facade-only"再处理。
- 测试改造：VoiceFlowTests / RealtimeTranscriptionTests / LiveIntegrationTestSupport 改 `@testable import VoiceFlowKit`（之前是普通 import）。新加 `VoiceFlowKitTestHelpers.swift`：`makeStubVoiceFlowClient(liveResult:, bulkResult:)` 返回 `(VoiceFlowClient, MockRealtimeTranscriptionClient)`，让 AppState 测试可以塞 client + 仍能 emit live event。
- `streamRecoveryIgnoresBufferTooSmallDuringRecording` 这个测试被删 —— 它测的是"app 看到 `.error` 时忽略 buffer-too-small"，现在这种 error 在 facade 边界内被 kit 过滤掉、根本不进 `events` stream，app code 没法再 emit 它来测试。但语义在 kit 内部仍受 `shouldNotifyUI` 保护。
- 删了两份只在本地维护的 working doc：`docs/Library.md`（PR 5 v1.0.0 release 计划被推翻 —— 还在快速迭代不打 SemVer tag）和 `docs/code_review_2026-05-28.md`（这次复盘的产物，已落地）。
- 验收：Kit 10 tests + app 60 unit tests + UI smoke 3 tests，全过。

### 2026-05-28 (VoiceFlowKit 抽取 + 转写上下文 UI)

**PR #35 — VoiceFlowKit 抽取**

- 把 services 层 7 个文件（`AIBuilderClient`、`AIBuilderTranscriptionClient`、`AudioChunkEncoder`、`AudioRecorder`、`RealtimeTranscriptionClient`、`RealtimeWebSocketSender`、`RealtimeTranscriptEvent`/models）从 `src/VoiceFlow/VoiceFlow/Services/` 搬到 `Sources/VoiceFlowKit/Internal/`。
- 新 SPM package 在仓库根：`Package.swift` + `Sources/VoiceFlowKit/` + `Tests/VoiceFlowKitTests/`。
- App 通过本地 SPM dep 引 `../..`（pbxproj 加了 `XCLocalSwiftPackageReference`）。
- 公开 facade：`VoiceFlowClient` / `VoiceFlowSession` / `VoiceFlowMicrophone` / `VoiceFlowConfig` / `VoiceFlowError` / `StreamCaption` / `StreamCaptionStore`。
- 内部 protocol 也保持 public（`RealtimeTranscribing` / `AudioRecording` 等），让 VoiceFlow AppState 无需重构。新 host（OpenCode）应该用 facade，protocol 是兼容层。
- 4 个 BulkProgress regression test（PR #34 修过的 race）从 Xcode test target 搬到 SPM tests target——之前 swift-testing 在 Xcode 不 discover，搬走后 discover 正常。
- 验收：9 Kit tests + 59 unit tests + 11 UI tests + 手动全功能 smoke，0 行为退化。

**PR #36 — 转写上下文 UI**

- Settings 加 "Transcription" 分组，含 prompt + terms 两个字段（UserDefaults 持久化）。
- `VoiceFlowConfig` 加 `prompt` + `terms` 字段。库内部用 `RealtimeSessionContext` 结构传递，覆盖 `beginLiveSession` 和 `transcribeBulkPCM` 两条路径。Wire payload `/v1/audio/realtime/sessions` POST body 包含 `prompt` + `terms` keys（空时不出现）。
- 拿掉 PR #35 临时引入的 `language` 字段——backend 把语言提示当 prompt 拼接，独立 language 字段是冗余。
- `InputCardSurface` ViewModifier 加进 SettingsView，所有输入框（API token、OpenCode 字段、prompt、terms）共用"深底浮起浅色卡片"视觉。详细规则见 `docs/design.md` 的 "Settings 输入控件视觉" 章节。
- 4 个 Swift 6 concurrency warning 全清。Core protocol 标 `Sendable`，mock 标 `@unchecked Sendable`。
- Mock 加 `lastLiveContext` / `lastBulkContext`，新 unit test 验证 prompt/terms 进 wire 完整。
- `createRealtimeSession` 加 OSLog summary（`hasPrompt`/`promptChars`/`termsCount`），便于诊断 wiring 是否通。
- 验收：9 Kit tests + 61 unit tests + 12 UI tests，手动确认 prompt 真的影响转写输出（用"指令 + Example"形态的 prompt）。

**剩余工作**：OpenCode 切到 VoiceFlowKit 已于 PR #3（`grapeot/opencode_ios_client#52`）完成。

### 2026-05-27 (UX 重做：暖琥珀 / 深墨与纸白双模式)

设计方向锁定在 GPT image 生成的候选 B（夜间深墨 + 暖琥珀）与候选 D（日间纸白 + 同色琥珀点缀）。Spec 在 `docs/design.md`。

**新增**

- `DesignTokens.swift`：色板（夜/日双值，`Color(light:dark:)` 自动跟随 colorScheme）、字号、间距、尺寸常量集中。整个 app 不再出现 `Color.blue / .red / .gray.opacity(0.3)` 之类的 ad-hoc 写法。
- `WaveformView`：屏幕唯一视觉锚点。`.idle / .active / .generating` 三种模式，Canvas + TimelineView 驱动，36 根条形 bars。本版用合成动画（不接真实 audio level，AppState 还没暴露），但状态绑定到 `recordingStatus` + `streamConnectionPhase`，颜色按状态切换。
- `CapsuleButton`：替换 `ColoredButtonStyle`。胶囊形 + intrinsic 宽度，三种 role（primary / secondary / ghost），高 56pt，文字 + icon 都自适应——彻底修了之前英文 "Start Recordi…" 被截断的问题。
- `GhostIconButton`：替换历史 chevron / info button。圆形 36pt tap target，18pt SF Symbol，`text.tertiary` 色，disabled 态自然弱化。
- `StatusText`：替换 `RecordingStatusHeaderView`。一行 14pt 状态文字，无色点。状态全靠文字 + 波形颜色承载。

**删除**

- `Views/Components/ColoredButtonStyle.swift`
- `Views/Components/RecordingStatusHeaderView.swift`
- `Views/Components/RecordingTimerView.swift`

**重写**

- `RecordView`：标题 "VoiceFlow" 删除；六块横向 stack 压缩成"计时器 / 状态 / 波形 / 转写 / 主按钮 / ghost 控件行"的纵向单列；Copy 和 Send-to-OpenCode 从底部主按钮区域降级到 more menu；🧠 emoji 删除（OpenCode 改用 `paperplane` SF Symbol）。
- `SettingsView`：保留 Form 结构（V2 再做完整 list 重做），换 token 色板、清除 `RoundedBorderTextFieldStyle` 改成 plain，文案克制化（"Test Connection" → "Test"，"Save Token" → "Save"）。Save / Clear 与 Test 拆成两行避免 SwiftUI Form 同行多 button 的 hit-test 坑（这是第一轮 UI test 失败的直接原因）。
- `MainTabView`：`tint(.accent)`、tab bar 用 `.ultraThinMaterial` 半透明、图标改 outline 版本（`mic` / `gearshape`），选中态由系统填色。

**本地化**

en/zh 两套 `Localizable.strings` 同步更新：`record.start` "Start Recording" → "Record"；`record.status.recording` "Recording..." → "Listening" / "聆听中"；`record.transcript.placeholder` "Your transcription will appear here." → "Speak." / "开始说话。"；`settings.testConnection` → "Test"；`settings.apiToken.save` → "Save"。所有 key 不变。

**UI test 更新**

- 删除 `app.staticTexts["VoiceFlow"]` / `app.buttons["Start Recording"]` 等基于显示文案的断言；改用 `record.startButton` / `record.stopButton` 等 stable accessibilityIdentifier。
- `record.statusIndicator` 不再存在（色点已删），`waitForRecordingState(.ready)` 的对应 fallback 已撤。
- `testEnglishAppShell` 删除对独立 Copy / Send-to-OpenCode button 的断言（它们现在在 more menu 里），改为断言 `record.moreButton` 存在。
- `testMockRecordingFlowShowsTranscriptAndClipboardStatus` 在 Stop 之后先 tap `record.moreButton` 再 tap `record.sendOpenCodeButton`。
- `testChineseAppShell` 删除对顶部 "复制" 按钮的断言，改为通过 identifier 验证 Settings 的 Test 按钮存在。

**测试结果**

- 59 / 59 unit tests passed
- 11 / 11 UI tests passed（full suite，~200s 墙钟）

**截图**

模拟器 iPhone 17 Pro / iOS 26.3.1 抓的中英文 × 日夜共 4 张，存在 `docs/screenshots/redesign_*.png` 并嵌入 `docs/design.md` 的"实施结果"一节。

**Spec 未做项（留给 V2）**

- 真实 audio level → WaveformView：需要在 `AudioRecorder` 加 metering，再把 level 经 AppState 暴露给 view。本 PR 用合成动画做"在场感"。
- Settings 重做成自定义 list（而非 Form）：风险高、改动大，本 PR 只动色板、字体、文案。
- 自定义 tab bar 或"无 tab + 右上 gear"：本 PR 保留系统 TabView，只做视觉融入（`.tint` + material）。
- 转写区改 `New York` 衬线字体：先用 SF Pro Text，观察后再升级。

### 2026-05-27 (代码审查与脚本去重)

- 审查记录：`docs/code_review_2026-05-27.md`
- `voiceflow_run_ui_suite` 合并三个 `test_ui_*.sh` 的重复逻辑
- `launchVoiceFlowApp` launch 后等待 `record.startButton`（降低冷启动 flake）
- `AppState` init 与 `resetForUITest` 共用 `applyUITestLaunchArgumentSeeds()`

### 2026-05-27 (UI 测试分层与修复)

**问题（优化前，`./scripts/test_all.sh`）**：13 条 UI（含 perf + Launch 截图），5 条失败；墙钟 ~382s。失败原因包括：`record.statusIndicator` 在 XCUITest 不可见、语言切换后未切回 Record tab、Stop 后 `transcribing` 中间态导致误判、OpenCode 文本框 append 而非替换。

**措施（Phases A–F，按当前代码落地）**

| Phase | 内容 |
|-------|------|
| A | `test_ui_smoke.sh` / `test_ui_full.sh` / `test_ui_perf.sh` / `test_ui.sh`；`test_all.sh` = unit + ui_full |
| B | `AppState.resetForUITest()` + Settings `uitest.resetState`（共享 app 暂缓，用例仍 per-launch 保证隔离） |
| C | 长文本粘贴辅助保留于 support；短 token/密码用 `typeText` |
| D | `VoiceFlowUITestsPerformance` 独立；perf 不进 smoke/full |
| E | 修复上述失败用例；`RecordingStatusHeaderView` 补 `accessibilityElement()` |
| F | OpenCode UI 收窄为密码路径；流式录音 UX 由 `testMockStreamingRecordingUpdatesTranscript` 覆盖 |

**耗时对比（同机 iPhone 17 Pro pinned，2026-05-27）**

| 命令 | 结果 | 墙钟 / 备注 |
|------|------|-------------|
| 优化前 `test_all` | 5 failed / 13 UI | **~382s** |
| `test_unit.sh` | 59 passed | **~3.6s** |
| `test_ui_smoke.sh` | 3 passed | **~50s** |
| `test_ui_full.sh` | 11 passed | **~208s**（套件内 ~196s） |
| `test_ui_perf.sh` | 2 passed | **~30s** |
| `test_all.sh`（现） | unit + full | **~212s** |

Agent 默认仍只跑 `test_unit.sh`；发版前 `test_all.sh` 或 `test_ui_full.sh`。

### 2026-05-27 (recovery UX copy audit)

- **i18n (en/zh)**: align stream recovery captions with silent auto-recover behavior — `record.status.reconnecting` uses "Auto-recovering" (en); `record.status.reconnected` → "Stream restored" / "流已恢复"; `record.error.streamDisconnected` drops outdated "tap Stop to finish" choice framing during recording.

### 2026-05-27 (Swift 6 AudioRecorder warnings)

- **Isolation**: `FinalizeTranscriptAccumulator` → `nonisolated struct` (Sendable value state inside `RealtimeLiveSessionHandle` actor); MainActor reserved for AppState UI only.
- **Fix**: `deliverLiveSessionEvent` marked `nonisolated`; live session handle wired via `LiveSessionHandleBox` to avoid captured-var warnings in `@Sendable` closures.
- **Fix**: `MockLiveSession` actor replaced with `nonisolated MockLiveSessionProxy` struct forwarding to `MockRealtimeTranscriptionClient` actor (invalid `nonisolated` actor init removed).
- **Fix**: `makeFinalizePartialHandler()` uses `Task { @MainActor [weak self] in guard let self ... }`.
- **Build**: `SWIFT_STRICT_CONCURRENCY = complete` on VoiceFlow + VoiceFlowTests targets; 59 unit tests pass.

### 2026-05-27 (structured compare + MainActor + append merge)

- **Comparison doc** (table above): truncation = replace-on-`isNewResponse` vs OpenCode append; main-thread bugs = finalize partial callback off MainActor.
- **Fix**: `FinalizeTranscriptAccumulator` — append deltas, prefer longer partial vs `transcript_completed` snapshot (OpenCode-style).
- **Fix**: `makeFinalizePartialHandler()` — all finalize `@Published` updates via `Task { @MainActor }`; bulk partial callback already MainActor.
- **Fix**: `completeStopTranscriptionSuccess/Failure` synchronous on `@MainActor` AppState (no spurious `async`).

### 2026-05-27 (finalize race + double alert)

- **Double alert root cause**: stream finalize failure called `presentRecordError`, then bulk fallback also failed → second alert; socket teardown errors during `.transcribing` also triggered alerts before transcript landed.
- **Transcript-after-alert race**: finalize partial callback used async `Task { @MainActor }` while success check read `self.transcript` immediately → false `tooShort` + bulk fallback while stream text still in flight.
- **Fix**: unified stop state machine (`transcription_finalize_*` logs), `finalize` returns `String`, suppress stream errors during teardown/transcribing, single `presentRecordError` only after stream+bulk exhausted, `TranscriptEpochMerger` in finalize for recover retries.
- New diagnostics: `transcription_finalize_started/stream_done/stream_failed`, `transcription_stream_error_ignored`, `transcription_stop_failed`.

### 2026-05-26 (disconnect stop + finalize regression)

- **Root cause (short recording failure)**: `waitForFinalizeResult` used `TaskGroup.next()` racing `sendCommit` against the idle continuation — commit returned immediately, group cancelled the waiter, finalize exited before transcript events arrived → `tooShort`.
- **Fix**: start continuation wait + timeout tasks first, then `await sendCommit()`, then `await group.next()` so finalize blocks until `session_stopped`/transcript.
- **Stop-after-disconnect**: align with OpenCode — `commit` only when `enqueuedAudioBytes >= 100ms`; defer `stop` until `transcript_completed`; recover + replay if session bytes lag cache; bulk fallback from `last-recording.wav` on stream failure/tooShort.
- **Swift 6**: replace `BulkTranscriptionProgress`/`MockRealtimeTranscriptionClient` `NSLock` with actor isolation; live test `EventCollector` → actor.
- **VAD off for live stream** (align OpenCode): session create + `start` use `vad: false`; client owns commit on stop, avoids server-side empty-buffer VAD commits.
- **UX captions** (en/zh): `record.status.reconnecting`, new `record.status.reconnected`, updated `record.error.streamDisconnected`; silently ignore recoverable `buffer too small` during recording.

### 2026-05-26 (WebSocket failure recovery)

- 对齐 OpenCode 静默恢复：录音中 transient disconnect 不弹 modal；caption `record.status.reconnecting` / `record.error.streamDisconnected`
- `TranscriptEpochMerger`：`transcriptSnapshot` + `streamEpoch`，recover 后 `isNewResponse` 不 wipe 断线前文本
- Start 顺序：mic + cache 先启动，WebSocket deferred attach；recover 指数退避重试（最多 5 次）
- Stop/finalize 等待 recover；finalize 失败保留 partial（ready + caption，无 modal）
- 单元测试 51 项通过（+5 recovery/epoch tests）；live tests 仍 opt-in skip

### 2026-05-26 (Swift 6 + ticket WebSocket fix)

- 实时转写改 ticket 流程：POST `/v1/audio/realtime/sessions` → `wss://.../ws?ticket=`（修复 Bearer 直连 WS 的 -1011）
- 协议：`start` / PCM16 24kHz / `commit` / `stop`；事件 `session_ready`、`transcript_delta`、`transcript_completed`、`session_stopped`
- `RealtimeTranscriptionConfig` sample rate 48k → 24k；单元测试 48 项通过
- Swift 6 strict concurrency：WAV header nonisolated helpers、`RealtimeConnectionPhase` 手写 `==`、`BulkTranscriptionProgress` 锁、mock `nonisolated(unsafe)`；`SWIFT_STRICT_CONCURRENCY=complete` build 通过

### 2026-05-26 (live WebSocket integration tests)

- 新增 opt-in live 集成测试 `LiveWebSocketIntegrationTests`（真实 ticket WebSocket，对齐 Swift 6 / -1011 fix）
- `scripts/test_live_integration.sh`：`TEST_RUNNER_*` + `.voiceflow/live-ws-opt-in`；默认 unit 脚本 skip 该 suite
- live 验证（2026-05-26）：session create 200，`session_ready` + heartbeat ~0.9s；静音 PCM + commit/stop ~0.7s
- `.env.example` 补充 token 变量说明与安全提示；`.env` 仍 gitignore

### 2026-05-26 (layout)

- Record 页去掉 GeometryReader 百分比高度（原先四段合计 100%，再加 spacing/padding 导致 Copy / OpenCode 按钮溢出 tab bar）；改为 flex 布局，transcript 区占剩余空间并 `.clipped()`
- Record tab 包一层 `NavigationStack`，与 Settings 一致，避免 safe area 处理不对称
- 录音计时器 top padding 16pt → 8pt；按钮区 bottom padding 20pt → 8pt

### 2026-05-26

- 创建 VoiceFlow 公开仓库与文档骨架（PRD / RFC / test / AGENTS）
- 建立 Record / Settings 双 tab 与中英本地化
- 接入 Xcode 工程、app icon 与 visionOS 资产
- AI Builder token 存 Keychain，支持连接测试
- 录音到转写主路径：48 kHz WAV 上传、自动复制、最近 5 条历史
- 可选 OpenCode 发送（session + prompt_async，Basic Auth）
- OpenCode URL 校验：HTTPS 必须、localhost 与 Tailscale `*.ts.net` 允许 HTTP
- OpenCode 连接测试通过后才启用发送按钮
- Record / Settings GUI 对齐参考实现
- 录音诊断 OSLog 与单元测试（不含 token / 转写正文）
- Settings 语言偏好：System / English / 简体中文
- Record 页 VoiceFlow 标题 + 状态指示灯；录音错误改 alert
- 修复部分设备 AVAudioSession paramErr 导致录音启动失败
- 历史 chevron 双向导航；三点菜单保存/重发录音
- 持久化 last-recording.wav；保存到 Documents（UIFileSharingEnabled）
- Settings OpenCode 清除仅删密码；连接失败显示 detail；点击空白收起键盘
- deep link `voiceflow://record` 启动录音
- privacy review 通过；发布到 GitHub `grapeot/voiceflow`
- Info.plist ATS 为 `ts.net` 加例外，修复 OpenCode HTTP `-1022`
- 保存录音后弹窗提示 Files 路径（On My iPhone → VoiceFlow）
- 录音计时 MM:SS；Start/Stop 按钮宽 120pt
- 转写框右下角显示字符数
- V1 实时流式转写设计写入 PRD / RFC（WebSocket、Stop finalize、增量 text）
- 新增 `test_unit.sh` / `test_all.sh` 与 Simulator pinning
- 单元测试 37 项；UI tests 在 `src/VoiceFlow/VoiceFlowUITests/`
- 删除脚手架占位：根目录 `tests/`、各目录 `.gitkeep`；文档标明测试在 Xcode target

### 2026-05-26（V1 实时流式转写）

- 实现 WebSocket 实时转写 + 断线恢复（disk cache replay，对齐 OpenCode iOS `RealtimeSpeechStreamer` 模式）
- 新增 `RealtimeTranscriptionClient`、`AudioChunkEncoder`、`AudioChunkCache`、`RealtimeWebSocketSender`
- `AudioRecorder` 改为 AVAudioEngine 流式 PCM；Stop 仍写 WAV 供保存/重发
- `AppState` 集成 live session、heartbeat、scene phase、stream 状态灯与 throttle 剪贴板
- 重发录音改 bulk WebSocket（`transcribeBulkPCM`）
- 单元测试 46 项（+8 RealtimeTranscriptionTests）；UI spec `testMockStreamingRecordingUpdatesTranscript` 已添加未执行

## Lessons Learned

- 对外文档只写 VoiceFlow 产品状态，不写内部实现来源
- OpenCode 必须可选，不能阻塞语音输入主路径
- Xcode synchronized groups：新 Swift 文件放进 `VoiceFlow/` 即进 target；以 `xcodebuild` 为准，LSP 可能看不到 test target
- 运行时语言切换要用显式 `.lproj` bundle，不能只靠 SwiftUI `\.locale`
- model 存 localization key，不存已翻译字符串
- `AVAudioSession.setPreferred*` 是 preference，失败不应阻断录音
- Tailscale HTTP 需应用层校验 + Info.plist ATS 例外两层都做
- 保存到 Documents 需 `UIFileSharingEnabled`，否则 Files app 不可见
- sandbox file URL 不要直接给 `UIActivityViewController`（真机 `-10814`）
- iOS 无法 deep link 到 app Documents 目录，只能文字指引用户去 Files
- 测试代码在 `src/VoiceFlow/VoiceFlowTests/`，不是根目录 `tests/`
- 共享 HTTP mock 的 Swift Testing suite 需 `@Suite(.serialized)`
- 日常只跑 `./scripts/test_unit.sh`；UI tests 发版前或用户明确要求再跑

## Pixelate 视觉升级
- 引入 Silkscreen 像素字（OFL，`Resources/Fonts/`），经 `URLScheme.plist` 的 `UIAppFonts` 注册——注意本项目 `GENERATE_INFOPLIST_FILE=YES` + `INFOPLIST_FILE=URLScheme.plist`（部分 plist 合并），字体要加进这个 plist 的 `UIAppFonts`，不是 build settings 的 `INFOPLIST_KEY_UIAppFonts`。
- 混合字体：像素字只给计时器/英文状态/英文按钮；正文+中文走系统字（`String.containsCJK` 路由）。
- `WaveformView` 15 个像素方块（双向对称、中线留缝）；`CapsuleButton` 像素阶梯角 + 纯文字录音按钮；`PixelTabIcons` 7×7 像素 mic/gear（与 Android 同图案）。
- app icon / logo 换成像素语音气泡+波形。
- 详见 `docs/design.md` 的 "Pixelate 升级" 章节。两端（iOS/Android）严格对齐。
