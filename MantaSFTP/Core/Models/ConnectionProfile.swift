//
//  ConnectionProfile.swift
//  MantaSFTP
//
//  连接配置(持久化到 Application Support)。
//

import Foundation

/// 一个已保存的 SFTP 连接配置。
public struct ConnectionProfile: Identifiable, Codable, Hashable {
    public let id: String
    public var name: String
    public var host: String
    public var port: Int
    public var user: String
    public var authMethod: AuthMethod
    public var defaultRemotePath: String?

    public enum AuthMethod: String, Codable {
        case password
        case publicKey    // 私钥路径,passphrase 进 Keychain
        case agent        // 系统 ssh-agent
    }

    public init(id: String, name: String, host: String, port: Int = 22,
                user: String, authMethod: AuthMethod, defaultRemotePath: String? = nil) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
        self.user = user
        self.authMethod = authMethod
        self.defaultRemotePath = defaultRemotePath
    }
}
