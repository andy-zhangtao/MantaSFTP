//
//  Credentials.swift
//  MantaSFTP
//
//  凭据管理。密码 / passphrase 一律进 macOS Keychain,不明文持久化。
//
//  Keychain 结构:
//  - Service: "io.manta.sftp.credentials"
//  - Account: connectionID (密码) 或 connectionID.passphrase (私钥口令)
//  -Accessible: kSecAttrAccessibleWhenUnlocked
//

import Foundation
import Security

/// 连接凭据。敏感字段通过 Keychain 存取,不进入普通持久化。
public struct Credentials {
    public var password: String?
    public var privateKeyPath: String?
    public var passphrase: String?

    public init(password: String? = nil, privateKeyPath: String? = nil, passphrase: String? = nil) {
        self.password = password
        self.privateKeyPath = privateKeyPath
        self.passphrase = passphrase
    }

    /// Keychain 服务名,隔离 MantaSFTP 的凭据。
    public static let keychainService = "io.manta.sftp.credentials"

    // MARK: - 密码

    /// 从 Keychain 读取指定连接的密码。
    public static func loadPassword(for connectionID: String) -> String? {
        loadKeychainItem(account: connectionID)
    }

    /// 保存密码到 Keychain。先删再添,处理已存在的情况。
    public static func savePassword(_ password: String, for connectionID: String) {
        saveKeychainItem(account: connectionID, value: password)
    }

    /// 删除指定连接的密码。
    public static func deletePassword(for connectionID: String) {
        deleteKeychainItem(account: connectionID)
    }

    // MARK: - Passphrase(公钥认证私钥口令)

    /// 从 Keychain 读取指定连接的 passphrase。
    public static func loadPassphrase(for connectionID: String) -> String? {
        loadKeychainItem(account: passphraseAccount(for: connectionID))
    }

    /// 保存 passphrase 到 Keychain。
    public static func savePassphrase(_ passphrase: String, for connectionID: String) {
        saveKeychainItem(account: passphraseAccount(for: connectionID), value: passphrase)
    }

    /// 删除指定连接的 passphrase。
    public static func deletePassphrase(for connectionID: String) {
        deleteKeychainItem(account: passphraseAccount(for: connectionID))
    }

    /// passphrase 的 Keychain 账户名。
    private static func passphraseAccount(for connectionID: String) -> String {
        "\(connectionID).passphrase"
    }

    // MARK: - Private Key Security-Scoped Bookmark

    /// 保存私钥文件的 security-scoped bookmark(base64 存 Keychain)。
    /// 沙盒下 App 重启后 NSOpenPanel 选择的文件失去访问权,
    /// 必须用 bookmark 还原 URL 才能跨会话访问。
    public static func savePrivateKeyBookmark(_ bookmarkData: Data, for connectionID: String) {
        let base64 = bookmarkData.base64EncodedString()
        saveKeychainItem(account: privateKeyBookmarkAccount(for: connectionID), value: base64)
    }

    /// 读取私钥的 security-scoped bookmark。
    public static func loadPrivateKeyBookmark(for connectionID: String) -> Data? {
        guard let base64 = loadKeychainItem(account: privateKeyBookmarkAccount(for: connectionID)) else {
            return nil
        }
        return Data(base64Encoded: base64)
    }

    /// 删除私钥 bookmark。
    public static func deletePrivateKeyBookmark(for connectionID: String) {
        deleteKeychainItem(account: privateKeyBookmarkAccount(for: connectionID))
    }

    /// bookmark 的 Keychain 账户名。
    private static func privateKeyBookmarkAccount(for connectionID: String) -> String {
        "\(connectionID).privateKeyBookmark"
    }

    // MARK: - Keychain 底层操作

    /// 通用:从 Keychain 读取一个字符串。
    private static func loadKeychainItem(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        guard let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 通用:保存一个字符串到 Keychain(先删再添)。
    private static func saveKeychainItem(account: String, value: String) {
        // 先删除可能存在的旧项(忽略错误)
        deleteKeychainItem(account: account)

        let data = value.data(using: .utf8) ?? Data()
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked
        ]
        SecItemAdd(attributes as CFDictionary, nil)
    }

    /// 通用:从 Keychain 删除一个项。
    private static func deleteKeychainItem(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
