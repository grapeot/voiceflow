# VoiceFlow 设计 Spec — 暖琥珀 / 深墨与纸白双模式

本文件是 VoiceFlow UX 重做的实施 spec，不是评审记录。它取代了之前的"诊断 + 多方向探索"草稿，专注一件事：把视觉方向锁定在"夜间深墨 + 暖琥珀"与"日间纸白 + 同色琥珀点缀"这一对设计语言上，并把它拆成可以直接照着改 SwiftUI 代码的规格。

视觉灵感来自之前生成的候选 B（夜间）和候选 D（日间），两者共享同一套设计原则，只是底色和文字色互换。

## 设计原则（适用于双模式）

1. **唯一视觉锚点是波形**。屏幕只有一个真正的"主角"——一段实时音量波形。所有其他元素（状态文字、转写、按钮）围绕它布置，且权重明显低于它。
2. **单一识别色：暖琥珀 `#F0A868`**。这是整个 app 唯一允许出现的色相。所有"次要信息"（次级文字、分隔线、占位符）一律走灰阶。SwiftUI 默认的 `.blue / .red / .green / .purple` 全部不用。
3. **无边框、无卡片、无填色背景块**。Transcript 不要 `RoundedRectangle.stroke`，按钮可以有底但不要有外框，分组靠间距而非容器。
4. **字号建立层级，颜色不建立层级**。同一种文字色（主白 / 主墨）下用字号差异区分主次，不靠灰度高低。次级灰只用于真正次级的信息（占位符、状态注释）。
5. **极慢、极轻的动效**。所有状态切换走 ease-in-out 250-350ms、opacity crossfade 优先于 scale/position。不要 spring，不要 bouncing。
6. **文案克制**。"Start Recording" → "Record"；"Test Connection" → "Test"；占位文字"Your transcription will appear here." → "Speak."（或干脆无 placeholder，留白即可）。
7. **可选功能不占主屏权重**。OpenCode 从底部主 CTA 降级到 transcript 区右上角的 ghost button 或 menu 入口。Copy 也降级——主屏不再有显眼的 Copy 按钮，复制走自动 + 转写区上方的小 ghost button。

## 双模式色板

色板是这次重做的核心决策。两套模式共用一组 token，只换语义映射。

### 夜间模式（候选 B 派生）

| Token | Hex | 用途 |
|---|---|---|
| `bg.primary` | `#0A0A0B` | 主背景（接近纯黑、极轻微暖偏移） |
| `bg.secondary` | `#141416` | 次级背景（settings list 行 hover、modal） |
| `text.primary` | `#F4F4F5` | 主文字、转写正文 |
| `text.secondary` | `#A1A1AA` | 次级文字（状态文字、计时器副标） |
| `text.tertiary` | `#52525B` | placeholder、disabled |
| `divider` | `#27272A` | 极细分隔线（Settings 行间） |
| `accent` | `#F0A868` | 唯一识别色：录音中波形、CTA 文字、可点按 link |
| `accent.muted` | `#F0A86833` | accent 的 20% alpha 版本，用于轻提示 |

### 日间模式（候选 D 派生）

| Token | Hex | 用途 |
|---|---|---|
| `bg.primary` | `#FAFAF7` | 主背景（带极轻微暖偏移的纸白） |
| `bg.secondary` | `#F2F2EE` | 次级背景 |
| `text.primary` | `#1A1A1A` | 主文字、转写正文（深墨而非纯黑） |
| `text.secondary` | `#71717A` | 次级文字 |
| `text.tertiary` | `#A1A1AA` | placeholder、disabled |
| `divider` | `#E4E4E1` | 极细分隔线 |
| `accent` | `#F0A868` | 同夜间，色相不变 |
| `accent.muted` | `#F0A86833` | 同夜间 |

实现上用一个 `enum DesignTokens` 暴露语义颜色（`Color.bgPrimary` 等），内部用 `Color(light:dark:)` 双值定义，自动跟随系统 colorScheme。整个 app 不再出现 `Color.blue / .red / .gray.opacity(0.3)` 这类 ad-hoc 写法。

### 录音状态的颜色语义

当前实现用蓝/绿/橙/红圆点表达六种状态，违反"单一识别色"原则。新方案：

| 状态 | 表达方式 |
|---|---|
| idle / ready | 波形为静态平直细线，主文字 `text.primary` |
| recording（连接好） | 波形脉动，颜色 `accent`，状态文字"Listening" / "聆听中" |
| recording（重连中） | 波形脉动颜色 `text.secondary`（灰），状态文字"Reconnecting" |
| recording（断开） | 波形脉动颜色 `text.tertiary`（更灰），状态文字"Stream disconnected" |
| transcribing | 波形收拢为 indeterminate 细线动画，颜色 `accent` |
| error | 状态文字 `accent`（不用红），用文字承担警示，不用色彩 |

不再出现绿色、橙色、红色色点。所有状态变化通过：(a) 波形形态；(b) 状态文字；(c) 偶尔的 accent 出现/消失 来表达。**整屏在任何时刻最多出现一处 accent 色**。

## 字体

- 系统字体保持 SF，但显式选择 design 变体。
- 计时器："00:42" — SF Pro Display Thin 56pt。这是 hero 字号，是除波形外的第二大视觉锚点。
- 状态文字（"Listening" / "Reconnecting" / "Speak."）— SF Pro Text Regular 14pt，`text.secondary`。
- Transcript 正文 — SF Pro Text Regular 17pt，行距 1.4，颜色 `text.primary`。如果想再贵一点，可以选 New York Medium 17pt 作为正文字体，给"出来的文字"以书面感。这个换字体的尝试放在第二步（默认先用 SF Pro Text，观察后再升级）。
- 按钮文字（仅 CTA 上） — SF Pro Text Medium 15pt。

## 屏幕布局

### Record 屏（夜间）

```
   ┌─────────────────────────────┐
   │                             │
   │          00:42              │  ← 56pt Display Thin, text.primary
   │       Listening             │  ← 14pt Regular, text.secondary
   │                             │
   │   ∼∼∼╱╲╱╲╲╱╲╱╲∼∼∼∼∼         │  ← 实时波形，高度 80pt，accent 色
   │                             │      （静态时是细水平线，accent.muted）
   │                             │
   │  Whatever the user said,    │  ← Transcript：17pt SF Pro Text
   │  rendered as plain text     │      text.primary，行距 1.4
   │  on the background — no     │      左右内边距 32pt，无任何边框
   │  border, no input field.    │      上下与波形距离 48pt
   │                             │
   │                             │
   │                             │
   │         ┌─ Record ─┐        │  ← 主 CTA：胶囊按钮，宽 ~70% 屏宽
   │         │          │        │      高 56pt，accent 填色 + 黑色文字
   │         └──────────┘        │      Stop 时换 text.primary 描边版本
   │                             │
   │   < · · · ⋯ ⋯ ⋯ · · · >    │  ← 历史导航 + more menu，全部 ghost
   │                             │      icon，18pt SF Symbol，text.tertiary
   └─────────────────────────────┘
                                       底部系统 TabView：透明背景 + accent
```

### Record 屏（日间）

完全相同的布局，只是 `bg.primary` 变成纸白、`text.primary` 变成深墨。`accent` 不变。

### Settings 屏

抛弃 SwiftUI `Form`。改成一组 `List` 风格的行，但去掉 inset grouped 容器，只保留 1pt `divider` 线。

```
   ┌─────────────────────────────┐
   │  Settings                   │  ← 28pt SF Pro Display Medium
   │                             │
   │  ─────────────────────────  │
   │  AI Builder                 │  ← 17pt Medium, text.primary
   │  Connected · Test           │  ← 13pt Regular, text.secondary
   │  ─────────────────────────  │     "Connected" 是状态、"Test" 是
   │  OpenCode                   │     可点击的 inline ghost link
   │  Not configured             │
   │  ─────────────────────────  │
   │  Language                   │
   │  English (System)           │
   │  ─────────────────────────  │
   └─────────────────────────────┘
```

每一行点击进二级页面输入 token / password / 切语言。当前的"所有输入框一次全展开"是工程视角的产物——产品视角下，token 已经保存好的用户不应该每次进 Settings 都看见一个 secure field。

**实施分两阶段**：第一阶段保留现有 Form 结构（避免一次性改太多），只换色板、字体、去掉 `RoundedRectangle.stroke` 边框，让 Settings 看起来克制；第二阶段（V2）再把 Form 重写成自定义 list。这次 PR 做第一阶段。

### Settings 输入控件视觉

第一轮"全部走 SwiftUI `.textFieldStyle(.plain)`、无边框、无背景色"的尝试在实测中失败——用户反馈"我都不知道那个玩意能点、能输入"。原因是去掉 visual affordance 之后，输入框跟它周围的 label、说明文字看起来没区别，没人会去 tap 一个看上去是纯静态文字的区域。design.md 之前的"无边框、靠间距和字号建立层级"原则在 Record 屏那种**大留白**场景下成立，但在 Settings form 这种**信息密集**场景下需要补救。

修正：Settings 输入控件用 **"填色卡片" 形态**——SwiftUI Form 的 `Section` 用 `bg.secondary` 作 `listRowBackground`，每个输入框在它上面叠一个 `bg.primary` 填色的 rounded rectangle（圆角 10pt）作为输入区域。结果是输入框看起来像一张**漂浮在 section 上的小卡片**，明确告诉用户"这里可以点、可以输入"。无边框原则保留——是 fill 而不是 stroke。

```
   ┌─────────────────────────────┐  ← section listRowBackground = bg.secondary
   │                             │
   │  Context prompt             │  ← label，13pt captionSub, text.secondary
   │  ┌─────────────────────────┐│  ← 输入卡片：bg.primary 填色，
   │  │ Free-form text the      ││     圆角 10，水平 padding 16，
   │  │ model sees before…      ││     垂直 padding 10。placeholder 用
   │  └─────────────────────────┘│     text.tertiary，输入文字用 text.primary。
   │                             │
   │  Terms                      │
   │  ┌─────────────────────────┐│
   │  │ Comma-separated terms…  ││
   │  └─────────────────────────┘│
   │                             │
   └─────────────────────────────┘
```

视觉对比的层级：

- **section listRowBackground**（`bg.secondary`）—— 比 view background 略亮的次级层
- **输入卡片**（`bg.primary`）—— 跟 view 主色一致、视觉上凹陷感
- **文字层级**：label = `text.secondary` 13pt，输入内容 = `text.primary` 17pt，placeholder = `text.tertiary` 17pt

这个 pattern 在 dark mode 下读为"input 区域是一个挖出来的凹槽"，是 iOS 17+ 系统 Settings 里 Game Center、家庭等使用 grouped sections 时的同款手法。Light mode 下视觉对比天然减弱（两个浅色叠加），但因为 `bg.primary` 是纸白、`bg.secondary` 是略灰的纸白，仍然能看出"有一块小卡片在那"。

适用范围：所有 multi-line 输入（Settings 的 prompt / terms）、所有 single-line 输入（token / password / OpenCode 服务器地址）都走同一套。Picker、Toggle、Button 不用这个 pattern——它们已经有自己的 affordance。

### Settings · Local 模型下载

选中 `Local · Qwen3-ASR 0.6B` 后，picker 下方出现一块克制的状态区，不另开二级页：

- 未下载 / 失败：一条琥珀 `borderless` 文字按钮（「下载模型权重」/「重试下载」），失败时附一行 tertiary 说明。iOS 17 设备按钮禁用，改显示「需要 iOS 18」。
- 下载中：一行 caption + 等宽百分比，下面一条琥珀色 `ProgressView`。百分比用 monospaced caption，避免数字跳动挤版。
- 就绪：一行 secondary caption「模型已就绪，可完全离线转写」。
- 底部始终保留一行 tertiary hint（约 0.7 GB、一次性下载）。

这块 UI 走 caption / secondary / tertiary 层级，按钮用 `accent`，进度条 `.tint(accent)`。不套输入卡片——下载不是文本输入。visionOS 不展示 Local 档，因此也不会出现这块区域。

这套规则是 **PR 2 阶段（2026-05-28）** 加进来的修正，对应 `SettingsView.swift` 里的 `inputField(label:placeholder:text:...)` helper。后续 V2 完整重做 Settings 时，这个 input card 视觉应该保留——它是 Settings 区域的稳定视觉语言。

## 组件级规格

### `WaveformView`（新组件）

```swift
struct WaveformView: View {
    var level: Double      // 0.0–1.0, 实时音量
    var color: Color       // .accent / .secondary / .tertiary 依状态切换
    var isIdle: Bool       // true 时显示静态细线

    // 高度固定 80pt，宽度撑满 — 不带边框
}
```

实现上用 30-40 根细 bar 横向排列，每根高度由 `level` + 随机噪声生成。idle 时所有 bar 高度归零变成 1pt 细线，opacity 0.4。

### `CapsuleButton`（替代 `ColoredButtonStyle`）

```swift
struct CapsuleButton: View {
    let title: String
    let role: Role         // .primary / .secondary / .destructive
    let action: () -> Void

    // 高 56pt，圆角 = 高度 / 2（完全胶囊形）
    // primary: accent 填色 + 黑色文字
    // secondary: 透明底 + 1pt accent 描边 + accent 文字
    // destructive: 透明底 + 1pt text.tertiary 描边 + text.secondary 文字
    // 宽度跟随 intrinsic content size + 横向 padding 32pt
    // 不再硬编码 fixedWidth / fixedHeight
}
```

去掉 `fixedHeight: 60, fixedWidth: 120` 这套硬编码。intrinsic size + min/max width 让中英文都自适应。这直接修了之前英文"Start Recordi…"被截断的问题。

### `GhostIconButton`（新组件，替代当前 chevron / menu / info button）

```swift
struct GhostIconButton: View {
    let systemName: String
    let action: () -> Void

    // 圆形 36pt tap target，内部 18pt SF Symbol
    // 颜色 text.tertiary，disabled 时降到 12% opacity
    // 无背景填色，无边框
}
```

### `StatusText`（新组件，替代 `RecordingStatusHeaderView`）

```swift
struct StatusText: View {
    let key: LocalizedStringKey   // "Listening" / "Reconnecting" / "Speak." 等
    let role: Role                // .neutral / .accent / .muted

    // 14pt Regular，居中
    // neutral → text.secondary
    // accent → accent
    // muted → text.tertiary
}
```

不再有色点。状态完全靠文字 + 波形颜色承载。

### Transcript 区

去掉 `RoundedRectangle stroke 0.3`。`TextEditor` 改成无背景、无边框，外面套 `ScrollView`，左右内边距 32pt，顶部与波形距离 48pt。空状态文案从 "Your transcription will appear here." 改成 "Speak."（极简），日间夜间都用 `text.tertiary` 色。

字符计数 "0 characters" 右下角小标 — **删掉**。这是工程师 debug 时加的，产品上没有意义。

### 实时转写体验：录音静默 + Stop 后打字机

转写区的"什么时候出字、怎么出字"是一个有意的设计决策，不是实现副作用，这里记录清楚。

**录音过程中转写区保持静默。** 音频是边录边实时发到远端的，但 app 明确不让远端在录音期间输出转写结果。原因是质量权衡：实时输出时远端每次只能看到非常零散的语音片段，缺少后文语境，语音识别质量明显下降。与其让用户看着一段会反复跳变、回头还要被修正的低质量文字，不如在录音期间让转写区留白（或保留用户已有草稿），把识别质量留到 Stop 之后一次性拿满。

**Stop 之后才让远端开始输出。** 用户点 Stop 时，app 发一个明确的 finalize 指令（flush 剩余音频 + `commit` + `stop`），远端这时才基于完整音频开始回 transcript delta。Stop 到首个可见文本的目标是亚秒级。

**输出阶段是真打字机，不是假打字机。** 远端来一个 delta 就显示一个 delta，文字逐段长出来。这里要明确区分两种实现：不是在后台静默 accumulate 完所有 delta、等拿到完整文本再一把替换显示（那是"假打字机"，用户只会看到一次性闪现）；而是每个 delta 一到就 append 到转写区、立刻渲染出来。前者只是把等待藏起来，后者才有"文字正在被听写出来"的实时感。

**实现要点（iOS 当前已是正确状态）。** 录音期的静默由 VoiceFlowKit 里 `shouldNotifyUI` 对 `textDelta` 返回 `false` 保证——录音时根本不把 delta 抛给 UI。Stop 之后，finalize callback 是 transcript 的**唯一写入源**：每个 delta 回调一次，写进 `FinalizeTranscriptAccumulator.resolvedText`，app 层 `applyStreamedTranscript` 做 append-only 追加。逐 delta 的打字机观感靠两点维持：actor 串行保证 delta 按序到达不乱序，`@Published` 不做 conflate 保证每次 append 都触发一次 SwiftUI 渲染、不被合帧吞掉。任何"等 accumulate 完再发一次大更新"的改动都会破坏这个效果，改这条路径时要留意。

这套"录音静默 + 单一写入源"机制也正是之前修 finalize 双写闪烁 bug 的同一套东西：把 `shouldNotifyUI` 改成 `return false` 消除了录音期那个多余的 writer，让 finalize callback 成为唯一写入源，闪烁随之消失。详见 `docs/working.md` 对应 changelog。

## 按钮和入口的重新分布

### Record 屏当前底部"Copy + Send to OpenCode + info"三件套 → 全部移走

- **Copy 按钮**：移除。复制本来就是录音完成自动执行的（`autoCopy`），底部不需要再放显眼按钮。如果用户想手动重新复制，放在 transcript 区上方一个 ghost 图标按钮（小 `doc.on.doc` SF Symbol，无文字）。
- **Send to OpenCode 按钮**：从主屏底部移到 more menu（三点菜单）里。OpenCode 是可选功能，不应该在主屏占用黄金区域。Menu 里的项目变成：Copy（再次手动复制）、Save Recording、Resend Recording、Send to OpenCode。
- **🧠 emoji**：移除。SF Symbol 用 `paperplane`（普通发送）或 `terminal`（OpenCode 是 dev 工具）替代。
- **info `i` 按钮**：移除。OpenCode 的解释挪到 Settings 的 OpenCode 行下方的副标。

### Record 屏主控件区

从"chevron + 主按钮 + menu + chevron"四件横向排布，改成两层：
- 上层：主胶囊按钮（"Record" / "Stop"）居中
- 下层：左右各一个 chevron + 中间一个 `ellipsis.circle` more menu，三个 ghost 图标，等距分布

主按钮和 ghost 控件不再竞争同一行视觉权重。

## TabView 的处理

**这次不做自定义 tab bar**。理由前面 audit 时已经写过：肌肉记忆、a11y、复杂度。但要做这两件事让系统 TabView 弱化存在感：

1. `.tint(.accent)` 把选中态从系统蓝换成琥珀；
2. `.toolbarBackground(.ultraThinMaterial, for: .tabBar)` 在 iOS 17+ 让 tab bar 半透明融入背景；
3. 图标改用 outline 版本（`mic` 而非 `mic.fill`，`gearshape` 而非 `gearshape.fill`），选中态才填色。

如果后续要做"无 tab + 右上 gear"的更激进版本，再单独一次 PR。

## 双语版式

所有按钮、状态文字、Settings 行全部走 intrinsic content size。验收标准：英文最长文案（"Reconnecting" / "Test Connection" / "Start Recording"）和中文最长文案（"测试连接" / "开始录音" / "正在重连"）在同一组件下都不截断、不挤压、不换行（除非该组件本来就允许 wrap）。

`ColoredButtonStyle` 当前的 `fixedHeight: 60, fixedWidth: 120` 硬编码是英文截断的直接原因，必须撤掉。

## 动效

- 录音状态切换：250ms ease-in-out crossfade，无 scale
- 波形音量更新：60Hz，无 explicit animation（已经是连续值，硬上 animation 会拖延滞后感）
- 按钮按下：opacity 0.85，duration 100ms ease-out（按下反馈快，松开缓和）
- 转写文字流式追加：Stop 之后逐 delta append，每个 delta 到达即渲染，不做整段 fade-in、不静默 accumulate 完再一把显示（理由见下文"实时转写体验：录音静默 + Stop 后打字机"）。单个 delta 的 append 本身无动画，避免文字跳动

## 落地步骤

1. 新建 `DesignTokens.swift`（`Color` extension + 字号常量），把所有颜色 / 字号 / 间距集中。
2. 新建 `Views/Components/WaveformView.swift`、`CapsuleButton.swift`、`GhostIconButton.swift`、`StatusText.swift`。
3. 删除 `ColoredButtonStyle.swift`、`RecordingStatusHeaderView.swift`、`RecordingTimerView.swift`（其内容并入新结构）。
4. 重写 `RecordView`：去掉标题、去 emoji、去边框、按上面 ASCII 布局重组。
5. 改 `SettingsView`：保留 Form 结构（第一阶段），只换色板、字体、去掉容器边框、文案克制化（"Test Connection" → "Test"）。
6. 改 `MainTabView`：tint + material + outline 图标。
7. 改 UI test：保留所有 accessibilityIdentifier，修文案匹配（"Start Recording" → "Record"），加 `record.waveform`、`record.statusText` 新 identifier。
8. 重新生成中英双语截图（夜间 + 日间共 4 张），更新 `docs/screenshots/`。
9. `docs/working.md` 加一条变更记录。
10. 开 PR。

## UI Test 影响清单

下列 UI test 断言需要更新（不删，是改）：

- `app.staticTexts["VoiceFlow"]` → 删除该断言（标题不再显示）
- `app.buttons["Start Recording"]` → `app.buttons["Record"]`（按钮文案改）
- `app.buttons["Stop"]` 保持
- `app.buttons["Copy"]` → 改为查找 `record.copyButton` identifier（主屏不再有显眼 Copy）
- `app.buttons["Send to OpenCode"]` → 改为通过 more menu 触发
- `app.staticTexts["Copied to clipboard."]` 保持（caption 文案不变）
- `record.statusIndicator` 不再存在 → 改用 `record.statusText` 取值断言
- `record.statusTitle`("VoiceFlow") 不再存在 → 删
- `RecordingStatusHeaderView` 的 accessibility tree → 由 `StatusText` 接管，对应 identifier 改为 `record.statusText`

所有以 `record.*Button` / `settings.*` 结尾的 accessibilityIdentifier 保持不变。这是这次 redesign 的"接口契约"——视觉可以全换，identifier 不能动，UI test 才能继续指导回归。

## 参考视觉

设计语言锚定在 GPT image 生成的两张 mood board：

夜间（候选 B 派生）：
![Dark mode reference](screenshots/concept_b_amber.png)

日间（候选 D 派生）：
![Light mode reference](screenshots/concept_d_light.png)

这两张定义了色温、留白节奏、字体气质；按钮位置、波形形态、文案细节按上面的 spec 走。

## 实施结果

代码改完后从模拟器（iPhone 17 Pro / iOS 26.3.1）抓的四张实拍——中英文 × 日夜两模式：

| | 英文 | 简体中文 |
|---|---|---|
| 夜间 | ![Dark / English](screenshots/redesign_dark_en.png) | ![Dark / Chinese](screenshots/redesign_dark_zh.png) |
| 日间 | ![Light / English](screenshots/redesign_light_en.png) | ![Light / Chinese](screenshots/redesign_light_zh.png) |

对照 spec 验收：

- 深墨 / 纸白双模式色板都落地，琥珀作为唯一识别色出现在主按钮、tab 选中态、其他位置一律灰阶。
- 56pt thin "00:00" + 14pt "Ready / 就绪" 状态文字组成 hero 区域。
- 波形 idle 态为水平虚线（accent.muted），录音时切到 active 模式实时呼吸（这次截图是 idle，所以看到的是虚线）。
- 主按钮胶囊形、intrinsic 宽度，中英文都不截断。
- Placeholder "Speak." / "开始说话。" 居中，与上方计时器、波形和下方按钮共享同一中轴。
- 标题 "VoiceFlow" 已删除，色点已删除，Copy/Send-to-OpenCode 已收进 more menu。
- Tab bar 选中态琥珀色，背景 `.ultraThinMaterial`，图标用 outline 版本（`mic` / `gearshape`，选中态由系统填色）。

之前的初版会把"Speak." placeholder 贴左屏边，是因为 SwiftUI `TextEditor` 内部 inset 与外层 padding 没对齐。最终方案是 placeholder 与 TextEditor 共用 ZStack 但分别布局，placeholder 居中、TextEditor 仍按左对齐排版——这样空状态视觉居中，有内容后自然走阅读流。

---

## Pixelate 升级（像素即纪律）

在上面"暖琥珀双模式"语言之上叠加一层 **Pixelate**——参考 OP-1 / Playdate / 《Obra Dinn》的"像素即纪律"高级路线，不是廉价 8-bit 怀旧。色板、单色约束、双模式、波形为主角全部不变；变的是框架元素的"绘制方式"。Android 仓库有逐字对应的同名 spec，两端严格一致。

**混合字体（硬约束）**：像素字（Silkscreen，OFL 1.1，放在 `Resources/Fonts/`，经 `URLScheme.plist` 的 `UIAppFonts` 注册）只用于计时器 / 英文状态 / 英文按钮标签。转写正文 + 所有中文走系统字体——像素字不含 CJK，长文可读性也差；`StatusText` / `CapsuleButton` 用 `String.containsCJK` 把含中文的串路由到系统字体。`DesignTokens.PixelType` 暴露 timer/caption/button 像素样式。

**波形（`WaveformView`）**：bar 36→15、去圆角；每个 bar 不再是一个 `Path(rect)`，而是一列小像素格（cell ~5.5pt + gap ~1.8pt），双向对称、中线留缝，横向取 bar 宽能容纳的整数列居中。Idle/Active/Generating 三态动画不变。

**录音按钮（`CapsuleButton`）**：形状从 `Capsule()` 换成 `PixelRoundedRectangle`（3 级方块阶梯角）。**只留文字标签，不放图标**（试过像素 mic/stop，精细度不统一、突兀，去掉更干净）。

**Tab 图标（`PixelTabIcons`）**：mic / gear 都是 7×7 像素网格栅格化成 template `UIImage`（SwiftUI `tabItem` 走 UIKit，需要 `UIImage`），图案与 Android 完全一致。`MainTabView` 两个 tab 都用 `Image.pixelTab(_:)`。

**App icon / logo**：换成像素语音气泡 + 内含波形的标记（琥珀单色近黑底），同时传达"语音"和"AI 理解"，取代早期多色像素脑子。`logo.imageset`（@1x/2x/3x）+ `AppIcon.appiconset`（1024 三态）。


## Pixelate 收缩为 hint（修订）

实际使用后整套像素"用力过猛"，收缩为"一点 hint"：
- **计时器 00:00** 和 **STOP/RECORD 按钮标签** 改回常规系统字体（`Typography.timer` / `Typography.buttonLabel`）——大号粗体元素用像素显得吵。
- **保留像素**的只剩轻量元素：状态字（Listening）、波形像素方块、Tab mic/gear、logo/AppIcon。
- 波形 bar 15 → **23**（更细腻），bar 宽 14 → 9pt 以排得下。
- 规律：像素只作 hint，落在小号/轻量元素上。两端（iOS/Android）一致。

## 转写区工具条（Custom Action V1）

转写文本区下沿增加一条紧凑工具条，属于文本表面、不属于录音 transport。Record 胶囊和历史行的布局完全不动，Record 仍是屏幕唯一主命令、仍居中。

```text
┌─────────────────────────────────┐
│  Editable transcript text       │
│  (可滚动)                       │
│                                 │
│  [✨ Polish]          [copy]     │  ← 文本下沿工具条
├─────────────────────────────────┤
│           [ Record ]            │  ← Record，居中，不动
│      ‹       ···       ›        │  ← 历史，不动
└─────────────────────────────────┘
```

**左侧：自定义动作按钮**。`wand.and.stars` 图标 + 用户在 Settings 起的动作名（例如 `Polish`、`整理文本`），灰阶次级处理（`text.secondary`），不使用琥珀色——琥珀只留给 Record、录音中波形反馈、选中 tab。处理中图标换成 `ProgressView`（small），失败换成 `exclamationmark.triangle`。首版固定 `wand.and.stars`，不允许用户改图标；必须显示动作名，因为一个通用图标区分不了润色/总结/翻译。

**右侧：Copy**。`doc.on.doc` 小图标，44pt 命中区，`text.secondary`。点击复制，成功后 crossfade 成 `checkmark` 约 1.2 秒再回到原图标。从 more menu 移除旧 Copy 项。

**可见性**：转写文本 trim 后为空时整条工具条隐藏（opacity 0 + 不响应点击）。

**处理中锁定**：请求持有结果期间锁定文本编辑、Record、Resend、历史导航；Copy 仍可用（复制原文）；Save Recording 仍可用（有音频时）；自定义动作位置变成可取消入口。

**成功**：编辑器被结果原子替换并滚到顶部（整段替换 ≠ 流式追加，不复用"滚到底"）；历史按 `[结果, 原文, 更早…]` 顺序写入；复制结果到剪贴板，剪贴板失败不回滚结果。**失败/取消**：原文、历史、剪贴板都不动，显示可行动内联状态与 Retry。

**无障碍与布局契约**：

- 所有控件至少 44pt 命中区。
- 复制在 checkmark 可见期间播报"已复制"并更新 accessibility value；checkmark 只在实际复制成功时出现。
- 自定义动作的 accessibility label 包含动作名和当前状态（运行中显示 Cancel）。
- 历史按钮应使用 `Previous transcript` / `Next transcript` 这类有区别的 label（当前两个 chevron 共用通用 label，而历史是找回原文的路径，待后续修正）。
- Dynamic Type 可以加宽或换行动作名，但不能挤压或移位 Record。
- Reduced Motion 只用 opacity crossfade。
- 中英文文案一起出。
- 层级在 iPhone、iPad、visionOS 一致；宽窗口可以加宽文本，但不把自定义动作挪到 Record 旁边之外的位置。
- 空文本时整条工具条从辅助功能树隐藏（opacity 0 + allowsHitTesting false），不只靠透明度。

## 编辑态紧凑布局（键盘重排）

### 问题

用户点进转写文本框编辑时，系统键盘弹起后约占 336pt 可用高度。RecordView 顶部固定 chrome（计时器 56pt + 波形 80pt + 各 spacer 约 209pt）合计约 437pt，在 iPhone 17 Pro 上键盘态可用区只剩约 430pt，`transcriptArea`（`.frame(maxHeight: .infinity)` 弹性块）被压到仅两行，无法有效编辑。

### 设计原则

波形是"唯一视觉锚点"这条原则针对录音/就绪态。用户进入编辑态时，主任务从"录音"切到"改文字"，波形此时是 idle 静态细线，对当前任务没有信息价值，反而占据 80pt 抢空间。同理 56pt 大计时器在编辑态是装饰而非工作面。按信息层级原则——视觉锚点必须是用户当前要操作的东西——编辑态的锚点应该是文本本身。隐藏波形 + 缩小计时器不是妥协，而是让视觉层级跟随主任务切换，与现有设计哲学一致。

### 编辑态变化

由 `isEditingTranscript` 状态驱动（`UITextView` 的 `didBeginEditing` / `didEndEditing` 回调经 `Binding<Bool>` 传回 RecordView）。在 iOS 上键盘弹起时触发；visionOS 无系统键盘，此状态不会触发，布局保持原样，无需特判。

- **波形**：opacity crossfade 到 0，height collapse 到 0（不是只隐藏可见性，要真把高度收回释放空间）。回收约 80pt + 上下 spacer 共约 72pt。
- **计时器**：从 56pt thin 缩到 13pt captionSub（`Typography.captionSub`），保留秒数。录音刚结束用户可能想对一眼时长再改字，秒数仍有参考价值，只是不需要 56pt 那么大。回收约 43pt。
- **顶部 spacer**：48pt → 8pt。回收约 40pt。

三项合计回收约 235pt，键盘态下文本区从约 2 行扩到约 8–9 行。

### 保持不变

- Record 胶囊 + 历史/more 行不动。它们是 app 的稳定结构骨架，编辑时突然消失会让人失去方向感，且用户改完可能马上要 Record，保留入口反而顺。
- transcriptToolbar（Custom Action + Copy）保留——它们是文本操作，编辑时更有用。

### 动效

遵循 design.md 的 250–350ms ease-in-out opacity crossfade，高度用 `.animation(.easeInOut(duration: 0.3))` 跟随。collapse 与键盘上推动画并行，文本区一拿到焦点就开始扩张，不等键盘完全到位。Reduced Motion 只用 opacity crossfade，高度变化可瞬切。

### 实现要点

1. `AutoScrollingTextEditor` 的 `Coordinator` 加 `textViewDidBeginEditing` / `textViewDidEndEditing`，通过 `Binding<Bool>` 把 isEditing 传回 RecordView（`@State private var isEditingTranscript = false`）。
2. RecordView 顶部基于 `isEditingTranscript` 控制：波形用 `.frame(height: isEditing ? 0 : 80)` + `.opacity(isEditing ? 0 : 1)`；计时器用三元切换 `Typography.timer` / `Typography.captionSub`；顶部 spacer 用 `isEditing ? Spacing.s : Spacing.xxl`。
3. transcriptArea 的 `.frame(maxHeight: .infinity)` 保持，它是弹性吸收者，重排后多出的空间自动归它。

## 转写模式开关上工具条（修订 · 2026-10-13）

**背景**：转写模式（Replace / Append）开关原在 Record 屏 ⋯ 菜单顶部，做成分段控件。设计时的假设是"切换低频，保持 Record 屏干净"，所以不放主屏常驻标签。用户反馈实际高频使用，要求更显眼、常驻。本修订推翻该假设，把开关移到转写区工具条常驻。

**位置**：转写区工具条右侧，清除/复制按钮的左侧（`[✨ 动作] … [模式] [清除] [复制]`）。仍属文本表面、不属录音 transport，Record 胶囊与历史行布局不动。

**图标**：单图标始终显示当前模式。

- Replace（默认、安静态）：`arrow.left.arrow.right`，`text.secondary`，与清除/复制同灰度。
- Append（非默认、累加态）：`text.append`，`accent` 琥珀——非默认态用高亮色提示"处于特殊模式"。

选型依据（2026-10-13 核实 SF Symbols）：`text.replace` 不存在，replace 借"交换"语义；避开 `arrow.clockwise`（重发已用）与 `arrow.uturn.*`（append 模式撤销/重做已用）；append 选 `text.append` 因其字面就是"追加文本"。备选：replace 可用 `rectangle.2.swap`（更直译"替换"但偏碎）；append 可用 `text.badge.plus`（plus 徽章小尺寸最清楚，但语义偏"新增"）。

**可见性（最新修订）**：自定义动作、模式、清除、复制四个按钮始终显示，包括空页面。它们的位置不再随文本有无变化。空文本点击复制会写入空字符串，删除和自定义动作是 no-op；已有状态行给出两秒反馈。录音/转写期间仍保留清除、自定义动作、模式切换的锁定；复制仍可用。

**切换反馈**：tap 即刻翻转图标（`arrow.left.arrow.right` ↔ `text.append`）并在 append 态染琥珀色；同时，在计时器下方的**既有状态行**里做一条约 2s 的 toast（Replace / Append），随后自动回落到常态状态（Ready / 已复制等）。放状态行而非工具条，工具栏行因此恒定不位移；toast 仅在整个 app 处于 idle/ready 时顶替状态行，不遮挡录音/转写/发送等活跃状态。accessibility：label 固定为「转写模式」、value 报当前模式、hint 报「切换到 <另一模式>」。（迭代：曾在工具条第二行加过瞬时文案——真机实测它顶动图标且连点时有歧义，先移除，再按用户建议改到状态行做 toast。）

**禁用**：录音/转写中或 Custom Action 运行时按 `canChangeTranscriptMode` 禁用，降到 `text.tertiary` + 0.6 opacity。模式在按 Start 时锁定，录音中切换只影响下一次。

**⋯ 菜单**：移除原来的 Transcript Mode 分段控件，保持单一控件。

## 工具条常驻与空文本操作（修订 · 2026-10-13）

四个按钮常驻，取代此前空文本时淡出的设计。复制空文本明确更新剪贴板，不保留上一次复制的内容；删除空文本不增加历史、不改变当前历史游标；Polish 空文本不读取 token、不创建网络请求。三种空操作分别提示「已复制空文本到剪贴板」「没有可清空的文本」「没有可处理的文本」。提示复用计时器下方状态行，连续操作更新内容并重置两秒计时。

非空内容的复制、清除、动作运行/取消也在状态行显示反馈。自定义动作运行状态持续显示到结束；完成回到现有复制结果提示，失败显示对应错误。自定义动作仍保留非空内容时的 token/配置与忙碌状态限制。

## iPhone Duo 竖栏（修订 · 2026-11-28）

**背景**：用 iOS 27.1 SDK 构建后，iPhone Duo 外屏会把 tab bar 收进右侧竖栏，竖栏中段空着，转写区下方的工具条和历史行仍然各占一行。外屏只有约 466×678pt，内屏分屏时 VoiceFlow 分到的半边约 469×669pt，两者是同一种小屏。

**规则**：系统在哪里放竖栏，转写区工具条和 ⋯ 菜单就进竖栏。判断只用 SwiftUI 的 `toolbarVerticalEdge`（UIKit 对应 `traitCollection.verticalBarEdge`），不判断设备型号或屏幕尺寸。这个值在没有竖栏的硬件、iPad、Vision Pro 和 Duo 内屏竖持时为空，所以这些布局完全不变。会进入竖栏布局的是 Duo 外屏、内屏分屏的那半边（系统把竖栏放在各自的外缘，VoiceFlow 在左半边时竖栏在最左侧）以及内屏横持全屏。

**竖栏内容（从上到下）**：

| 按钮 | 图标 | 优先级 |
|---|---|---|
| 复制 | `doc.on.doc`，成功后约 1.2s 显示 `checkmark` | 高 |
| 自定义动作 | `wand.and.stars`；运行中 `stop.circle`（点按取消）；失败 `exclamationmark.triangle` | 高 |
| 转写模式 | 替换 `arrow.left.arrow.right`；追加 `text.append`（琥珀色） | 高 |
| 清除 | `trash` | 标准 |
| 更多 | `ellipsis`，菜单内容不变 | 低 |

竖栏按钮用 symbol + title 的 `Label`，由系统绘制。竖栏只显示图标，自定义动作的名字保留在辅助功能标签里，运行时由状态行显示「正在 Polish…」。模式按钮的辅助功能标签写成「转写模式：替换 / 追加」，因为竖栏里的按钮不保留单独的 accessibility value。app 全局 tint 是琥珀色，竖栏按钮显式设为 `text.primary`，只有追加模式下的模式按钮保留琥珀色，维持「整屏最多一处 accent」。空间不足时系统先压缩工具按钮，保留 tab bar，Settings 入口始终可见（`ToolbarVerticalCompressionBehavior` 默认值）。

**内容区**：只剩计时器、状态行、波形、转写区和 Record。‹ › 移到 Record 两侧，与它同一行，图标和标签随转写模式切换的规则不变。省出的两行（约 90pt）归转写区。

**导航栏**：Record 屏在普通 iPhone 上隐藏导航栏。竖栏布局下导航栏必须保持可见，因为隐藏导航栏会把竖栏里的 toolbar 按钮一起隐藏；由此多出的顶部间距用把顶部留白从 48pt 降到 24pt 抵消。

**方向**：iPhone 只支持竖屏。外屏遵守方向设置，不会再出现约 466pt 高的横屏布局；内屏不遵守方向设置，全屏和分屏照常可用。代价是 tent 姿态下外屏内容不随之旋转。

**接口契约**：所有 accessibilityIdentifier 不变，竖栏按钮沿用 `record.copyButton`、`record.customActionButton`、`record.transcriptModeButton`、`record.clearTranscriptButton`、`record.moreButton`。竖栏布局下 `record.transcriptToolbar` 不存在。
