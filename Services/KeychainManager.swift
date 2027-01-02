import Foundation
import LocalAuthentication
import Security

/// 安全地管理敏感凭证（访问令牌与本地加密仓库密钥）的 Keychain 存储
enum KeychainManager {
    private static let service = "com.essays.app.tokens"
    private static let vaultService = "com.essays.app.vault"

    enum KeychainError: Error {
        case itemNotFound
        case duplicateItem
        case invalidData
        case biometricAuthFailed
        case unexpectedStatus(OSStatus)
    }

    /// 保存访问令牌到 Keychain
    static func saveToken(_ token: String, for accountID: UUID) throws {
        guard let data = token.data(using: .utf8) else {
            throw KeychainError.invalidData
        }

        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID.uuidString
        ]

        // 先尝试删除已存在的项（避免因 kSecAttrAccessible 变更导致匹配失败）
        SecItemDelete(deleteQuery as CFDictionary)

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID.uuidString,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        // 添加新项
        let status = SecItemAdd(addQuery as CFDictionary, nil)

        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    /// 从 Keychain 获取访问令牌
    static func getToken(for accountID: UUID) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return nil
        }

        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }

        guard let data = result as? Data,
              let token = String(data: data, encoding: .utf8) else {
            throw KeychainError.invalidData
        }

        return token
    }

    /// 删除指定账户的访问令牌
    static func deleteToken(for accountID: UUID) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID.uuidString
        ]

        let status = SecItemDelete(query as CFDictionary)

        // errSecItemNotFound 不算错误
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    /// 删除所有访问令牌
    static func deleteAllTokens() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]

        let status = SecItemDelete(query as CFDictionary)

        // errSecItemNotFound 不算错误
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    // MARK: - Local Vault Biometric Unlock Key (DEK)

    private static let vaultBiometricFlagPrefix = "Essays.vaultBiometricEnabled."

    /// 将本地仓库 DEK 安全存入 Keychain，绑定本机解锁态与用户验证（Touch ID / Face ID / 系统密码）
    static func saveVaultKey(_ keyData: Data, for accountID: UUID) throws {
        try deleteVaultKey(for: accountID)

        var cfError: Unmanaged<CFError>?
        let accessControl = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            .userPresence,
            &cfError
        )

        var addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: vaultService,
            kSecAttrAccount as String: accountID.uuidString,
            kSecValueData as String: keyData
        ]

        if let accessControl {
            addQuery[kSecAttrAccessControl as String] = accessControl
        } else {
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        }

        var status = SecItemAdd(addQuery as CFDictionary, nil)

        // 非沙盒 / 未配置数据保护签名时，ACL 可能返回 errSecMissingEntitlement (-34018)；
        // 回退为 WhenUnlockedThisDeviceOnly 并在读取前强制执行 LAContext.evaluatePolicy。
        if status == errSecMissingEntitlement {
            let fallbackQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: vaultService,
                kSecAttrAccount as String: accountID.uuidString,
                kSecValueData as String: keyData,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            ]
            status = SecItemAdd(fallbackQuery as CFDictionary, nil)
        }

        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }

        UserDefaults.standard.set(true, forKey: vaultBiometricFlagPrefix + accountID.uuidString)
    }

    /// 静默检查是否已启用快捷生物识别解锁（不触发系统生物识别弹窗）
    static func hasVaultKey(for accountID: UUID) -> Bool {
        UserDefaults.standard.bool(forKey: vaultBiometricFlagPrefix + accountID.uuidString)
    }

    /// 通过 Touch ID / Face ID / 系统密码验证后读取本地仓库 DEK
    static func loadVaultKey(for accountID: UUID, localizedReason: String) async throws -> Data? {
        let context = LAContext()
        context.localizedReason = localizedReason

        var authError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) else {
            throw KeychainError.biometricAuthFailed
        }

        let authenticated: Bool
        do {
            authenticated = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: localizedReason
            )
        } catch {
            throw KeychainError.biometricAuthFailed
        }
        guard authenticated else {
            throw KeychainError.biometricAuthFailed
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: vaultService,
            kSecAttrAccount as String: accountID.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            UserDefaults.standard.set(false, forKey: vaultBiometricFlagPrefix + accountID.uuidString)
            return nil
        }

        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }

        guard let data = result as? Data else {
            throw KeychainError.invalidData
        }
        return data
    }

    /// 删除指定本地仓库的快捷解锁密钥
    static func deleteVaultKey(for accountID: UUID) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: vaultService,
            kSecAttrAccount as String: accountID.uuidString
        ]

        let status = SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: vaultBiometricFlagPrefix + accountID.uuidString)

        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}
