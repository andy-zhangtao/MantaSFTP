//
//  ConnectionProfile.swift
//  MantaSFTP
//
//  连接配置(持久化到 Application Support)。
//

import Foundation

/// 一个已保存的 SFTP 连接配置。
struct ConnectionProfile: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var host: String
    var port: Int = 22
    var user: String
    var authMethod: AuthMethod
    var defaultRemotePath: String?

    enum AuthMethod: String, Codable {
        case password
        case publicKey    // 私钥路径,passphrase 进 Keychain
        case agent        // 系统 ssh-agent
    }
}
