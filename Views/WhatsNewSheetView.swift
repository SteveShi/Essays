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
                icon: "sidebar.leading",
                tint: .accentColor,
                title: String(localized: "Native Apple Interface", comment: "What's New feature title: Native UI"),
                description: String(localized: "Redesigned with native sidebar navigation, Inspector calendar heatmap, Dynamic Type, and cleaner reading ergonomics.", comment: "What's New feature description: Native UI")
            ),
            FeatureItem(
                icon: "lock.shield.fill",
                tint: .green,
                title: String(localized: "Hardened Credential Security", comment: "What's New feature title: Security"),
                description: String(localized: "Tokens stay exclusively in Keychain with same-origin image authorization, sanitized links, and stricter transport security.", comment: "What's New feature description: Security")
            ),
            FeatureItem(
                icon: "sparkles",
                tint: .orange,
                title: String(localized: "Memos 26.11.3 Stable Ready", comment: "What's New feature title: Memos API"),
                description: String(localized: "Full compatibility with Memos stable APIs, parent-based comments, Spaces visibility, and server-side AI tag suggestions.", comment: "What's New feature description: Memos API")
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
