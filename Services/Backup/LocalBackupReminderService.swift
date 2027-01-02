import Foundation
import Observation
@preconcurrency import UserNotifications

// MARK: - Reminder Models

struct LocalBackupStatus: Codable, Equatable, Sendable {
    var lastBackupAt: Date? = nil
    var lastBackupWasAutomatic: Bool = false
    var lastMutationAt: Date? = nil
    var firstUnbackedMutationAt: Date? = nil
    var mutationsSinceLastBackup: Int = 0
    var lastAutoBackupError: String? = nil
    var reminderEnabled: Bool = true
    var reminderIntervalDays: Int = 7
    var onlyRemindWhenChanged: Bool = true
    var systemNotificationEnabled: Bool = false
    var snoozedUntil: Date? = nil
}

enum BackupHealthLevel: Equatable, Sendable {
    case healthy
    case attention
    case warning
}

struct BackupReminderBannerState: Equatable, Sendable {
    let accountID: UUID
    let vaultName: String
    let level: BackupHealthLevel
    let title: String
    let subtitle: String
    let isError: Bool
}

// MARK: - Notification Delegate

final class BackupNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let identifier = response.notification.request.identifier
        if identifier.hasPrefix(LocalBackupReminderService.notificationIdentifierPrefix) {
            await MainActor.run {
                NotificationCenter.default.post(name: .openBackupSettings, object: nil)
            }
        }
    }
}

// MARK: - Local Backup Reminder Service

@MainActor
@Observable
final class LocalBackupReminderService {
    static let shared = LocalBackupReminderService()

    nonisolated static let notificationIdentifierPrefix = "com.essays.app.backupReminder."
    static let intervalOptions = [7, 14, 30]
    static let unbackedMutationThreshold = 20

    private static let statusKeyPrefix = "Essays.backupStatus."

    /// 用于触发 SwiftUI 视图响应式刷新的单调版本号
    private(set) var revision: Int = 0
    private(set) var notificationPermissionDenied: Bool = false

    private let notificationDelegate = BackupNotificationDelegate()
    private var didInstallDelegate = false

    private init() {}

    func installNotificationDelegate() {
        guard !didInstallDelegate else { return }
        didInstallDelegate = true
        UNUserNotificationCenter.current().delegate = notificationDelegate
    }

    // MARK: Persistence

    func status(for accountID: UUID) -> LocalBackupStatus {
        guard let data = UserDefaults.standard.data(forKey: Self.statusKeyPrefix + accountID.uuidString),
              let decoded = try? JSONDecoder().decode(LocalBackupStatus.self, from: data) else {
            return LocalBackupStatus()
        }
        return decoded
    }

    func updateStatus(for accountID: UUID, _ mutate: (inout LocalBackupStatus) -> Void) {
        var current = status(for: accountID)
        mutate(&current)
        if let data = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(data, forKey: Self.statusKeyPrefix + accountID.uuidString)
        }
        revision += 1
    }

    func removeStatus(for accountID: UUID) {
        UserDefaults.standard.removeObject(forKey: Self.statusKeyPrefix + accountID.uuidString)
        cancelSystemNotification(for: accountID)
        revision += 1
    }

    // MARK: Mutation & Backup Lifecycle Hooks

    func recordMutation(for account: Account, count: Int) {
        guard account.mode == .local, count > 0 else { return }
        let now = Date()
        updateStatus(for: account.id) { status in
            if status.mutationsSinceLastBackup == 0 {
                status.firstUnbackedMutationAt = now
            }
            status.mutationsSinceLastBackup += count
            status.lastMutationAt = now
        }
        LocalBackupService.shared.scheduleDebouncedAutoBackupIfNeeded(for: account)
    }

    func recordBackupSuccess(for accountID: UUID, isAutomatic: Bool) {
        let now = Date()
        updateStatus(for: accountID) { status in
            status.lastBackupAt = now
            status.lastBackupWasAutomatic = isAutomatic
            status.mutationsSinceLastBackup = 0
            status.firstUnbackedMutationAt = nil
            status.lastAutoBackupError = nil
            status.snoozedUntil = nil
        }
        if let account = AccountManager.shared.accounts.first(where: { $0.id == accountID }) {
            rescheduleSystemNotification(for: account)
        }
    }

    func recordAutoBackupFailure(for accountID: UUID, reason: String) {
        updateStatus(for: accountID) { status in
            status.lastAutoBackupError = reason
        }
    }

    func snoozeReminder(for account: Account, days: Int) {
        let until = Calendar.current.date(byAdding: .day, value: max(1, days), to: Date())
            ?? Date().addingTimeInterval(Double(max(1, days)) * 86_400)
        updateStatus(for: account.id) { status in
            status.snoozedUntil = until
        }
        rescheduleSystemNotification(for: account)
    }

    // MARK: Health & Banner Evaluation

    func healthLevel(for account: Account, memoCount: Int) -> BackupHealthLevel {
        let current = status(for: account.id)
        if current.lastAutoBackupError != nil {
            return .warning
        }
        if bannerState(for: account, memoCount: memoCount, ignoreSnooze: true) != nil {
            return .attention
        }
        return .healthy
    }

    func bannerState(
        for account: Account,
        memoCount: Int,
        ignoreSnooze: Bool = false,
        now: Date = Date()
    ) -> BackupReminderBannerState? {
        guard account.mode == .local else { return nil }
        let current = status(for: account.id)

        if !ignoreSnooze, let snoozedUntil = current.snoozedUntil, snoozedUntil > now {
            return nil
        }

        // 1. 自动备份失败异常优先提醒
        if let errorReason = current.lastAutoBackupError, !errorReason.isEmpty {
            return BackupReminderBannerState(
                accountID: account.id,
                vaultName: account.displayName,
                level: .warning,
                title: String(
                    localized: "Automatic backup failed",
                    comment: "Backup reminder banner title when auto-backup failed"
                ),
                subtitle: errorReason,
                isError: true
            )
        }

        // 2. 空仓库、未开启提醒、无变更免打扰门控
        guard memoCount > 0, current.reminderEnabled else { return nil }
        if current.onlyRemindWhenChanged && current.mutationsSinceLastBackup == 0 {
            return nil
        }

        let intervalSeconds = Double(max(1, current.reminderIntervalDays)) * 86_400

        if let lastBackup = current.lastBackupAt {
            let elapsed = now.timeIntervalSince(lastBackup)
            if elapsed >= intervalSeconds {
                let days = max(1, Int(elapsed / 86_400))
                let title = String(
                    format: String(
                        localized: "Not backed up for %lld days",
                        comment: "Backup reminder banner title when overdue"
                    ),
                    Int64(days)
                )
                let subtitle = current.mutationsSinceLastBackup > 0
                    ? String(
                        format: String(
                            localized: "%lld unbacked changes in \"%@\"",
                            comment: "Backup reminder banner subtitle with pending changes"
                        ),
                        Int64(current.mutationsSinceLastBackup),
                        account.displayName
                    )
                    : String(
                        format: String(
                            localized: "Back up \"%@\" to protect your local memos.",
                            comment: "Backup reminder banner subtitle without pending changes"
                        ),
                        account.displayName
                    )
                return BackupReminderBannerState(
                    accountID: account.id,
                    vaultName: account.displayName,
                    level: .attention,
                    title: title,
                    subtitle: subtitle,
                    isError: false
                )
            }

            if current.mutationsSinceLastBackup >= Self.unbackedMutationThreshold && elapsed >= 86_400 {
                return BackupReminderBannerState(
                    accountID: account.id,
                    vaultName: account.displayName,
                    level: .attention,
                    title: String(
                        format: String(
                            localized: "%lld changes since last backup",
                            comment: "Backup reminder banner title when mutation threshold reached"
                        ),
                        Int64(current.mutationsSinceLastBackup)
                    ),
                    subtitle: String(
                        format: String(
                            localized: "Consider creating a backup of \"%@\".",
                            comment: "Backup reminder banner subtitle for mutation threshold"
                        ),
                        account.displayName
                    ),
                    isError: false
                )
            }

            return nil
        }

        // 从未备份过：仅当达到阈值（>=20 条且超 24h）或首笔改动已超过提醒周期时才提醒
        let anchorDate = current.firstUnbackedMutationAt ?? current.lastMutationAt
        if let anchorDate {
            let elapsed = now.timeIntervalSince(anchorDate)
            if elapsed >= intervalSeconds || (current.mutationsSinceLastBackup >= Self.unbackedMutationThreshold && elapsed >= 86_400) {
                return BackupReminderBannerState(
                    accountID: account.id,
                    vaultName: account.displayName,
                    level: .attention,
                    title: String(
                        localized: "Local vault has never been backed up",
                        comment: "Backup reminder banner title when no backup exists yet"
                    ),
                    subtitle: String(
                        format: String(
                            localized: "\"%@\" has %lld memos stored only in this vault.",
                            comment: "Backup reminder banner subtitle when never backed up"
                        ),
                        account.displayName,
                        Int64(memoCount)
                    ),
                    isError: false
                )
            }
        }

        return nil
    }

    // MARK: System Local Notifications (Privacy-Safe, Opt-In)

    func setSystemNotificationEnabled(_ enabled: Bool, for account: Account) async -> Bool {
        guard account.mode == .local else { return false }

        if !enabled {
            updateStatus(for: account.id) { $0.systemNotificationEnabled = false }
            cancelSystemNotification(for: account.id)
            notificationPermissionDenied = false
            return true
        }

        installNotificationDelegate()
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            if granted {
                notificationPermissionDenied = false
                updateStatus(for: account.id) { $0.systemNotificationEnabled = true }
                rescheduleSystemNotification(for: account)
                return true
            } else {
                notificationPermissionDenied = true
                updateStatus(for: account.id) { $0.systemNotificationEnabled = false }
                cancelSystemNotification(for: account.id)
                return false
            }
        } catch {
            notificationPermissionDenied = true
            updateStatus(for: account.id) { $0.systemNotificationEnabled = false }
            return false
        }
    }

    func rescheduleSystemNotification(for account: Account) {
        guard account.mode == .local else { return }
        let current = status(for: account.id)
        let identifier = Self.notificationIdentifierPrefix + account.id.uuidString
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        guard current.reminderEnabled && current.systemNotificationEnabled else { return }

        let now = Date()
        let baseDate = current.lastBackupAt ?? now
        let intervalDays = max(1, current.reminderIntervalDays)
        var targetDate = Calendar.current.date(byAdding: .day, value: intervalDays, to: baseDate)
            ?? baseDate.addingTimeInterval(Double(intervalDays) * 86_400)

        if let snoozed = current.snoozedUntil, snoozed > targetDate {
            targetDate = snoozed
        }
        if targetDate <= now.addingTimeInterval(60) {
            targetDate = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86_400)
        }

        // 将提醒时间规整到提醒日的当地时间 20:00，避免深夜打扰
        var components = Calendar.current.dateComponents([.year, .month, .day], from: targetDate)
        components.hour = 20
        components.minute = 0

        let content = UNMutableNotificationContent()
        // 严格隐私文案：绝不暴露任何笔记内容或摘要
        content.title = String(
            localized: "Local Vault Backup Reminder",
            comment: "System notification title for backup reminder"
        )
        content.body = String(
            format: String(
                localized: "It's time to back up your local vault \"%@\".",
                comment: "Privacy-safe system notification body for backup reminder"
            ),
            account.displayName
        )
        content.sound = .default

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        center.add(request)
    }

    func cancelSystemNotification(for accountID: UUID) {
        let identifier = Self.notificationIdentifierPrefix + accountID.uuidString
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}
