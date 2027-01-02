import LocalAuthentication
import SwiftUI

/// 严格隐私模式锁屏覆盖视图（macOS / iOS 双端通用）
struct VaultLockView: View {
    @Environment(AppState.self) private var appState
    private var vaultSession: VaultSessionManager { VaultSessionManager.shared }

    @State private var password: String = ""
    @State private var recoveryKeyInput: String = ""
    @State private var newPassword: String = ""
    @State private var confirmNewPassword: String = ""
    @State private var isUsingRecoveryMode: Bool = false
    @State private var rotatedRecoveryKey: String?
    @State private var errorMessage: String?
    @State private var isUnlocking: Bool = false
    @State private var didAttemptAutoBiometrics: Bool = false

    private var vaultName: String {
        vaultSession.activeAccount?.displayName
            ?? String(localized: "Local Vault", comment: "Fallback locked vault title")
    }

    private var biometricIconName: String {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        switch context.biometryType {
        case .faceID:
            return "faceid"
        case .opticID:
            return "opticid"
        default:
            return "touchid"
        }
    }

    private var otherAccounts: [Account] {
        let activeID = AccountManager.shared.activeAccountID
        return AccountManager.shared.accounts.filter { $0.id != activeID }
    }

    var body: some View {
        ZStack {
            LiquidGlassTheme.colors.background
                .ignoresSafeArea()

            VStack(spacing: 22) {
                Spacer(minLength: 20)

                VStack(spacing: 10) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 46, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)

                    Text(vaultName)
                        .font(LiquidGlassTheme.typography.title2.weight(.semibold))

                    Text(
                        String(
                            localized: "This local vault is encrypted. Unlock to access your memos.",
                            comment: "Subtitle on locked local vault screen"
                        )
                    )
                    .font(LiquidGlassTheme.typography.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }

                if let rotatedRecoveryKey {
                    rotatedRecoveryKeyCard(rotatedRecoveryKey)
                } else if isUsingRecoveryMode {
                    recoveryResetForm
                } else {
                    passwordUnlockForm
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(LiquidGlassTheme.typography.footnote)
                        .foregroundStyle(LiquidGlassTheme.colors.error)
                        .multilineTextAlignment(.center)
                }

                if !otherAccounts.isEmpty {
                    Divider()
                        .frame(maxWidth: 320)

                    Menu {
                        ForEach(otherAccounts) { account in
                            Button {
                                appState.switchToAccount(account)
                            } label: {
                                Label(
                                    account.displayName,
                                    systemImage: account.mode == .local
                                        ? (account.isVaultEncrypted ? "lock.fill" : "internaldrive")
                                        : "globe"
                                )
                            }
                        }
                    } label: {
                        Label(
                            String(localized: "Switch Account / Vault", comment: "Button on lock screen to switch to another account"),
                            systemImage: "arrow.left.arrow.right"
                        )
                        .font(LiquidGlassTheme.typography.footnote)
                    }
                    .buttonStyle(.borderless)
                }

                Spacer(minLength: 20)
            }
            .padding(28)
            .frame(maxWidth: 420)
        }
        .task {
            guard !didAttemptAutoBiometrics,
                  vaultSession.isBiometricUnlockEnabledForActiveVault else { return }
            didAttemptAutoBiometrics = true
            await triggerBiometricUnlock()
        }
    }

    private var passwordUnlockForm: some View {
        VStack(spacing: 12) {
            SecureField(
                String(localized: "Vault Password", comment: "Placeholder for encrypted vault password"),
                text: $password
            )
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                unlockWithPassword()
            }

            HStack(spacing: 10) {
                Button {
                    unlockWithPassword()
                } label: {
                    if isUnlocking {
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                    } else {
                        Text(String(localized: "Unlock Vault", comment: "Button to unlock encrypted local vault"))
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(password.isEmpty || isUnlocking)

                if vaultSession.isBiometricUnlockEnabledForActiveVault {
                    Button {
                        Task {
                            await triggerBiometricUnlock()
                        }
                    } label: {
                        Image(systemName: biometricIconName)
                            .font(.title3)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isUnlocking)
                    .accessibilityLabel(
                        String(localized: "Unlock with Biometrics", comment: "Accessibility label for biometric unlock button")
                    )
                }
            }

            Button {
                errorMessage = nil
                isUsingRecoveryMode = true
            } label: {
                Text(String(localized: "Forgot password? Use Recovery Key", comment: "Link to unlock using recovery key"))
                    .font(LiquidGlassTheme.typography.footnote)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
        }
    }

    private var recoveryResetForm: some View {
        VStack(spacing: 12) {
            TextField(
                String(localized: "Recovery Key (XXXX-XXXX-…)", comment: "Placeholder for recovery key input"),
                text: $recoveryKeyInput
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(.body, design: .monospaced))
            #if os(iOS)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            #endif

            SecureField(
                String(localized: "New Password (at least 6 characters)", comment: "Placeholder for new password during recovery"),
                text: $newPassword
            )
            .textFieldStyle(.roundedBorder)

            SecureField(
                String(localized: "Confirm New Password", comment: "Placeholder to confirm new password during recovery"),
                text: $confirmNewPassword
            )
            .textFieldStyle(.roundedBorder)

            HStack(spacing: 10) {
                Button(String(localized: "Back", comment: "Back button")) {
                    errorMessage = nil
                    isUsingRecoveryMode = false
                }
                .buttonStyle(.bordered)

                Button {
                    resetWithRecoveryKey()
                } label: {
                    Text(String(localized: "Reset Password & Unlock", comment: "Button to reset password with recovery key"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(recoveryKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || newPassword.count < 6 || newPassword != confirmNewPassword || isUnlocking)
            }
        }
    }

    private func rotatedRecoveryKeyCard(_ key: String) -> some View {
        VStack(spacing: 12) {
            Text(
                String(
                    localized: "Password reset succeeded. Save your new recovery key — the previous key is no longer valid.",
                    comment: "Instruction after password reset rotated the recovery key"
                )
            )
            .font(LiquidGlassTheme.typography.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)

            Text(key)
                .font(.system(.callout, design: .monospaced).weight(.semibold))
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(LiquidGlassTheme.colors.tertiaryBackground)
                )

            HStack(spacing: 10) {
                Button(String(localized: "Copy Key", comment: "Button to copy recovery key")) {
                    #if os(macOS)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(key, forType: .string)
                    #else
                    UIPasteboard.general.string = key
                    #endif
                }
                .buttonStyle(.bordered)

                Button(String(localized: "Continue to Vault", comment: "Button to enter unlocked vault after saving recovery key")) {
                    rotatedRecoveryKey = nil
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func unlockWithPassword() {
        guard !password.isEmpty else { return }
        isUnlocking = true
        errorMessage = nil
        let candidate = password
        do {
            try vaultSession.unlockWithPassword(candidate)
            password = ""
        } catch {
            errorMessage = error.localizedDescription
        }
        isUnlocking = false
    }

    private func triggerBiometricUnlock() async {
        isUnlocking = true
        errorMessage = nil
        do {
            try await vaultSession.unlockWithBiometrics()
            password = ""
        } catch {
            // 生物识别取消或失败时保持留在密码输入框，仅提示用户可改用密码
            errorMessage = String(
                localized: "Biometric unlock was canceled or unavailable. Enter your vault password.",
                comment: "Fallback notice when biometric unlock fails"
            )
        }
        isUnlocking = false
    }

    private func resetWithRecoveryKey() {
        guard newPassword.count >= 6, newPassword == confirmNewPassword else { return }
        isUnlocking = true
        errorMessage = nil
        do {
            let nextKey = try vaultSession.resetPasswordWithRecoveryKey(
                recoveryKeyInput,
                newPassword: newPassword
            )
            recoveryKeyInput = ""
            newPassword = ""
            confirmNewPassword = ""
            isUsingRecoveryMode = false
            rotatedRecoveryKey = nextKey
        } catch {
            errorMessage = error.localizedDescription
        }
        isUnlocking = false
    }
}
