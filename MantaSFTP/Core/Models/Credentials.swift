//
//  Credentials.swift
//  MantaSFTP
//
//  凭据管理。密码 / passphrase 一律进 macOS Keychain,不明文持久化。
//

import Foundation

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

    /// 从 Keychain 读取指定连接的密码。
    public static func loadPassword(for connectionID: String) -> String? {
        // M4: Security framework 查询
        nil
    }

    /// 保存密码到 Keychain。
    public static func savePassword(_ password: String, for connectionID: String) {
        // M4: Security framework 写入
    }

    /// 删除指定连接的密码。
    public static func deletePassword(for connectionID: String) {
        // M4: Security framework 删除
    }
}
