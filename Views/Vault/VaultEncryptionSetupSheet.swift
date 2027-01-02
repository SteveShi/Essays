import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

enum VaultEncryptionSheetMode: Identifiable {
    case enable
    case changePassword
    case regenerateRecoveryKey
    case disable

    var id: String {
        switch self {
        case .enable: return "enable"
        case .changePassword: return "changePassword"
        case .regenerateRecoveryKey: return "regenerateRecoveryKey"
        case .disable: return "disable"
        }
    }
}

/// 本地仓库加密配置向导（启用加密 / 修改主密码 / 重置恢复密钥 / 关闭加密）
struct VaultEncryptionSetupSheet: View {
    let mode: VaultEncryptionSheetMode
    let onCompleted: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var currentPassword: String = ""
    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""
    @State private var enableBiometrics: Bool = true
    @State private var generatedRecoveryKey: String?
    @State private var didConfirmSavedRecoveryKey: Bool = false
    @State private var didCopyKey: Bool = false
    @State private var isProcessing: Bool = false
    @State private var errorMessage: String?

    private var title: String {
        switch mode {
        case .enable:
            return String(localized: "Encrypt Local Vault", comment: "Sheet title to enable local vault encryption")
        case .changePassword:
            return String(localized: "Change Vault Password", comment: "Sheet title to change vault password")
        case .regenerateRecoveryKey:
            return String(localized: "Regenerate Recovery Key", comment: "Sheet title to regenerate vault recovery key")
        case .disable:
            return String(localized: "Turn Off Vault Encryption", comment: "Sheet title to disable vault encryption")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let recoveryKey = generatedRecoveryKey {
                    recoveryKeyDisplaySection(recoveryKey)
                } else {
                    inputSection
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(LiquidGlassTheme.colors.error)
                            .font(LiquidGlassTheme.typography.footnote)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if generatedRecoveryKey == nil {
                        Button(String(localized: "Cancel", comment: "Cancel button")) {
                            dismiss()
                        }
                        .disabled(isProcessing)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if generatedRecoveryKey != nil {
                        Button(String(localized: "Done", comment: "Done button after saving recovery key")) {
                            onCompleted(
                                mode == .enable
                                    ? String(localized: "Vault encryption enabled.", comment: "Status after enabling vault encryption")
                                    : String(localized: "Recovery key regenerated.", comment: "Status after regenerating recovery key")
                            )
                            dismiss()
                        }
                        .disabled(!didConfirmSavedRecoveryKey)
                    } else {
                        Button(confirmButtonTitle) {
                            performAction()
                        }
                        .disabled(!canSubmit || isProcessing)
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 340)
        #endif
    }

    private var confirmButtonTitle: String {
        switch mode {
        case .enable:
            return String(localized: "Encrypt", comment: "Confirm button to enable encryption")
        case .changePassword:
            return String(localized: "Update Password", comment: "Confirm button to update vault password")
        case .regenerateRecoveryKey:
            return String(localized: "Generate", comment: "Confirm button to regenerate recovery key")
        case .disable:
            return String(localized: "Decrypt Vault", comment: "Confirm button to turn off vault encryption")
        }
    }

    private var canSubmit: Bool {
        switch mode {
        case .enable:
            return newPassword.count >= 6 && newPassword == confirmPassword
        case .changePassword:
            return !currentPassword.isEmpty && newPassword.count >= 6 && newPassword == confirmPassword
        case .regenerateRecoveryKey, .disable:
            return !currentPassword.isEmpty
        }
    }

    @ViewBuilder
    private var inputSection: some View {
        switch mode {
        case .enable:
            Section {
                SecureField(
                    String(localized: "Master Password (min 6 characters)", comment: "Master password field placeholder"),
                    text: $newPassword
                )
                SecureField(
                    String(localized: "Confirm Password", comment: "Confirm password field placeholder"),
                    text: $confirmPassword
                )
                Toggle(
                    String(localized: "Allow Touch ID / Face ID unlock", comment: "Toggle to store DEK in biometric Keychain"),
                    isOn: $enableBiometrics
                )
            } footer: {
                Text(
                    String(
                        localized: "All memos, attachments, and tombstones in this local vault will be encrypted with AES-256-GCM. Strict privacy mode will clear Widget previews and require unlocking before Shortcuts or Quick Input can write. If you forget your password and lose your recovery key, your data cannot be recovered.",
                        comment: "Warning footer when enabling local vault encryption"
                    )
                )
            }

        case .changePassword:
            Section {
                SecureField(
                    String(localized: "Current Password", comment: "Current vault password field"),
                    text: $currentPassword
                )
                SecureField(
                    String(localized: "New Password (min 6 characters)", comment: "New vault password field"),
                    text: $newPassword
                )
                SecureField(
                    String(localized: "Confirm New Password", comment: "Confirm new vault password field"),
                    text: $confirmPassword
                )
            } footer: {
                Text(
                    String(
                        localized: "Only the vault key wrapper is re-encrypted; your memos and attachments stay intact.",
                        comment: "Explanation that password rotation re-wraps DEK quickly"
                    )
                )
            }

        case .regenerateRecoveryKey:
            Section {
                SecureField(
                    String(localized: "Current Password", comment: "Current vault password field"),
                    text: $currentPassword
                )
            } footer: {
                Text(
                    String(
                        localized: "Generating a new recovery key immediately invalidates any previously saved recovery key.",
                        comment: "Warning when regenerating recovery key"
                    )
                )
            }

        case .disable:
            Section {
                SecureField(
                    String(localized: "Current Password", comment: "Current vault password field"),
                    text: $currentPassword
                )
            } footer: {
                Text(
                    String(
                        localized: "Turning off encryption will rewrite all memos and attachments in this vault as unencrypted shards on disk.",
                        comment: "Warning when turning off vault encryption"
                    )
                )
            }
        }
    }

    private func recoveryKeyDisplaySection(_ key: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Label(
                    String(localized: "Save Your Recovery Key Now", comment: "Heading for generated recovery key"),
                    systemImage: "key.fill"
                )
                .font(LiquidGlassTheme.typography.headline)

                Text(
                    String(
                        localized: "Store this key offline (for example in a password manager or printed paper). It is the only way to regain access if you forget your vault password.",
                        comment: "Instruction to store recovery key safely"
                    )
                )
                .font(LiquidGlassTheme.typography.footnote)
                .foregroundStyle(.secondary)

                Text(key)
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(LiquidGlassTheme.colors.tertiaryBackground)
                    )

                Button {
                    #if os(macOS)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(key, forType: .string)
                    #else
                    UIPasteboard.general.string = key
                    #endif
                    didCopyKey = true
                } label: {
                    Label(
                        didCopyKey
                            ? String(localized: "Copied to Clipboard", comment: "Button label after copying recovery key")
                            : String(localized: "Copy Recovery Key", comment: "Button label to copy recovery key"),
                        systemImage: didCopyKey ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(.bordered)

                Toggle(
                    String(localized: "I have saved this recovery key in a safe place", comment: "Checkbox confirming user saved recovery key"),
                    isOn: $didConfirmSavedRecoveryKey
                )
            }
            .padding(.vertical, 4)
        }
    }

    private func performAction() {
        isProcessing = true
        errorMessage = nil

        do {
            switch mode {
            case .enable:
                let key = try VaultSessionManager.shared.enableEncryption(
                    password: newPassword,
                    enableBiometrics: enableBiometrics
                )
                generatedRecoveryKey = key

            case .changePassword:
                try VaultSessionManager.shared.changePassword(
                    currentPassword: currentPassword,
                    newPassword: newPassword
                )
                onCompleted(String(localized: "Vault password updated.", comment: "Status after changing vault password"))
                dismiss()

            case .regenerateRecoveryKey:
                let key = try VaultSessionManager.shared.regenerateRecoveryKey(currentPassword: currentPassword)
                generatedRecoveryKey = key

            case .disable:
                try VaultSessionManager.shared.disableEncryption(currentPassword: currentPassword)
                onCompleted(String(localized: "Vault encryption turned off.", comment: "Status after disabling vault encryption"))
                dismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isProcessing = false
    }
}
