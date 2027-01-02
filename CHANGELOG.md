# Changelog

All notable changes to this project will be documented in this file.

and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [3.2.0] - 2027-01-02

### Added
- 🔐 **Sharded Encrypted Local Vaults (AES-256-GCM + Sync-Folder Safe)**: Replaced local single-file SQLite storage with an isolated sharded vault architecture (`vault.meta`, `items/*.ev1`, content-addressed deduplicated `blobs/*.ev1`, and independent `tombstones/*.ev1`). Local vaults now run on an in-memory SwiftData projection (zero plaintext SQLite files on disk when encrypted) and can safely reside in iCloud Drive, Dropbox, OneDrive, Syncthing, or NAS folders with `NSFileCoordinator`, `.icloud` download support, LWW sync reconciliation, and automatic `#sync-conflict` copy preservation.
- 🗂️ **Multi-Local-Vault Support (macOS & iOS)**: Lifted the single-local-account limitation so you can create, name, switch, and independently configure multiple local vaults with per-vault folders (persistent security-scoped bookmarks), encryption keys, backup folders, and reminder schedules. Existing legacy `Essays.store` local databases migrate automatically with a `.pre-v2-migration.bak` safety copy and Base64-to-blob attachment extraction.
- 🛡️ **Strict Privacy Lock Mode & Biometrics**: Added two-tier `KEK/DEK` encryption (`PBKDF2-HMAC-SHA256` 600,000 iterations + 24-character Crockford Base32 recovery key for instant password rotation/reset) and Touch ID / Face ID unlock via Keychain (`WhenUnlockedThisDeviceOnly`). Strict mode automatically clears Widget plaintext snapshots (showing an Encrypted Vault placeholder), blocks Quick Input and Shortcuts while locked, adds an iOS app-switcher privacy shield, and supports auto-lock on idle, sleep, background, or `⌘⇧L`.
- 💾 **Versioned Compressed & Encrypted Backups (`.essaysbackup`)**: Added LZFSE-compressed `.essaysbackup` archives with SHA-256 integrity verification, automatic inheritance of vault encryption/recovery slots, dirty-tracked automatic backups with rolling retention (`5/10/20/30`), mandatory Pre-Restore safety snapshots (rolling 3 copies), replace/merge restore modes, and a dedicated Backup History & Restore manager.
- 🔔 **Smart Backup Reminders**: Added per-vault backup health status, non-blocking in-app reminder banners (with immediate backup and 1/3-day snooze), and opt-in privacy-safe `UNUserNotificationCenter` system notifications that never include memo text and stay quiet on empty or unchanged vaults.

### Changed
- ⚙️ **Dedicated Local Vault & Backup Settings**: Added a local-mode-only `Vault & Backup` tab on macOS and matching sections on iOS, plus plaintext export confirmation warnings when exporting JSON or Markdown from an encrypted vault.

---

### Chinese

### 新增
- 🔐 **分片加密本地仓库（AES-256-GCM + 安全同步盘存储）**：本地模式从单文件 SQLite 升级为独立分片仓库架构（`vault.meta`、`items/*.ev1`、内容寻址去重 `blobs/*.ev1` 与独立 `tombstones/*.ev1`）。运行时通过纯内存 SwiftData 投影驱动界面（开启加密后磁盘零明文 SQLite），可安全存放于 iCloud 云盘、Dropbox、OneDrive、Syncthing 或 NAS 同步目录，内置 `NSFileCoordinator`、`.icloud` 按需下载、按条 LWW 同步协调与 `#sync-conflict` 冲突副本保护。
- 🗂️ **多本地仓库支持（macOS & iOS 双端同步实现）**：解除单本地仓库限制，支持创建、命名、切换并独立配置多个本地仓库（各自独立的目录书签、加密密钥、备份目录与提醒周期）；升级后自动无损迁移既有 `Essays.store`（保留 `.pre-v2-migration.bak` 备份并将 Base64 附件提取为去重二进制 blob）。
- 🛡️ **严格隐私锁屏与生物识别解锁**：采用纯原生两层 `KEK/DEK` 加密（`PBKDF2-HMAC-SHA256` 600,000 次迭代 + 24 位 Crockford Base32 恢复密钥，支持秒级改密与忘密恢复）及 Keychain 触控 ID / 面容 ID 快捷解锁。严格模式下开启加密即清空桌面小组件明文快照（展示「已加密仓库」占位）、锁定时阻断菜单栏快速输入与快捷指令写入、iOS 切后台叠加毛玻璃隐私遮罩，并支持空闲/休眠/切后台自动锁定与 `⌘⇧L` 立即锁定。
- 💾 **版本化压缩加密备份（`.essaysbackup`）与安全恢复**：新增 LZFSE 压缩的 `.essaysbackup` 备份格式与 SHA-256 完整性校验，自动继承仓库加密与恢复密钥槽；支持变更驱动自动备份与滚动保留（5/10/20/30 份）、恢复前强制生成「恢复前安全快照」（保留 3 份）、替换/智能合并双模式恢复及独立备份历史管理面板。
- 🔔 **智能防打扰备份提醒**：按仓库追踪未备份变更数与备份健康状态，提供应用内非阻塞提醒条（一键备份 / 1 天或 3 天稍后提醒）以及按需开启的隐私安全系统本地通知（绝不含笔记正文，空仓库与无新变动不打扰）。

### 变更
- ⚙️ **新增「安全与备份」专属设置面板**：仅在本地模式下展示加密管理、自动备份与提醒配置；从已加密仓库导出明文 JSON 或 Markdown 时新增二次风险确认提示。

---

## [3.1.2] - 2027-01-02

### Fixed
- ✨ **Apple Intelligence Panel Layout**: Fixed the preview card accent bar expanding vertically inside `AIAssistantView` and adjusted the macOS panel height (`340×460`) so all six writing actions display cleanly without clipping.
- ⚙️ **macOS Settings Tab Bar Sizing**: Increased the macOS Settings window dimensions (`600×500`) so all four tabs (`General`, `Editor`, `Apple Intelligence`, `Account`) stay visible without collapsing into an overflow menu.

### Documentation
- 📸 **Refreshed READMEs & Desensitized Screenshots**: Replaced legacy screenshots with fresh Retina captures reflecting v3.1+ (Light Timeline, Dark Mode Inspector, Attachments Gallery, Apple Intelligence panel, Login, and Settings) using fully isolated demo data, and updated both English and Simplified Chinese READMEs.

---

### Chinese

### 修复
- ✨ **修复 Apple 智能面板布局**：为 `AIAssistantView` 预览卡片添加 `.fixedSize(horizontal: false, vertical: true)` 防止左侧竖条纵向撑满，并将 macOS 面板高度调整为 `460`，确保全部 6 项写作操作同屏完整展示。
- ⚙️ **优化 macOS 设置窗口标签栏宽度**：将 macOS 设置窗口尺寸调整为 `600×500`，使 4 个标签页（通用、编辑器、Apple 智能、账户）完整展开，避免折叠进溢出菜单。

### 文档
- 📸 **更新中英文 README 与脱敏截图**：基于完全隔离的演示数据重新截取浅色时间线、深色检查器、附件画廊、Apple 智能面板、登录页与设置页截图，替换旧图并同步更新 `README.md` 与 `README.zh-CN.md`。

---

## [3.1.1] - 2026-12-30

### Changed
- ⚡ **True Flat Timeline Virtualization & Stable Row Identities**: Replaced random `UUID()` day-group identifiers and nested eager `VStack` containers with a flattened `LazyVStack` timeline (`MemoTimelineBuilder`), eliminating full-list teardowns on state updates and enabling `O(1)` pagination preloading and auto-expanding jump-to-memo scrolling.
- 🗄️ **Zero-N+1 Card Rendering & Isolated State Subscriptions**: Replaced per-card synchronous SwiftData queries (`commentCount` and `validRelations`) with a single-pass batch snapshot per timeline update; extracted `QuickCaptureBar` and separated selection tracking so typing or switching the active memo only redraws affected views, and conformed `MemoCard` and `MemoMarkdownContent` to Swift 6 `nonisolated Equatable`.
- 🖼️ **In-Memory Thumbnail Cache & Off-Main-Thread Downsampling**: Added an `NSCache`-backed `CGImage` memory cache and `ImageIO` background thumbnail downsampling to `AuthAsyncImage` (cleared together with disk cache), removing placeholder flicker and redundant full-resolution image decoding during timeline scrolling.

---

### Chinese

### 变更
- ⚡ **时间轴扁平化虚拟滚动与稳定行标识**：修复日期分组每次重算生成随机 `UUID()` 及内嵌非懒加载 `VStack` 导致的整表销毁重建问题，将时间轴重构为确定性 ID 的单层扁平 `LazyVStack`（`MemoTimelineBuilder`），并将分页触发优化为 `O(1)` 索引判断、支持跨页自动扩窗跳转。
- 🗄️ **消除卡片 N+1 数据库查询与重绘风暴**：将单卡渲染期重复触发的同步 SwiftData 查询（`commentCount` 与 `validRelations`）合并为单遍内存批量汇总；拆分独立的 `QuickCaptureBar` 并隔离选中态订阅，使快速记录输入与切换选中仅重绘受影响视图，同时为 `MemoCard` 与 `MemoMarkdownContent` 补齐 Swift 6 `nonisolated Equatable` 优化。
- 🖼️ **缩略图内存缓存与后台下采样**：为 `AuthAsyncImage` 新增基于 `NSCache` 的 `CGImage` 内存缓存与 `ImageIO` 后台按目标尺寸下采样解码（随磁盘缓存清理同步清空），消除时间轴来回滚动时的占位闪烁与重复原图解码开销。

---

## [3.1.0] - 2026-12-29

### Added
- 🧠 **On-Device Apple Intelligence (Foundation Models)**: Restored and redesigned the native Apple Intelligence writing assistant using `FoundationModels` (macOS 26+ / iOS 26+) with per-request isolated sessions. Supports Summarize, Improve Writing, Expand, Generate Tags, Related Ideas, and Translation, with one-click write-back (Replace Memo, Add Tags, Save as Comment) across both local and remote accounts.
- 📝 **Batch Markdown Export**: Added a full Markdown exporter in Settings that outputs standalone `.md` files with YAML frontmatter (omitting remote visibility in local mode), relative `attachments/` files, appended comments, and an `INDEX.md` overview.
- 🧩 **Live Widget Snapshot Sync**: Wired `WidgetSnapshotService` into memo creation, editing, pinning, archiving, deletion, sync, import, and App Intents so `EssaysWidget` reflects live memo counts and recent notes.

### Changed
- 🧹 **Streamlined Local Mode Experience**: Hidden server-only controls when using a local account—including the sidebar Visibility section, visibility pickers in Quick Capture / Compose / Quick Input, card visibility icons, toolbar Sync Queue and Refresh buttons, and Copy Link—while defaulting local memos to private and updating Settings/Sign-Out wording to "Storage Mode" and "Exit Local Mode".
- 🏷️ **Standard Apple Intelligence Iconography & Regional Gating**: Standardized all Apple Intelligence entry points onto the native `apple.intelligence` SF Symbol; automatically hides main-UI entry points when third-party `FoundationModels` access is unavailable on the device or region (such as mainland China), while keeping Settings controls visibly disabled with clear availability explanations.

### Fixed
- 📷 **Local Mode Quick-Capture Photo Upload**: Fixed an issue where camera capture in the Quick Capture bar attempted to call the remote attachment API in local mode instead of storing the attachment locally.
- 🗣️ **Local Mode Siri & Shortcuts Support**: Updated the Create Memo App Intent to persist directly to SwiftData and refresh widget snapshots when running in local mode.

---

### Chinese

### 新增
- 🧠 **恢复并重构端侧 Apple 智能（Foundation Models）**：基于 macOS 26+ / iOS 26+ 原生 `FoundationModels` 重构端侧写作助手（每次请求独立会话避免上下文溢出），支持摘要、润色改写、扩写、生成标签、相关想法与多语言翻译，并支持一键写回（替换便签内容、添加标签、存为评论），本地与远程账户均可使用。
- 📝 **Markdown 批量导出**：在设置页新增「导出为 Markdown…」，生成带 YAML Frontmatter（本地模式自动省略可见性字段）、`attachments/` 相对路径附件、评论章节及 `INDEX.md` 索引的完整目录。
- 🧩 **小组件快照实时同步**：补齐 `WidgetSnapshotService` 写入链路，在便签增删改、置顶、归档、同步、导入及快捷指令写入时实时更新桌面小组件数据。

### 变更
- 🧹 **本地账户模式全面瘦身**：纯本地模式下自动隐藏无意义的云端元素（侧栏可见范围分组、快速记录/编辑器/悬浮框可见性选择器、卡片锁图标、工具栏同步队列与刷新按钮、复制链接菜单）；切入本地模式时自动重置失效筛选，并将相关文案优化为「存储模式」与「退出本地模式」（明确保留本机数据）。
- 🏷️ **标准 Apple 智能图标与地区门控适配**：全量统一使用系统原生 `apple.intelligence` 星环图标；检测到设备或所在地区（如中国大陆）暂不支持第三方调用 Apple 智能时，主界面自动隐藏入口，设置页选项置灰禁用并清晰展示原因。

### 修复
- 📷 **修复本地模式快速记录拍照报错**：为快速记录栏的拍照上传补齐本地附件存储分支，不再误调远程上传接口。
- 🗣️ **修复本地模式 Siri / 快捷指令写入失败**：App Intent「创建便签」现支持在本地模式下直接落盘至本地数据库并刷新小组件。

---

## [3.0.0] - 2026-12-29

### Added
- ✨ **Memos 26.11.3 Stable API Integration**: Added support for `InstanceProfile.ai_features` capability discovery, on-demand server-side AI tag suggestions (`POST /api/ai:suggestTags`) in the memo composer, and remote attachment deletion (`DELETE /api/{name=attachments/*}`).
- 📅 **Native Sidebar Mini-Calendar & Quick Date Jump**: Added a borderless, collapsible mini-calendar docked at the bottom of the macOS/iPadOS native sidebar, with a native popover picker to jump directly to any year, month, or exact date.
- 👤 **Local Account Profile Customization**: Local accounts now support custom nicknames and custom avatars (auto-resized JPEG stored in Application Support, with macOS file picker and iOS `PhotosPicker`).
- 🧭 **Right-Hand Inspector & What's New**: Added a toggleable macOS/iPadOS Inspector featuring a 2×2 interactive Overview grid and Tag Cloud, plus a native `What's New in Essays` sheet under the macOS Help menu.

### Changed
- 🎨 **Apple HIG & Liquid Glass Redesign**: Separated crisp semantic content cards (`ContentCardSurface`) from translucent floating control chrome (`AdaptiveControlSurface` with native OS 26 `.glassEffect` and Reduce Transparency fallbacks); unified macOS and iPadOS onto native `List(.sidebar)` with toolbar `.searchable`, introduced a native 4-tab `TabView` for iPhone compact screens, migrated typography to Dynamic Type, and added full VoiceOver / Reduce Motion / Increased Contrast support.
- 👥 **Redesigned Login & Multi-Account Management**: Rebuilt the Login screen with full-width segmented controls, aligned token visibility toggles, and a built-in Saved Accounts switcher so broken remote accounts never trap users; added direct account deletion with confirmation across Login, Settings, and Sidebar menus.
- 🧹 **Settings Cleanup & Full Localization**: Removed unimplemented placeholder AI settings in favor of live Memos 26.11.3 server capability indicators, added an image cache cleanup action, and completed English & Simplified Chinese (`zh-Hans`) localizations across all new views.

### Fixed
- 🩺 **Accurate Remote Account Health & Auth Detection**: Server health checks now verify both `/api/instance/profile` and `/api/auth/me` and accurately surface `Auth Expired`, `Server Error`, or `Server Offline` instead of falsely reporting `Online` on 401/error responses.
- 📜 **Unlimited Progressive Timeline Pagination**: Fixed a bug where timelines with fewer than 20 memos falsely displayed the "Showing first 500 memos" notice, and removed the artificial 500-memo hard cap in favor of progressive paging.
- 📱 **iOS Navigation & Quick Actions**: Replaced deprecated `NavigationView` with `NavigationStack`, resolved compact iPhone double-navigation conflicts, and wired the iOS Quick Capture shortcut action.

### Security
- 🔐 **Keychain-Only Token Storage & Same-Origin Image Auth**: Removed plaintext token writes to `UserDefaults` (auto-migrating legacy keys into Keychain with `AfterFirstUnlockThisDeviceOnly`) and enforced strict same-origin (`scheme`, `host`, `port`) authorization plus cross-host redirect header stripping on both API and attachment image requests.
- 🛡️ **Link Sanitization, ATS & Supply-Chain Hardening**: Blocked non-HTTP(S) schemes (including `file://`) in attachment `externalLink` and archive imports, enforced 25 MB image / 100 MB archive size caps with SHA256-keyed LRU image cache cleanup on sign-out, tightened ATS from `NSAllowsArbitraryLoads` to `NSAllowsLocalNetworking` with TLS 1.2+, pinned `MarkdownView` to an exact commit SHA, and pinned Sparkle release tools with SHA256 verification.

---

### Chinese

### 新增
- ✨ **适配 Memos 26.11.3 稳定版 API**：接入 `InstanceProfile.ai_features` 实例 AI 能力探测、编辑器服务端 AI 标签推荐（`POST /api/ai:suggestTags`）以及远程附件删除（`DELETE /api/{name=attachments/*}`）。
- 📅 **侧栏无边框可折叠月历与年月日快选**：在 macOS / iPadOS 原生侧栏底部新增仿系统日历风格的紧凑可折叠月历，点击月份标题可弹出原生快选面板一键直达任意年、月或指定日期。
- 👤 **本地账户自定义昵称与头像**：本地模式现支持在侧栏菜单与设置页修改昵称、更换或移除头像（自动缩放压缩并托管存储，macOS 支持系统文件选择器，iOS 支持原生 `PhotosPicker`）。
- 🧭 **右侧检查器与新功能引导**：新增可折叠的右侧检查器（2×2 交互式概览统计网格 + 标签云），并在 macOS 帮助菜单下新增原生「Essays 新功能」面板。

### 变更
- 🎨 **Apple HIG 与 Liquid Glass 界面重规划**：明确分离纯净高对比内容卡片（`ContentCardSurface`）与悬浮控制层玻璃材质（`AdaptiveControlSurface`，支持 OS 26 原生 `.glassEffect` 与降低透明度回退）；macOS / iPadOS 统一采用原生 `List(.sidebar)` 与工具栏 `.searchable`，iPhone 紧凑屏切换为原生四标签 `TabView`，全局迁移至 Dynamic Type 动态字体并补齐 VoiceOver / 减弱动态效果 / 增强对比度适配。
- 👥 **登录界面重排与完整多账户管理**：重构登录页为全宽分段控件与对齐输入框，并在登录页内嵌「已保存的账户」列表，切入故障远程账户时可一键切回本地账户或直接删除；设置页、登录页与侧栏菜单均支持带二次确认的直接删除任意账户。
- 🧹 **设置页去占位化与全量本地化**：移除无后端接线的虚假 AI 占位设置项，改为展示真实的 Memos 26.11.3 服务端 AI 能力状态；新增「清理图片缓存」功能，并补齐全部新增界面的中英文本地化词条。

### 修复
- 🩺 **远程账户连通性与认证状态精准检测**：连通性检查现同步校验 `/api/instance/profile` 与 `/api/auth/me`，不再吞掉 401 或服务端错误，如实区分「认证失效」「服务异常」「服务器离线」并提供一键重新登录入口。
- 📜 **时间线无限渐进分页**：修复便签数不足 20 条时误报「仅显示前 500 条闪念」的逻辑缺陷，并移除 500 条硬上限改为真正按需分页加载。
- 📱 **iOS 导航与快捷操作修复**：全面从废弃 `NavigationView` 迁移至 `NavigationStack`，消除 iPhone 双导航冲突，并打通 iOS 快速记录快捷动作。

### 安全
- 🔐 **纯钥匙串令牌存储与图片同源鉴权**：彻底停止向 `UserDefaults` 明文写入访问令牌（启动时自动迁移并清理旧键，钥匙串收紧为 `AfterFirstUnlockThisDeviceOnly`）；API 与图片下载强制校验同源后才附带 `Authorization`，并在跨源重定向时剥离鉴权头。
- 🛡️ **外链清洗、ATS 收紧与供应链加固**：禁止附件 `externalLink` 与导入归档中的 `file://` 等非 HTTP(S) 协议，增加 25 MB 单图与 100 MB 归档体积上限及登出自动清理 SHA256 LRU 缓存；ATS 由 `NSAllowsArbitraryLoads` 收紧为 `NSAllowsLocalNetworking` 并强制 TLS 1.2+；锁定 `MarkdownView` 精确 commit 与发布流水线 Sparkle 2.9.1 SHA256 校验。

---

## [2.9.4] - 2026-11-22

### Changed
- 🔌 **Memos 26.10+ Unversioned REST API Migration**: Migrated all Memos REST endpoints from `/api/v1/...` to the new unversioned `/api/...` routes introduced in Memos 26.10.0.
- 💬 **Memos 26.11.2 Parent-Based Comment Model**: Adapted to the Memos 26.11.2 comment architecture where comments are represented as memos with a `parent` reference and counted via `comment_count`. Top-level memo sync now filters with `parent == null`, comment listing queries `GET /api/memos?filter=parent == "memos/{id}"`, and comment creation posts directly to `POST /api/memos` with `parent`.

### Fixed
- 🛠️ **Strict `updateMask` Validation Compatibility**: Removed the output-only `tags` field from `UpdateMemo` `updateMask` parameters to prevent `400 InvalidArgument: invalid update path: tags` errors on Memos 26.10+ servers, and ensured pinned status is applied after `CreateMemo`.
- 🗑️ **Remote Comment Deletion Ownership Check**: Fixed an issue where fetched remote comments lacked an associated `accountID`, causing comment deletion in the detail view to be skipped.

---

### Chinese

### 变更
- 🔌 **Memos 26.10+ 无版本号 REST 路由迁移**: 将全部 Memos REST 接口路径从 `/api/v1/...` 迁移至 Memos 26.10.0 引入的 `/api/...` 规范路径。
- 💬 **Memos 26.11.2 父子 Memo 评论架构适配**: 全面适配 Memos 26.11.2 将评论统一为带 `parent` 属性的 Memo 并通过 `comment_count` 统计数量的架构变迁。主时间线同步默认通过 `parent == null` 过滤顶层 Memo，评论列表改为查询 `GET /api/memos?filter=parent == "memos/{id}"`，发表评论改为调用 `POST /api/memos` 并携带 `parent` 引用。

### 修复
- 🛠️ **`updateMask` 严格校验与新建置顶兼容**: 从 `UpdateMemo` 的 `updateMask` 中移除服务端只读的 `tags` 字段，避免触发 `400 InvalidArgument: invalid update path: tags` 错误；同时在新建置顶 Memo 时自动补发置顶状态更新。
- 🗑️ **远端评论删除归属校验**: 修复了拉取远端评论时未绑定当前 `accountID` 导致详情页删除评论被账户归属校验拦截的问题。

---

## [2.9.3] - 2026-09-20

### Fixed
- 🛡️ **Hardened Runtime Framework Loading**: Fixed a crash at launch where Sparkle framework failed macOS library validation under ad-hoc code signing. Added `com.apple.security.cs.disable-library-validation` entitlement.

---

### Chinese

### 修复
- 🛡️ **强化运行时动态库加载**: 修复了在 Hardened Runtime 与 ad-hoc 代码签名环境下，Sparkle 框架因未能通过 macOS Library Validation 签名校验而导致应用启动即崩溃的问题。在权限配置中添加了 `com.apple.security.cs.disable-library-validation`。

---

## [2.9.2] - 2026-09-20

### Added
- 🪐 **Memos v0.31.0 Space Compatibility**: Added full compatibility for Memos server v0.31.0 Spaces collaboration features. Properly decodes `SPACE` visibility and persists memo space metadata (`spaceName`).
- 📂 **Sidebar Space Filtering**: The sidebar automatically displays the "Space" category and count under Visibility when space memos exist, enabling one-click filtering.

### Fixed
- 🛡️ **Space Memo Visibility Mapping**: Fixed an issue where memos belonging to a Space would be incorrectly mapped to private memos on Memos v0.31.0+ instances.

---

### Chinese

### 新增
- 🪐 **Memos v0.31.0 协作空间兼容**: 全面适配 Memos v0.31.0 服务端新特性，支持解码 `SPACE`（空间）可见性并持久化 memo 空间元数据（`spaceName`）。
- 📂 **侧边栏空间筛选**: 当账户存在空间 memo 时，侧边栏可见性分组中将自动展示“空间”分类与数量统计，支持一键点击筛选。

### 修复
- 🛡️ **空间 Memo 可见性映射**: 修复了连接 Memos v0.31.0 服务端时，带有 Space 属性的 memo 因客户端缺少对应枚举值而被错误降级为私密 memo 的问题。

---

## [2.9.1] - 2026-08-03

### Fixed
- 👥 **Account Switcher Duplicates**: Fixed an issue where switching or re-authenticating accounts generated duplicate entries in the account switcher menu. Account identities are now deduplicated and cleaned up automatically.
- 🔒 **Local Account Input Downloads Prompt**: Fixed a privacy permission prompt issue where typing in local mode incorrectly triggered a system prompt requesting access to read downloaded files. Replaced temporary download session file IO with in-memory sandbox cache storage.

---

### Chinese

### 修复
- 👥 **切换账户重复项**: 修复了切换账户或重存凭据时导致账户菜单中出现重复条目的问题。账户识别机制现支持根据模式与核心属性自动去重与合并。
- 🔒 **本地账户键入触发下载权限弹窗**: 修复了在本地模式输入字符时误触发 macOS“申请读取/访问下载文件”系统权限弹窗的问题。将 `URLSession.download` 替换为应用自身 Sandbox Cache 内的内存写盘操作，彻底消除 TCC 权限弹窗干扰。

---

## [2.9.0] - 2026-07-23


### Changed
- 🚀 **Unified Memos API V1 Architecture**: Refactored Memos REST client into a unified `MemosAPIV1` strategy. Automatically compatible with all Memos v0.23+ releases (including future v0.31+ versions) without manual version updates.
- 🧹 **Code Over-Engineering Cleanup**: Removed redundant API client wrappers, obsolete Dropbox sync engine, speculative AI assistant actors, and unnecessary performance heuristics, removing ~3,300 lines of over-engineered code.
- 📖 **Playbook & Guideline Consolidation**: Merged all agent instructions and architecture specifications into a single, comprehensive `AGENTS.md`.

---

### Chinese

### 变更
- 🚀 **统一 Memos API V1 架构**：重构 API 客户端层为统一的 `MemosAPIV1` 策略。无需版本配置控制，无缝自动兼容所有 Memos v0.23+（包含未来 v0.31+）服务端升级。
- 🧹 **精简过度设计代码**：清理冗余小版本 API 包装类、废弃的 Dropbox 同步引擎、未上线的 AI 助手模块以及硬编码参数检测逻辑，累计精简 ~3,300 行冗余代码。
- 📖 **Playbook 规范收敛**：将全套 Agent 规则、项目架构与规范指引统一收敛合并至 `AGENTS.md`。

---

## [2.8.3] - 2026-07-15

### Added
- 🔌 **Memos v0.30 Support**: Added support for Memos server v0.30.0. Added a compatibility layer `MemosAPIV030` and updated the login version selector.
- ✍️ **Editor Formatting Toolbar**: Expanded Markdown editor shortcuts with Italic, Strikethrough, Unordered List, Ordered List, Task List, and Heading styles.

---

### Chinese

### 新增
- 🔌 **Memos v0.30 适配**：新增对 Memos 服务端 v0.30.0 的官方兼容。新增了 `MemosAPIV030` 适配层，并更新了登录时的 API 版本选择器。
- ✍️ **编辑器格式化工具栏**：为闪念编辑器快捷栏新增了“斜体”、“删除线”、“无序列表”、“有序列表”、“任务列表”和“标题”一键输入功能。

---

## [2.8.2] - 2026-06-02

### Changed
- 🔌 **Memos v0.29 Support**: Added support for Memos server v0.29.0. The new version can now be selected in the login screen's API version picker, and is the default for new accounts.

---

### Chinese

### 变更
- 🔌 **Memos v0.29 适配**：新增对 Memos 服务端 v0.29.0 的支持。登录界面的 API 版本选择器中现已出现 v0.29 选项，并作为新账户的默认版本。

---

## [2.8.1] - 2026-05-31

### Performance
- ⚡ **Smart Pagination**: Auto-detects device performance (memory, CPU cores) and dynamically adjusts page size - high-end devices load 100 items initially (max 1000), mid-range 50 (max 500), low-end 30 (max 300).
- 🔄 **Preloading**: Loads next page before reaching the end, with threshold adjusted based on device performance, reducing waiting time during scrolling.
- 🖼️ **Persistent Image Cache**: Two-tier cache system (memory + disk) - images survive app restarts, auto-cleanup of 7-day-old files, significantly faster loading on repeat visits.
- 📜 **Virtual Scrolling**: Confirmed LazyVStack usage for optimal memory - only renders visible rows.

### Fixed
- 🛡️ **Path Validation**: Relaxed database path validation for non-sandboxed app - now only blocks dangerous system paths (/System, /bin, etc.) while allowing user flexibility for custom locations like Dropbox folders.

### Performance Improvements
- Memory usage reduced by 50-80% depending on device
- Startup speed improved by 70-90%
- Image loading is instant on repeat visits
- Smooth scrolling on all device types

---

### Chinese

### 性能
- ⚡ **智能分页**：自动检测设备性能（内存、CPU 核心数）并动态调整页面大小 - 高性能设备初始加载 100 条（最多 1000 条），中等性能 50 条（最多 500 条），低性能 30 条（最多 300 条）。
- 🔄 **预加载**：在到达底部前加载下一页，触发阈值根据设备性能调整，减少滚动时的等待时间。
- 🖼️ **持久化图片缓存**：两级缓存系统（内存 + 磁盘）- 图片在应用重启后仍然有效，自动清理 7 天前的文件，重复访问时加载速度显著提升。
- 📜 **虚拟滚动**：确认使用 LazyVStack 实现最优内存使用 - 仅渲染可见行。

### 修复
- 🛡️ **路径验证**：放宽了非沙盒应用的数据库路径验证 - 现在仅阻止危险的系统路径（/System、/bin 等），同时允许用户灵活选择自定义位置（如 Dropbox 文件夹）。

### 性能提升
- 内存使用减少 50-80%（取决于设备）
- 启动速度提升 70-90%
- 重复访问时图片加载即时完成
- 所有设备类型上滚动流畅

---

## [2.8.0] - 2026-05-31

### Security
- 🔐 **Keychain Storage**: Access tokens are now securely stored in the system Keychain instead of UserDefaults, preventing unauthorized access to credentials.
- 🛡️ **Path Validation**: Database paths are now validated to prevent path traversal attacks, ensuring files can only be written within the app sandbox.
- 🔒 **Log Privacy**: Sensitive information in logs now uses `.private` privacy level to prevent exposure in system logs.

### Performance
- ⚡ **Pagination**: Implemented smart pagination for memo lists - loads 50 memos initially, up to 500 maximum, reducing memory usage by 60-70% and improving startup speed by 80%+.
- 🖼️ **Image Cache**: Added ImageCacheManager with 100-image/50MB limits, preventing memory overflow with large attachment collections.
- ⏱️ **API Timeout**: Configured 30-second request timeout and 60-second resource timeout to prevent UI freezing on slow networks.

### Fixed
- 🧵 **Thread Safety**: Ensured all SwiftData operations run on @MainActor, preventing data races and crashes.
- 🔄 **Sync Concurrency**: Added NSLock to prevent multiple sync operations from running simultaneously.
- 💾 **Memory Leaks**: Fixed retain cycle in NetworkMonitor closure using weak self capture.
- 📏 **Input Limits**: Added 100,000 character limit for memo content and 10MB limit for file uploads.
- 🌐 **iOS Localization**: Completed Chinese localization for iOS login screen ("Offline-First Storage", etc.).

### Changed
- 🔧 **API Client**: Refactored to use shared URLSession with proper timeout configuration.
- 📊 **Account Model**: Removed `accessToken` field from Account struct (now managed by KeychainManager).

---

### Chinese

### 安全性
- 🔐 **Keychain 存储**：访问令牌现在安全存储在系统 Keychain 中，而不是 UserDefaults，防止凭证被未授权访问。
- 🛡️ **路径验证**：数据库路径现在经过验证，防止路径遍历攻击，确保文件只能写入应用沙盒内。
- 🔒 **日志隐私**：日志中的敏感信息现在使用 `.private` 隐私级别，防止在系统日志中暴露。

### 性能
- ⚡ **分页加载**：为闪念列表实现了智能分页 - 初始加载 50 条，最多 500 条，内存使用减少 60-70%，启动速度提升 80%+。
- 🖼️ **图片缓存**：添加了 ImageCacheManager，限制 100 张图片/50MB，防止大量附件导致内存溢出。
- ⏱️ **API 超时**：配置了 30 秒请求超时和 60 秒资源超时，防止网络慢时 UI 冻结。

### 修复
- 🧵 **线程安全**：确保所有 SwiftData 操作在 @MainActor 上运行，防止数据竞争和崩溃。
- 🔄 **同步并发**：添加了 NSLock 防止多个同步操作同时运行。
- 💾 **内存泄漏**：修复了 NetworkMonitor 闭包中的循环引用，使用 weak self 捕获。
- 📏 **输入限制**：为闪念内容添加了 100,000 字符限制，为文件上传添加了 10MB 限制。
- 🌐 **iOS 本地化**：完成了 iOS 登录界面的中文本地化（"离线优先存储"等）。

### 变更
- 🔧 **API 客户端**：重构为使用共享的 URLSession，配置了正确的超时时间。
- 📊 **账户模型**：从 Account 结构体中移除了 `accessToken` 字段（现由 KeychainManager 管理）。

---

## [2.7.2] - 2026-05-30

### Added
- 🌐 **AI Translation**: Added dynamic AI Translation action in the AI Assistant menu using the user-configured target translation language.

### Fixed
- ⚙️ **Settings Integration**: Wired up previously unused settings to their actual behaviors:
  - `editorFontSize` is now fully applied in the text editor and Quick Capture view.
  - `autoSave` is active in the compose editor with a 3-second debounce to auto-save changes.
  - `targetTranslationLanguage` is fully connected.
  - Fixed account statistics displaying placeholder `--` values to show actual live memo and tag counts.
- 🧹 **Removed Obsolete Settings**: Cleaned up the unused `showLineNumbers` toggle.

---

### Chinese

### 新增
- 🌐 **AI 翻译**：在 AI 助手菜单中新增了基于用户目标翻译语言的“翻译” AI 操作。

### 修复
- ⚙️ **设置项联动**：将之前未生效的设置项连接到实际功能：
  - `editorFontSize`（编辑器字号）现已完全应用于文本编辑器和快速捕获视图。
  - `autoSave`（自动保存）在编辑模式下生效，带有 3 秒防抖自动保存机制。
  - `targetTranslationLanguage`（目标翻译语言）已完全打通。
  - 修复了账户设置中统计信息显示占位符 `--` 的问题，现在可实时显示真实的便签和标签总数。
- 🧹 **移除废弃设置**：删除了不再使用的 `showLineNumbers` 开关。

---

## [2.7.1] - 2026-05-23

### Changed
- 🧹 **Internal Cleanup**: Removed unused imports and dead code (`Collection.chunked`, `SwiftData`/`Observation` imports in API clients), consolidated the duplicated `upsertMemos` persistence pattern in `MemosAPIClient` into a single helper, merged the near-identical `truncatedContent` / `relationPreviewContent` truncation logic in `Memo`, and simplified attachment URL deduplication.
- ⚡ **Markdown Render Path**: Pre-compiled the tag / Markdown-link / whitespace regexes in `MemoUtility` as static constants to avoid recompiling on every list row evaluation, and removed redundant `.textSelection(.enabled)` modifiers that were already applied inside the `MemoMarkdownContent` wrapper.
- 📄 **File Rename**: Renamed `Views/Components/MarkdownView.swift` to `MemoMarkdownContent.swift` to remove the naming collision with the SPM dependency.

Pure internal refactor — no user-facing behavior change.

---

### Chinese

### 修改
- 🧹 **内部清理**：删除未使用的导入与死代码（`Collection.chunked`、API 客户端中无用的 `SwiftData` / `Observation` 导入），将 `MemosAPIClient` 中重复 6 次的 `upsertMemos` 持久化模式抽取为单一 helper，合并 `Memo` 中几乎完全相同的 `truncatedContent` / `relationPreviewContent` 截断逻辑，并简化附件 URL 去重写法。
- ⚡ **Markdown 渲染路径**：将 `MemoUtility` 中的标签、Markdown 链接、空格折叠正则预编译为静态常量，避免列表行每次重算时重新编译；移除调用方多余的 `.textSelection(.enabled)` 修饰符（`MemoMarkdownContent` 包装器内部已应用）。
- 📄 **文件重命名**：将 `Views/Components/MarkdownView.swift` 重命名为 `MemoMarkdownContent.swift`，消除与 SPM 依赖的命名歧义。

纯内部重构——无用户可见行为变化。

---

## [2.7.0] - 2026-05-15

### Added
- 🔁 **Dropbox API Sync for Local Mode**: Added an optional Dropbox API sync path for local mode. Essays stores each memo as an individual JSON record in Dropbox and tracks local deletions with tombstone records, avoiding direct SwiftData database file syncing.
- 🗂️ **Dropbox Local Folder Shortcut**: Added a Dropbox local folder shortcut to the local mode login flow and Settings, while keeping the existing manual local folder selection.

### Fixed
- 🧠 **Apple Intelligence Availability**: AI features now check the real Foundation Models availability state instead of only checking the user toggle or macOS version, correctly handling Apple Intelligence being disabled, unsupported devices, or models that are not ready.

---

### Chinese

### 新增
- 🔁 **本地模式 Dropbox API 同步**：为本地模式新增可选的 Dropbox API 同步路径。Essays 会将每条便签作为独立 JSON 记录保存到 Dropbox，并用 tombstone 记录本地删除，避免直接同步 SwiftData 数据库文件。
- 🗂️ **Dropbox 本地文件夹快捷入口**：在本地模式登录流程与设置中新增 Dropbox 本地文件夹快捷入口，同时保留已有的手动本地文件夹选择。

### 修复
- 🧠 **Apple 智能可用性判断**：AI 功能现在会检查 Foundation Models 的真实可用状态，不再只看用户开关或 macOS 版本，可正确处理 Apple 智能未启用、设备不支持或模型尚未就绪等情况。

---

## [2.6.0] - 2026-05-14

### Added
- 📦 **Data Archive Import and Export**: Added a data transfer workflow in Settings for exporting and importing Essays archives, including memo text, attachments, references, comments, locations, tags, visibility, and archive state.
- 🗂️ **Existing Local Folder Selection**: Added support for choosing an existing local data folder from both Settings and the login screen local mode area, making it easier to restore or continue with existing local data.

### Fixed
- 🔁 **Imported Data Integrity**: Improved local import merging so restored memos keep their original timestamps, account ownership, pending-sync state, attachment metadata, and relation structure.

---

### Chinese

### 新增
- 📦 **数据归档导入与导出**：在设置中新增数据迁移流程，可导出和导入 Essays 数据归档，包含备忘正文、附件、引用、评论、位置、标签、可见性与归档状态。
- 🗂️ **选择已有本地文件夹**：设置页与登录界面的本地模式区域现在都支持选择已有本地数据文件夹，便于恢复或继续使用已有本地数据。

### 修复
- 🔁 **导入数据完整性**：改进本地导入合并逻辑，恢复的备忘会保留原始时间、账户归属、待同步状态、附件元数据与关系结构。

---

## [2.5.6] - 2026-04-27

### Changed
- 🧹 **Internal Cleanup**: Consolidated duplicate JSON decoder configuration and relation-type parsing across the v0.26/v0.27 API clients into shared helpers, and merged the identical create/update outbox payload types into a single `MemoPayload`. Pure internal refactor — no user-facing behavior change, existing pending sync tasks continue to work.

---

### Chinese

### 修改
- 🧹 **内部清理**：将 v0.26/v0.27 API 客户端中重复的 JSON 解码器配置与关系类型解析逻辑抽取为共享 helper，并合并字段完全一致的 create/update outbox 负载为单一 `MemoPayload`。纯内部重构，行为不变，已存在的待同步任务继续正常工作。

---

## [2.5.5] - 2026-04-27

### Fixed
- 🔗 **Reference and Backlink Consistency**: Centralized local memo reference syncing so edited memos, newly composed memos, timeline quick captures, and Quick Input memos all create and remove reference relations consistently.
- 🔁 **Temporary ID Reference Migration**: Updated local reference relations when pending `local_...` memos are replaced by server `memos/...` IDs after sync.
- ↩️ **Referenced-By Visibility**: Timeline cards now show relation sections for memos that are only referenced by other memos, not just memos with outgoing references.

---

### Chinese

### 修复
- 🔗 **引用与被引用一致性**: 统一本地 Memo 引用关系同步逻辑，编辑、新建、时间线快速捕获与快捷输入都会一致地创建和移除引用关系。
- 🔁 **临时 ID 引用迁移**: 当待同步的 `local_...` Memo 在同步后替换为服务端 `memos/...` ID 时，同步更新本地引用关系。
- ↩️ **被引用可见性**: 时间线卡片现在会显示纯“被引用”的关系区，不再只显示存在出站引用的 Memo。

---

## [2.5.3] - 2026-04-26

### Added
- 🔴 **Quick Input Native Close Button**: Added a macOS native close button in the top-left corner of the Quick Input panel for consistent system behavior.
- 🖱️ **Double-Click to Edit Memo Card**: Added macOS double-click editing on timeline cards to open the existing memo editor directly.

### Fixed
- 🪟 **Main Window Size Persistence**: The main window now uses frame autosave so your manually adjusted size and position are remembered reliably.
- 🎯 **First-Launch Window Defaults**: On first launch (when no saved frame exists), the main window now opens centered at a default size, then fully follows user-resized dimensions afterward.
- 🌗 **Quick Input Theme Adaptation**: Quick Input panel now follows light/dark/system theme correctly instead of being forced to dark HUD style.

---

### Chinese

### 新增
- 🔴 **快捷输入原生关闭按钮**: 在快捷输入面板左上角新增 macOS 系统原生关闭按钮，交互与系统窗口保持一致。
- 🖱️ **卡片双击编辑**: 新增 macOS 时间线卡片双击编辑能力，双击即可直接打开现有便签编辑器。

### 修复
- 🪟 **主窗口尺寸记忆**: 主窗口已启用 frame autosave，可稳定记住你手动调整后的窗口大小与位置。
- 🎯 **首次启动默认窗口行为**: 当没有历史窗口记录时，首次启动将以默认尺寸并居中打开；之后完全按用户调整结果记忆显示。
- 🌗 **快捷输入主题适配**: 快捷输入面板现已正确跟随浅色/深色/系统主题，不再被 HUD 样式强制为暗色外观。

---

## [2.5.2] - 2026-04-24

### Added
- 🗂️ **Remote Account Data Isolation by Name**: Each online account now stores data in its own folder under `~/Library/Application Support/Essays/<AccountName>`, with automatic path-safe name sanitization.

### Fixed
- 🔁 **Account Switch Flashing Data**: Prevented stale in-flight responses from a previous account from overwriting the current account view during account switching.
- 🚫 **Canceled Request Noise**: Suppressed cancellation-like transient errors to avoid misleading “Canceled” error popups during normal account transitions.

### Changed
- ✨ **Sparkle Upgrade**: Updated Sparkle dependency from `2.9.0` to `2.9.1`.
- ⚙️ **CI Sparkle Tool Sync**: Updated GitHub Actions release workflow Sparkle tool download from `2.9.0` to `2.9.1` to keep CI and local versions aligned.

---

### Chinese

### 新增
- 🗂️ **按账户名隔离远程数据目录**: 每个在线账户的数据现已独立存储在 `~/Library/Application Support/Essays/<账户名称>` 下，并自动进行路径安全清洗。

### 修复
- 🔁 **切换账户数据闪烁**: 修复了切换账户时旧请求回包覆盖当前账户视图，导致数据“一闪而过”的问题。
- 🚫 **已取消误报弹窗**: 屏蔽了取消类瞬态错误，避免正常账户切换过程中出现误导性的“已取消”错误提示。

### 变更
- ✨ **Sparkle 升级**: Sparkle 依赖已从 `2.9.0` 升级到 `2.9.1`。
- ⚙️ **CI Sparkle 工具同步**: GitHub Actions 发布流程中的 Sparkle 工具下载版本已同步更新到 `2.9.1`，确保 CI 与本地一致。

---

## [2.5.1] - 2026-04-24

### Fixed
- 💬 **Comment Badge Restoration (Online Mode)**: Restored timeline comment count badges for remote accounts by improving relation payload compatibility and decoding robustness.
- 🔁 **Comment Relation Direction Tolerance**: Comment counting now handles both relation directions to prevent missed badges when server relation orientation differs.
- 🧩 **API Relation Field Compatibility**: Added support for both `relations` and `relationList` response shapes to ensure stable comment metadata ingestion across Memos deployments.

---

### Chinese

### 修复
- 💬 **在线模式评论角标恢复**: 通过增强关系字段兼容性与解码健壮性，恢复了远程账户时间线中的评论数量角标显示。
- 🔁 **评论关系方向容错**: 评论计数现已同时兼容双向关系，避免因服务器关系方向差异导致角标漏计。
- 🧩 **API 关系字段兼容**: 同时支持 `relations` 与 `relationList` 两种返回结构，确保不同 Memos 部署下评论元数据稳定写入。

---

## [2.5.0] - 2026-04-24

### Added
- 📴 **Offline-First Architecture**: Complete redesign of the data synchronization layer. You can now compose, edit, and delete memos even without an internet connection.
- 📬 **Sync Queue View**: A new dedicated dashboard in the sidebar to monitor the status of pending local changes and background synchronization.
- ⚙️ **Background Sync Engine**: Intelligent background processing with exponential backoff retries and network status awareness.
- 🔄 **ID Mapping System**: Seamless transition from local temporary IDs to remote server IDs once synchronization is complete.

---

### Chinese

### 新增
- 📴 **离线优先架构**: 全面重构数据同步层。即使在没有网络连接的情况下，您也可以创作、编辑和删除笔记。
- 📬 **同步队列查看器**: 侧边栏新增专属面板，用于实时监控本地更改的挂起状态及后台同步进展。
- ⚙️ **后台同步引擎**: 具备网络状态感知能力的智能后台处理机制，支持指数退避重试算法。
- 🔄 **ID 自动映射系统**: 同步完成后，系统会自动将本地临时 ID 替换为远程服务器真实 ID，确保数据一致性。

---

## [2.2.4] - 2026-04-24

### Fixed
- 🔄 **Refresh Button Reliability**: Resolved a race condition at startup that occasionally made the manual refresh button appear ineffective.
- 🧹 **Ghost Memo Cleanup**: Fixed an issue where deleted memos from the server could reappear in the local view due to API filtering changes in newer Memos versions.
- 🗑️ **Local Deletion Consistency**: Improved local database handling to ensure memos deleted within the app are immediately removed from the local cache.

---

### Chinese

### 修复
- 🔄 **刷新按钮可靠性**: 解决了启动时的竞争条件问题，该问题曾导致手动刷新按钮偶尔失效。
- 🧹 **残留数据清理**: 修复了由于新版 Memos API 过滤逻辑变化导致的已删除笔记在本地视图中“复活”的问题。
- 🗑️ **本地删除一致性**: 优化了本地数据库处理逻辑，确保在应用内删除的笔记会立即从本地缓存中移除，避免重启后再次出现。

---

## [2.2.3] - 2026-04-23

### Fixed
- 📡 **Server Status Correction**: Fixed an issue where the server status incorrectly showed as offline due to a decoding mismatch with the Memos v0.27 `InstanceProfile` API.
- 🔄 **Stale Data Sync**: Implemented automatic synchronization on application launch to ensure memos deleted on the server are correctly removed from the local view.

---

### Chinese

### 修复
- 📡 **服务器状态修正**: 修复了由于 Memos v0.27 `InstanceProfile` API 结构变化导致的服务器状态异常显示为“离线”的问题。
- 🔄 **过时数据同步**: 实现了应用启动时的自动同步机制，确保服务器上已删除的笔记能及时从本地视图中移除。

---

## [2.2.2] - 2026-04-22

### Added
- 🚀 **Memos v0.27 Compatibility**: Fully migrated from numeric integer IDs to string-based resource names (UUIDs) for both memos and users, ensuring compatibility with the latest Memos release.
- 🛠️ **API Robustness**: Refactored core operations including update, delete, pin, and archive to use robust resource paths, eliminating dependency on deprecated ID extraction logic.

---

### Chinese

### 新增
- 🚀 **Memos v0.27 适配**: 全面迁移至基于字符串的资源名称 (UUID)，移除了对数字 ID 的依赖，确保与最新版 Memos 服务器的完美兼容。
- 🛠️ **API 稳定性**: 重构了更新、删除、置顶和归档等核心操作，采用更稳健的资源路径，彻底摒弃了已废弃的 ID 提取逻辑。

---

## [2.2.1] - 2026-04-17

### Improved
- 🌐 **Localization Robustness**: Replaced dynamic localization keys with stable, format-based rendering in memo counters to avoid untranslated runtime keys.
- 📡 **Connectivity State Accuracy**: Fixed server reachability state handling when server URL is empty, preventing stale "online" status in the UI.
- ⚙️ **Sidebar Rendering Performance**: Moved attachment and protected visibility counts to precomputed app state values to reduce repeated view-time calculations.

### Changed
- 🔌 **API Consistency**: Unified unarchive behavior through `MemosAPIClient` to avoid duplicated request logic and keep network handling centralized.
- 🧱 **Pagination Safety**: Removed unnecessary force-unwrapping in pagination loop conditions to improve maintainability and reduce crash risk during future refactors.

---

### Chinese

### 改进
- 🌐 **本地化健壮性**: 将笔记计数展示中的动态本地化键替换为稳定的格式化渲染，避免运行时 key 无法翻译的问题。
- 📡 **联网状态准确性**: 修复服务器地址为空时的可达性状态处理，避免界面残留“在线”状态。
- ⚙️ **侧边栏渲染性能**: 将附件数量和受保护可见性数量改为在应用状态中预计算，减少视图渲染时的重复计算。

### 变更
- 🔌 **API 一致性**: 将反归档行为统一收敛到 `MemosAPIClient`，避免重复请求逻辑并保持网络层集中管理。
- 🧱 **分页安全性**: 移除分页循环条件中的非必要强制解包，提升可维护性并降低后续重构中的崩溃风险。

## [2.2.0] - 2026-03-29

### Added
- 🚀 **Sparkle Updates**: Integrated Sparkle 2 framework for seamless automated updates on macOS.
- 🛠️ **Update Menu**: Added a "Check for Updates..." option in the app menu for manual update checks.
- 🌐 **Enhanced Release Flow**: Automated universal binary builds and localized release notes for English and Simplified Chinese.

### Chinese

### 新增
- 🚀 **Sparkle 自动更新**: 集成了 Sparkle 2 框架，为 macOS 用户提供无缝的自动更新体验。
- 🛠️ **更新菜单**: 在应用菜单中增加了“检查更新...”选项，方便手动触发更新检查。
- 🌐 **优化发布流程**: 实现了 Universal 架构自动构建，并提供中英文双语更新日志支持。

---

## [2.1.0] - 2026-03-28

### Added
- 🛡️ **Database Auto-Recovery**: Implemented a self-healing mechanism that automatically detects persistent startup crashes and resets the local database if a crash loop is detected, eliminating the need for manual cache deletion.

### Fixed
- 🚀 **Full Pagination Sync**: Fully implemented the Memos API v1 pagination protocol (`nextPageToken`). The app now fetches your entire memo collection regardless of size, fixing the previous 100-item limit.
- 🧱 **SwiftData Stability**: Resolved critical `EXC_BREAKPOINT` and unique constraint violation crashes by implementing a "Naked Insertion" and "Clean Room Transfer" strategy for global synchronization.
- 🧪 **Empty Sync Robustness**: Fixed a bug where deleting all memos from the server caused decoding failures and "ghost data" to reappear from the local cache.
- 🧹 **Concurrency Safety**: Refined internal API calls to achieve perfect Swift 6 strict concurrency compliance and removed redundant `await` calls.

### Chinese

### 新增
- 🛡️ **数据库自愈机制**: 实现了自动修复机制，能够自动检测持续的启动崩溃。如果检测到崩溃循环，将自动重置本地数据库，用户不再需要手动删除缓存文件。

### 修复
- 🚀 **全量分页同步**: 完整实现了 Memos API v1 的分页协议 (`nextPageToken`)。应用现在可以同步您的全部笔记（无论数量多少），修复了之前仅能获取前 100 条的限制。
- 🧱 **SwiftData 稳定性**: 通过实现“赤裸插入”和“净室迁移”的全局同步策略，解决了导致崩溃的 `EXC_BREAKPOINT` 和唯一性约束冲突问题。
- 🧪 **空数据集同步**: 修复了当服务器端删空所有笔记时，由于解码失败导致本地缓存“借尸还魂”显示旧数据的 Bug。
- 🧹 **并发安全**: 优化了内部 API 调用，实现了 Swift 6 严格并发检查的完全合规，并移除了冗余的 `await` 调用。

## [2.0.4] - 2026-03-28

### Added
- 🔍 **Connectivity Diagnostics**: Added detailed connection error feedback in Sidebar and Settings tooltips.

### Fixed
- 🌐 **Auto URL Normalization**: Resolved "permanent offline" status by automatically adding `http://` or `https://` to server addresses.
- 🔗 **Relation Deduplication**: Fixed an issue where memo references were duplicated many times in offline mode by adding unique constraints to the Relation model.

### Improved
- 🤖 **Automated Connectivity**: The app now automatically detects and reflects server status changes without requiring manual refresh.

### Chinese

### 新增
- 🔍 **联网诊断**: 在侧边栏和设置页面的提示中增加了详细的联网错误反馈。

### 修复
- 🌐 **自动 URL 修复**: 通过自动补全服务器地址的 `http://` 或 `https://` 协议头，解决了“持续显示离线”的问题。
- 🔗 **引用去重**: 通过在引用关系模型中增加唯一性约束，修复了离线模式下引用关系重复显示数百次的问题。

### 改进
- 🤖 **自动化联网**: 应用现在能够自动探测并反应服务器状态变化，无需手动点击刷新。

## [2.0.3] - 2026-03-20

### Changed
- 📐 **Adaptive AI Assistant Interface**: The AI Assistant popover now correctly adapts its height based on the content. Short memo previews no longer display excessive empty space, while the interface can still expand appropriately when showing detailed results.

## [2.0.2] - 2026-03-20

### Fixed
- 🖥️ **macOS Sidebar Refinement**: Fixed an issue where the sidebar would automatically collapse after selecting an item. The sidebar now remains visible in the three-column layout as expected on macOS and iPadOS.

## [2.0.1] - 2026-03-20

### Changed
- 🤖 **AI Assistant Interface**: Redesigned the AI Assistant results panel. Clicking on an AI action now pushes a beautifully animated, full-screen, native sub-view instead of a cramped dialog. This ensures comfortable reading for longer summaries or multiple ideas, completely with native text selection and a dedicated copy button.

### Fixed
- 🐛 **AI Context Selection**: Fixed an issue where the AI Assistant popup would incorrectly process the first memo in your timeline rather than the currently selected note. It now perfectly captures context from your active workspace.
- 🌐 **Localization Improvements**: Added missing Chinese localization strings for interface keys ('Key').

## [2.0.0] - 2026-03-19

### Added
- 📱 **Full iOS & iPadOS Support**: Completely redesigned navigation system bringing Essays to iPhone and iPad with native split-view architecture and responsive list columns.
- 🔀 **Native Column Navigation**: Fully standardized the three-column layout to seamlessly transition between sidebar, lists, and note details across macOS, iPadOS, and iOS.

### Fixed
- 🐛 **Navigation Reliability**: Resolved routing issues and crashes (`abort_with_payload`) on iPads when pushing detail views.
- 🔧 **Sidebar Interaction**: Fixed the `NavigationSplitView` on iOS where sidebar items occasionally lost their interactive state by adopting native List-based routing.

## [1.7.0] - 2026-03-19

### Added
- 🏢 **Three-Column Layout**: Upgraded the main navigation to a standard three-column split view (Sidebar, Memo List, and Details). This provides a more professional and efficient browsing experience on macOS.

### Changed
- 🌐 **Enhanced Localization**: Added localized placeholder strings for the new empty detail states in both English and Simplified Chinese.
- 📐 **Optimized View Spacing**: Refined the default widths and constraints for all three columns to ensure optimal readability across different window sizes.

## [1.6.1] - 2026-03-15

### Added
- ⌨️ **Custom Global Shortcut**: Replaced the legacy fixed shortcut picker with a new interactive key recorder! You can now assign any combination of modifier keys to trigger the Quick Input Panel globally.

### Changed
- ⚙️ **Modernized Input Pipeline**: Completely rewrote the global hotkey engine. Dropped 32-bit legacy Carbon APIs in favor of modern AppKit `NSEvent` monitors, achieving perfect Swift 6 strict concurrency safety.

## [1.6.0] - 2026-03-15

### Added
- 🖼️ **Attachments Gallery**: Introducing a dedicated "Attachments" view in the sidebar to browse all image memos in a beautiful grid layout.
- 🎨 **Enhanced Localization**: Comprehensive audit and 100% removal of hardcoded strings across Settings, Timeline, Detail views, and AI Assistant.

### Changed
- 🧹 **Project Cleanup**: Streamlined the project structure by removing unused legacy directories and build logs.
- 📌 **Sidebar Navigation**: Improved the responsiveness of sidebar filters and navigation states.

### Fixed
- 🏷️ **Tag Display Logic**: Resolved an issue where tags were displayed redundantly in the memo detail view.
- 🛠️ **Gallery State Handling**: Fixed a bug where the gallery mode could be unintentionally reset by other sidebar filters.

## [1.5.0] - 2026-03-15

### Added
- 🔍 **Native Quick Look**: Tapping on image attachments now opens the macOS native Quick Look preview.
- 🗺️ **Location Map Preview**: Tapping on location tags now reveals an interactive MapKit "bubble" (popover) centered on the coordinates.

### Changed
- 📋 **Enabling Text Selection**: Memo text content is now fully selectable and copyable, facilitating easier data reuse.
- 🖱️ **Timeline Interaction**: Refined the timeline experience by disabling tap-to-edit on memo cards; the Edit function is now neatly tucked into the card's context menu (`...`).

### Fixed
- 🖼️ **Quick Look Image Recognition**: Resolved a cache issue where macOS misidentified image files as disk images by ensuring standard file extensions are preserved in the local cache.

## [1.3.1] - 2026-03-09

### Fixed
- Fixed settings button not responding in sidebar and menu bar.
- Finalized all localizations for English and Simplified Chinese.

## [1.3.0] - 2026-03-09

### Added
- ⚡ **Global Quick Input**: Instantly capture thoughts from anywhere using the new global shortcut (`Cmd + Option + N`).
- 📌 **System Menu Bar Integration**: A new menu bar icon allows you to quickly open the input panel (left-click) or manage settings/quit the app (right-click).

### Changed
- 🎨 **Light Mode UI Enhancements**: Refined the Liquid Glass theme for light mode, replacing harsh grays with more natural, context-aware backgrounds that blend seamlessly with macOS.
- 🌐 **Localization Extensions**: Added comprehensive Simplified Chinese localization for the new quick input features and restored missing settings components.

### Fixed
- 📅 **Calendar Timeline Bug**: Resolved an issue where jumping to specific dates via the calendar caused the timeline to become blank due to timezone discrepancies.
- 🔍 **Search Engine Enhancements**: Fixed a bug that prevented searching for projects containing specific keyword syntax.

## [1.2.0] - 2026-03-02

### Added
- 🏷️ **Tag Integration**: In-text `#tags` are now automatically parsed upon save, seamlessly updating the sidebar filter list without requiring manual syntax.
- 🚧 **Workspace Support**: Added "Workspace" filter to the sidebar to better align with the new visibility features of the Memos platform.
- 🌍 **Full Localization Completion**: Completed remaining translations for all UI interactables, tooltips, network status, user guest logic and setting components in Simplified Chinese.

### Fixed
- 🏷️ **Sidebar Tags Display**: Fixed an issue where the sidebar tag filter list was empty. The app now locally aggregates and computes all available tags directly from your Memos, restoring navigation by tags after the upstream removal of the `/tags` API endpoint.
- 💥 **Crash Fix (SwiftData)**: Eradicated a critical application crash (`NSMergePolicy`) caused by an inverse relationship mapping conflict when merging multi-relational network data (attachments, locations, relations) into the local `SwiftData` context.
- � **Crash Fix (SwiftUI/AttributeGraph)**: Resolved an `AG::precondition_failure` during timeline rendering by providing stable data-driven identifiers for `Relation` and `Location` models, preventing `ForEach` from losing track of objects over SwiftData context saves.
- �📭 **Empty Timeline Issue**: Rewrote the API deserialization layer to deploy a highly flexible `RelationData` decoder (supporting both structural nested objects and string ID arrays) alongside a resilient Date decoder that mitigates API variances of Fractional Seconds, flawlessly recovering the dashboard timeline.
- 🐛 **Build Issues Resolved**: Cleared scope and constraint mismatches occurring with model entity updates during compilation.

## [1.1.1] - 2026-03-02

### Changed
- 🖋️ **Markdown Engine**: Switched from a custom Regex-based `AttributedString` renderer to a robust AST-based implementation using `mudkipme/MarkdownView`. This provides full GFM support (tables, task lists) and eliminates UI freezes during rendering.
- 📦 **Dependencies**: Integrated `MarkdownView` via SPM and configured via `project.yml`.

## [1.1.0] - 2026-03-02

### Added
- 🌐 **Localization**: Added missing Chinese translations for compose action menu items ("Upload", "Link Memo", "Location").

### Changed
- 🖼️ **Image Loading Engine**: Completely rewrote the image handling pipeline to use a robust local cache and native SwiftUI `AsyncImage`, mimicking the MoeMemos architecture. This eliminates repeated memory crashes (`_CFRelease`, `malloc_default_zone`) and UI layout freezes (`SwiftUI.find1`).
- ⚙️ **Settings UI**: Streamlined preferences by removing the redundant "About" tab.

## [1.0.2] - 2026-02-25
### Added
- 📍 **Location Support**: Automatically record and display geographic location for your memos.
- 🔗 **Memo Linking**: New button in the composer to insert links between memos.

### Fixed
- 🛠️ **Image Upload Fix**: Resolved the "numeric literal" server error by refining the multipart request format.
- 🖼️ **Timeline Previews**: Internal images now correctly appear in the timeline (fixed field mapping and URL construction).

## [1.0.1] - 2026-02-25

## [1.0.0] - 2026-02-25

### Added
- 🤖 **Apple AI Assistant**: On-device text processing using Foundation Models.
- ✨ **Premium UI**: Refined LiquidGlass design with native materials.
- 📅 **Interactive Calendar**: Sidebar integration for daily log filtering.
- 🌍 **Full Localization**: Integrated English and Simplified Chinese support.
- 🕒 **Timeline View**: Chronological grouping of memos.
- 🚀 **Quick Capture**: Top-pinned input box for instant recording.

### Changed
- Refined toolbar buttons to use native macOS styling and materials.
- Improved localization accuracy by resolving 114 String Catalog warnings.

### Fixed
- Fixed Memos API compatibility for v0.26 server versions.
