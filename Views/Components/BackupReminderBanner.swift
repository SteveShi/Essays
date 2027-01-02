import SwiftUI

/// 非阻塞式应用内备份提醒条（仅在本地模式且已解锁、满足提醒条件时展示）
struct BackupReminderBanner: View {
    let state: BackupReminderBannerState
    let onBackupNow: () -> Void
    let onSnoozeDays: (Int) -> Void
    let onOpenSettings: () -> Void

    private var accentColor: Color {
        state.level == .warning ? LiquidGlassTheme.colors.error : .orange
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: state.isError ? "exclamationmark.triangle.fill" : "clock.badge.exclamationmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(state.title)
                    .font(LiquidGlassTheme.typography.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(state.subtitle)
                    .font(LiquidGlassTheme.typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button(String(localized: "Back Up Now", comment: "Quick action on backup reminder banner")) {
                    onBackupNow()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Menu {
                    Button(String(localized: "Remind in 1 Day", comment: "Snooze backup reminder for 1 day")) {
                        onSnoozeDays(1)
                    }
                    Button(String(localized: "Remind in 3 Days", comment: "Snooze backup reminder for 3 days")) {
                        onSnoozeDays(3)
                    }
                    Divider()
                    Button(String(localized: "Backup Settings…", comment: "Open backup settings from reminder banner")) {
                        onOpenSettings()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel(String(localized: "Reminder Options", comment: "Accessibility label for backup reminder menu"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(accentColor.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(accentColor.opacity(0.28), lineWidth: 0.75)
                )
        )
    }
}
