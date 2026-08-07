//
//  Credentials.swift
//  MantaSFTP
//
//  凭据管理。密码 / passphrase 一律进 macOS Keychain,不明文持久化。
//

import Foundation

/// 连接凭据。敏感字段通过 Keychain 存取,不进入普通持久化。
struct Credentials {
    var password: String?
    var privateKeyPath: String?
    var passphrase: String?

    /// Keychain 服务名,隔离 MantaSFTP 的凭据。
    static let keychainService = "io.manta.sftp.credentials"

    /// 从 Keychain 读取指定连接的密码。
    static func loadPassword(for connectionID: String) -> String? {
        // M4: Security framework 查询
        nil
    }

    /// 保存密码到 Keychain。
    static func savePassword(_ password: String, for connectionID: String) {
        // M4: Security framework 写入
    }

    /// 删除指定连接的密码。
    static func deletePassword(for connectionID: String) {
        // M4: Security framework 删除
    }
}
