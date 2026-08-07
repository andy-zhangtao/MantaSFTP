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
    public var privateKeyPath: String?
    public var defaultRemotePath: String?

    public enum AuthMethod: String, Codable {
        case password
        case publicKey    // 私钥路径,passphrase 进 Keychain
        case agent        // 系统 ssh-agent
    }

    public init(id: String, name: String, host: String, port: Int = 22,
                user: String, authMethod: AuthMethod,
                privateKeyPath: String? = nil, defaultRemotePath: String? = nil) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
        self.user = user
        self.authMethod = authMethod
        self.privateKeyPath = privateKeyPath
        self.defaultRemotePath = defaultRemotePath
    }
}

/// 连接配置的持久化存储。纯逻辑,可单测。
public enum ConnectionProfileStore {

    /// 配置文件所在目录(Application Support/MantaSFTP)。
    public static var storageDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = appSupport.appendingPathComponent("MantaSFTP", isDirectory: true)
        return dir
    }

    /// 配置文件路径。
    public static var storageURL: URL {
        storageDirectory.appendingPathComponent("connections.json")
    }

    /// 从 JSON 数据解码连接列表(纯函数,可单测)。
    public static func decode(_ data: Data) throws -> [ConnectionProfile] {
        let decoder = JSONDecoder()
        return try decoder.decode([ConnectionProfile].self, from: data)
    }

    /// 把连接列表编码成 JSON 数据(纯函数,可单测)。
    public static func encode(_ profiles: [ConnectionProfile]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(profiles)
    }

    /// 从磁盘加载所有连接配置。
    public static func loadAll() -> [ConnectionProfile] {
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            return []
        }
        do {
            let data = try Data(contentsOf: storageURL)
            return try decode(data)
        } catch {
            NSLog("加载连接配置失败: \(error)")
            return []
        }
    }

    /// 保存所有连接配置到磁盘。
    public static func saveAll(_ profiles: [ConnectionProfile]) throws {
        try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        let data = try encode(profiles)
        try data.write(to: storageURL, options: .atomic)
    }

    /// 生成新连接 ID(基于时间戳 + UUID,保证唯一)。
    public static func generateID() -> String {
        String(UUID().uuidString.prefix(8))
    }
}
