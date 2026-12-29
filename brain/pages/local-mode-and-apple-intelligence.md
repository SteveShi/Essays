---
id: local-mode-and-apple-intelligence
title: Local Mode Streamlining and On-Device Apple Intelligence Restoration
category: decision
status: active
tags: [local-mode, ai, apple-intelligence, widget, markdown]
created: "2026-12-29T20:53:35"
updated: "2026-12-29T21:06:41"
---

<!-- compiled_truth -->
### Local Mode Product Scope
- Local accounts (`Account.mode == .local` / `AppState.isLocalMode`) are strictly on-device notebooks without multi-user visibility semantics or server sync queues.
- Visibility controls (sidebar Visibility section, quick-capture/compose/quick-input visibility pickers, card visibility badges) and remote-only chrome (Sync Queue toolbar button, Refresh toolbar button, Copy Link action) are hidden in local mode; newly created local memos default to `.private`.
- Switching into local mode automatically resets any stale visibility sidebar selection back to `.all`.
- Local account sign-out flows are framed as "Exit Local Mode" with explicit reassurance that local memos and attachments remain stored on device.

### On-Device Apple Intelligence (`FoundationModels`)
- Restored `Services/MemosAIAssistant.swift` and HIG-refactored `Views/AIAssistantView.swift` using `#if canImport(FoundationModels)` and `@available(macOS 26.0, iOS 26.0, *)`, creating a fresh `LanguageModelSession` per request to avoid context window buildup.
- **Standard Iconography**: All Apple Intelligence entry points use the native `"apple.intelligence"` SF Symbol (`AIAssistantAvailabilityState.standardIconName`), never `sparkles`.
- **Mainland China & Regional Eligibility Handling**: On regional devices (such as mainland China macOS 27.3) where `SystemLanguageModel.default.availability` returns `.unavailable(.deviceNotEligible)` for third-party apps, availability is probed synchronously via `AIAssistantAvailabilityState.currentSync` with clear messaging ("Apple Intelligence is not available for third-party apps on this device or region.") rather than blaming hardware.
- **UI & Settings Behavior**: When Apple Intelligence is unavailable, all Apple Intelligence icons are hidden across the main UI (Timeline toolbar, memo context menu, MemoDetailView toolbar, ComposeMemoView). In Settings, the Apple Intelligence toggle and translation language picker remain visible in a disabled, dimmed state (toggle displays off without mutating stored preference) with the live availability reason shown underneath.
- AI output supports direct write-back (Replace Memo, Add Tags to Memo, Save as Comment) in both local and remote modes.

### Offline Data Portability & System Integration
- `DataTransferService.exportMarkdownBundle` exports top-level memos as standalone `.md` files with YAML frontmatter (omitting `visibility` in local mode), relative `attachments/` files, appended comments, and `INDEX.md`.
- `Services/WidgetSnapshotService.swift` synchronizes `essays_widget_snapshot` to `group.com.essays.app` using default `JSONEncoder` matching `EssaysWidget` and reloads WidgetKit timelines on memo mutations and account switches.
- `Services/MemoIntents.swift` supports direct SwiftData persistence in local mode without requiring server credentials.


## Timeline

- time: 2026-12-29T20:53:35
  kind: decision
  summary: "Created this page: Local Mode Streamlining and On-Device Apple Intelligence Restoration"
  source: User Directive
  affects: [local-mode-and-apple-intelligence]

- time: 2026-12-29T20:53:35
  kind: decision
  summary: "确立本地模式去云端控件原则，恢复端侧 Foundation Models 助手，并补齐 Markdown 导出与 Widget 快照同步"
  source: User Directive
  affects: [local-mode-and-apple-intelligence]

- time: 2026-12-29T21:06:41
  kind: decision
  summary: "对齐中国大陆地区 FoundationModels 门控处理、标准 apple.intelligence 图标、主界面不支持时隐藏及设置页置灰禁用规范"
  source: User Directive
  affects: [local-mode-and-apple-intelligence]
