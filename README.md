# Essays

**English** | [简体中文](README.zh-CN.md)

**Essays** is a native multiplatform SwiftUI client for self-hosted [Memos](https://usememos.com) servers and offline-first local journaling. Built with Swift 6 strict concurrency for **macOS 15+**, **iPadOS 17+**, and **iOS 17+**, it focuses on calm reading ergonomics, reliable offline workflows, and native Apple platform polish.

![Essays Timeline View in Light Mode](Website/assets/timeline.png)

## Screenshots

<p align="center">
  <img src="Website/assets/inspector-dark.png" width="49%" alt="Dark Mode with Overview Inspector and Tag Cloud" />
  <img src="Website/assets/attachments.png" width="49%" alt="Attachments Gallery" />
</p>
<p align="center">
  <img src="Website/assets/login.png" width="49%" alt="Remote and Local Mode Sign In" />
  <img src="Website/assets/settings.png" width="49%" alt="Settings Window" />
</p>

## Highlights

### Dual Mode: Local-First & Remote Memos
- **Local Mode**: Standalone offline-first SwiftData workspace with no server required. Supports custom nicknames, avatars, and selectable local data folders while automatically hiding server-only controls for a quieter interface.
- **Remote Mode**: Unified unversioned `/api/...` client compatible with Memos **v0.23+ through 26.11.3+**, including parent-based comments, **Spaces** (`SPACE`) visibility filtering, remote attachment deletion, and server-side AI tag suggestions (`POST /api/ai:suggestTags`).
- **Multi-Account & Accurate Status**: Sign in with an Access Token or Username & Password, switch or delete saved accounts from Login, Settings, or the Sidebar, and view accurate connection states (`Online`, `Auth Expired`, `Server Error`, `Server Offline`, `Offline`).
- **Offline Sync Queue**: Queue memo creations, edits, and deletions while offline and monitor background reconciliation from the Sync Queue view in remote mode.

### Native Interface & Performance
- **Adaptive Apple Layouts**: Three-column `NavigationSplitView` on macOS and iPadOS (Sidebar, Timeline, Detail) with toolbar search, collapsible mini-calendar (with quick year/month/date jump), and toggleable **Inspector** featuring an interactive 2×2 Overview grid and Tag Cloud. On iPhone, switches to a native 4-tab `TabView` (Timeline, Library, Attachments, Settings).
- **Liquid Glass Layering**: Separates crisp semantic content cards from translucent navigation chrome (native OS 26 `.glassEffect` with `.regularMaterial` and Reduce Transparency fallbacks), with Dynamic Type, VoiceOver, and Reduce Motion support.
- **Fast Virtualized Timeline**: Flattened `LazyVStack` timeline with deterministic row identities, unlimited progressive pagination, single-pass batched SwiftData card snapshots (no N+1 queries), and an `NSCache` + `ImageIO` background thumbnail pipeline paired with a SHA256 LRU disk cache.

### Capture, Media, AI & Ecosystem
- **Quick Capture**: Menu bar icon and customizable global hotkey floating panel on macOS (`⌥⌘N` by default), plus inline Quick Capture with Markdown formatting shortcuts and syntax-highlighted code blocks.
- **Rich Media & Locations**: Dedicated Attachments Gallery with native **Quick Look** previews and interactive **MapKit** location popovers.
- **On-Device Apple Intelligence** *(macOS 26+ / iOS 26+, where supported)*: Uses `FoundationModels` with isolated per-request sessions for **Summarize**, **Improve Writing**, **Expand**, **Generate Tags**, **Related Ideas**, and **Translate** — with one-click write-back (Replace Memo, Add Tags, Save as Comment). Automatically hides main-UI entry points when unavailable on the device or region.
- **Data Transfer & Export**: JSON archive export/import (optional replace mode, 100 MB cap) and batch **Markdown export** generating standalone `.md` files with YAML frontmatter, relative `attachments/`, appended comments, and `INDEX.md`.
- **Widgets & Shortcuts**: Live `EssaysWidget` (Small / Medium / Large) snapshot sync and Siri / App Intents (`Create Memo`) in both local and remote modes.
- **Updates & Localization**: Sparkle 2.x auto-updates and a native **What's New** sheet under the macOS Help menu. Full **English** and **Simplified Chinese (`zh-Hans`)** localization.

## Apple Intelligence

On **macOS 26+** and **iOS 26+** (where supported by your device and region), Essays integrates Apple's on-device `FoundationModels` with isolated per-request sessions. All text processing runs locally on your device, and main-UI entry points stay hidden automatically when unavailable.

<p align="center">
  <img src="Website/assets/ai-assistant.png" width="300" alt="Apple Intelligence Writing Assistant Panel" />
</p>

## Security & Privacy

- **Keychain-Only Credentials**: Access tokens are stored exclusively in Keychain (`AfterFirstUnlockThisDeviceOnly`) — never in plaintext `UserDefaults`.
- **Same-Origin Auth**: Authorization headers are sent only to matching origin (`scheme`, `host`, `port`) endpoints and stripped on cross-host redirects for both API and image requests.
- **Hardened Transport & Imports**: Non-HTTP(S) attachment links (such as `file://`) are blocked, ATS is scoped to `NSAllowsLocalNetworking` with TLS 1.2+, and image/archive size limits are enforced (25 MB image / 100 MB archive).
- **Private by Default**: Remote mode connects directly to your self-hosted Memos instance, and Apple Intelligence runs entirely on-device.

## Requirements

- **macOS** 15.0 or later / **iOS & iPadOS** 17.0 or later
- **Apple Intelligence features**: macOS 26.0+ or iOS 26.0+ on eligible devices/regions
- **Optional server**: Memos v0.23+ (recommended: 26.11.3+)

## Installation

### Direct Download
Download the latest `.dmg` or `.app` from the [Releases](https://github.com/SteveShi/Essays/releases) page.

### Homebrew
```bash
brew tap SteveShi/tap
brew install --cask essays
```

### Build from Source
1. Clone the repository.
2. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
3. Run `xcodegen generate` in the project root.
4. Open `Essays.xcodeproj` and build/run the `Essays` (macOS) or `EssaysiOS` scheme.

## Configuration

On first launch, choose either:
- **Local Mode**: Select a local folder and start writing immediately offline.
- **Remote Mode**: Enter your Memos **Server URL** (e.g., `https://your-memos-server.com`) and sign in with an **Access Token** or **Username & Password**.

## License

This project is licensed under the [Mozilla Public License 2.0](LICENSE).
