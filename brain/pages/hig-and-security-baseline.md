---
id: hig-and-security-baseline
title: Apple HIG Liquid Glass Layering and Credential Security Baseline
category: decision
status: active
tags: [hig, ui, security]
created: "2026-12-29T17:45:41"
updated: "2026-12-29T17:45:42"
---

<!-- compiled_truth -->
### Security Baseline
- Access tokens are stored exclusively in `KeychainManager` (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) and never written to `UserDefaults`; `AppState.loadSavedCredentials` migrates and removes legacy plaintext keys.
- `ImageStorageHelper` enforces strict same-origin (`scheme`, `host`, `port`) before attaching `Authorization: Bearer`, strips `Authorization` on cross-host redirects, restricts `externalLink` to `http`/`https`, rejects external `file://` URLs, bounds image downloads (25 MB) and disk cache (200 MB SHA256-keyed LRU), and clears cache on sign-out.
- `Info.plist` and `Info-iOS.plist` use `NSAllowsLocalNetworking` instead of `NSAllowsArbitraryLoads`; `URLSession.memosAPI` enforces TLS 1.2+ and strips `Authorization` on cross-origin redirects; `MemosAPIClient` guards async writebacks with `configGeneration` and `activeAccountID`.
- `project.yml` pins `MarkdownView` to an exact commit revision, and `.github/workflows/release.yml` pins Sparkle tools (`2.9.1`) with SHA256 verification.

### Apple HIG & Liquid Glass Architecture
- **Content vs. Control Layer**: Content cards (`ContentCardSurface`) use crisp semantic surfaces with zero glass blur; floating controls (`AdaptiveControlSurface`) use OS 26 native `.glassEffect(.regular, in:)` on macOS 26 / iOS 26, `.regularMaterial` on macOS 15 / iOS 17–18, and solid semantic fallback under `accessibilityReduceTransparency`.
- **Typography & Accessibility**: `ThemeTypography` uses semantic Dynamic Type fonts with `.monospacedDigit()` for counts/dates; all icon actions carry `.accessibilityLabel` and respect `accessibilityReduceMotion` and `colorSchemeContrast`.
- **Platform Navigation**: macOS and iPadOS use unified native `List(.sidebar)` inside 3-column `NavigationSplitView` + toggleable `.inspector` (locale-aware calendar & tag cloud) + toolbar `.searchable`; iPhone uses a 4-tab `TabView` (`Timeline`, `Library`, `Attachments`, `Settings`). Help menu hosts `WhatsNewSheetView`.


## Timeline

- time: 2026-12-29T17:45:41
  kind: decision
  summary: "确立内容层去玻璃/控制层悬浮玻璃规范与 Keychain-only 同源安全基线"
  source: "P0-P3 Audit & Refactor"
  affects: [hig-and-security-baseline]

- time: 2026-12-29T17:45:42
  kind: decision
  summary: "固化 HIG 分层材质、原生侧栏+Inspector、iPhone TabView 及零明文 Token 安全红线"
  source: "P0-P3 Audit & Refactor"
  affects: [hig-and-security-baseline]
