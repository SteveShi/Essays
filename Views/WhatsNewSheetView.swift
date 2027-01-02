import SwiftUI

struct WhatsNewSheetView: View {
    @Environment(\.dismiss) private var dismiss

    private struct FeatureItem: Identifiable {
        let id = UUID()
        let icon: String
        let tint: Color
        let title: String
        let description: String
    }

    private var features: [FeatureItem] {
        [
            FeatureItem(
                icon: "lock.shield.fill",
                tint: .green,
                title: String(localized: "Sharded Encrypted Local Vaults", comment: "What's New feature title: Encrypted Local Vaults"),
                description: String(localized: "Encrypt local vaults with AES-256-GCM, recovery keys, Touch ID / Face ID, strict privacy lock mode, and safe cloud sync folder storage.", comment: "What's New feature description: Encrypted Local Vaults")
            ),
            FeatureItem(
                icon: "externaldrive.badge.timemachine",
                tint: .accentColor,
                title: String(localized: "Encrypted Backups & Smart Reminders", comment: "What's New feature title: Backups & Reminders"),
                description: String(localized: "Create compressed .essaysbackup snapshots with automatic rolling retention, Pre-Restore safety backups, integrity checks, and quiet reminders.", comment: "What's New feature description: Backups & Reminders")
            ),
            FeatureItem(
                icon: "folder.badge.person.crop",
                tint: .orange,
                title: String(localized: "Multiple Local Vaults on Mac & iOS", comment: "What's New feature title: Multi-Local Vaults"),
                description: String(localized: "Organize Personal, Work, or Journal notebooks in separate local vaults with independent folders, encryption, and backup schedules.", comment: "What's New feature description: Multi-Local Vaults")
            )
        ]
    }

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Image(systemName: "pencil.and.outline")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)

                Text(String(localized: "What's New in Essays", comment: "What's New sheet title"))
                    .font(LiquidGlassTheme.typography.title)

                if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                    Text(String(localized: "Version \(version)", comment: "App version subtitle in What's New"))
                        .font(LiquidGlassTheme.typography.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 18) {
                ForEach(features) { feature in
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: feature.icon)
                            .font(.title2)
                            .foregroundStyle(feature.tint)
                            .frame(width: 32, alignment: .center)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(feature.title)
                                .font(LiquidGlassTheme.typography.headline)
                            Text(feature.description)
                                .font(LiquidGlassTheme.typography.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 0)

            Button {
                dismiss()
            } label: {
                Text(String(localized: "Continue", comment: "Dismiss button for What's New sheet"))
                    .frame(minWidth: 140)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(28)
        #if os(macOS)
        .frame(width: 460, height: 420)
        #endif
    }
}
