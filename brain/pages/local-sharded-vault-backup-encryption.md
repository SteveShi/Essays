---
id: local-sharded-vault-backup-encryption
title: "Local Mode Multi-Vault Sharded Encryption, Sync-Safe Storage, Backup & Reminders"
category: decision
status: active
tags: [local-mode, encryption, backup, reminders, multi-vault, ios, macos]
created: "2027-01-02T18:29:25"
updated: "2027-01-02T18:29:25"
---

<!-- compiled_truth -->
### Settled Architecture Decisions
- **Storage & Encryption (Option C — Sharded Encrypted Vault)**: Local mode abandons direct SQLite (`Essays.store`) persistence in sync-prone folders and adopts a sharded file-based vault (`vault.meta` + `manifest` + `items/<id>` + content-addressed `blobs/<sha256>` + `tombstones`).
- **Runtime Query Projection**: Unlocked local vaults project metadata and text into an in-memory SwiftData `ModelContainer(isStoredInMemoryOnly: true)` so existing `@Query` views remain intact while guaranteeing zero plaintext SQLite files on disk when encrypted. Attachment binaries stay outside SwiftData as content-addressed encrypted blobs (`blobs/<sha256>.ev1`) loaded lazily with an in-memory cache purged on lock.
- **Sync-Folder Compatibility**: Because each memo is an independent shard and blobs are immutable content-addressed files, local vaults can safely reside in user-selected sync drives (iCloud Drive, Dropbox, OneDrive, Syncthing, NAS) using `NSFileCoordinator`, security-scoped bookmarks, and ubiquitous `.icloud` download triggering, with LWW + conflict-copy reconciliation instead of SQLite WAL corruption.
- **Cryptography & Key Management**: Pure Apple-native stack (`CryptoKit`, `CommonCrypto`, `Security`, `LocalAuthentication`, `Compression`, `UserNotifications`) with zero third-party crypto dependencies. Two-tier `KEK/DEK` envelope (`AES-256-GCM` + `PBKDF2-HMAC-SHA256` >= 600,000 iterations + 32B salt) plus Recovery Key slot for password reset and fast password rotation. Optional Touch ID / Face ID unlock via Keychain (`service = "com.essays.app.vault"`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, `.userPresence`).
- **Platform Parity**: macOS 15+ and iOS 17+ ship together with unified binary/shard/backup formats, platform-native folder pickers + security-scoped bookmarks, `NSFaceIDUsageDescription` on iOS, and iOS background privacy overlay.
- **Strict Privacy Mode**: Enabling encryption on a local vault immediately clears and disables plaintext `WidgetSnapshotService` updates (widget renders a locked placeholder), blocks `MemoIntents` (Shortcuts) and macOS `QuickInputPanel` writes while locked, and purges in-memory DEK, memos, and decrypted preview caches on lock/account switch/sleep/background.
- **Multi-Local-Vault Support**: Lift the single-local-account restriction (`Account.isSameAccount` compares vault `id` / canonical folder path; `accountIdentifier` uses `"local:<uuid>"` with legacy `"local"` migration compatibility). Each local vault has independent folder location, encryption state/keys, backup settings, and reminder state.
- **Backup & Reminders**: Versioned compressed backup package (`.essaysbackup`, optional/enforced encryption matching vault state), dirty-tracked auto-backup with rolling retention and Pre-Restore safety snapshots, plus layered backup reminders (in-app non-blocking banner + settings health card + opt-in privacy-safe `UNUserNotificationCenter` local notifications).


## Timeline

- time: 2027-01-02T18:29:25
  kind: decision
  summary: "Local Mode Multi-Vault Sharded Encryption, Sync-Safe Storage, Backup & Reminders"
  source: User Directive
  affects: [local-sharded-vault-backup-encryption]

- time: 2027-01-02T18:29:25
  kind: decision
  summary: "确立本地模式采用方案 C 分片加密仓库、macOS/iOS 双端同步实现、严格隐私模式及多本地仓库架构"
  source: User Directive
  affects: [local-sharded-vault-backup-encryption]
