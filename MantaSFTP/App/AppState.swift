//
//  AppState.swift
//  MantaSFTP
//
//  全局应用状态。用 @Observable(macOS 14+)而非 ObservableObject,
//  让 SwiftUI 按属性粒度精确订阅,避免传输进度高频更新牵连整树重算。
//
//  持有:连接列表、传输队列、当前活动连接、全局错误 toast。
//

import SwiftUI

@Observable
public final class AppState {
    /// 所有已保存的连接配置(持久化到 Application Support)
    public var connections: [ConnectionProfile] = []

    /// 当前选中的连接 ID
    public var activeConnectionID: String?

    /// 全局传输队列
    public var transferQueue = TransferQueue()

    /// 错误 toast(M5:非阻塞滑入,3s 自动消失)
    public var errorToast: ErrorToast?

    /// 连接池(按 host+port+user 复用 SSH 会话)
    public let sessionPool = SSHSessionPool()

    /// 已连接的 SFTP 会话缓存(按 connectionID)
    public var activeSessions: [String: SFTPSession] = [:]

    public init() {
        connections = ConnectionProfileStore.loadAll()
    }

    /// 保存连接配置到磁盘。
    public func persistConnections() {
        do {
            try ConnectionProfileStore.saveAll(connections)
        } catch {
            errorToast = ErrorToast(message: "保存连接失败: \(error.localizedDescription)")
        }
    }

    /// 添加新连接并持久化。
    public func addConnection(_ profile: ConnectionProfile) {
        connections.append(profile)
        persistConnections()
    }

    /// 删除连接并持久化。
    public func removeConnection(_ id: String) {
        connections.removeAll { $0.id == id }
        if activeConnectionID == id {
            activeConnectionID = nil
        }
        activeSessions[id] = nil
        persistConnections()
    }

    /// 获取或创建指定连接的 SFTP 会话。
    public func session(for connectionID: String) async throws -> SFTPSession {
        if let existing = activeSessions[connectionID] {
            return existing
        }
        guard let profile = connections.first(where: { $0.id == connectionID }) else {
            throw SFTPError.operationFailed("找不到连接配置")
        }
        // M3: 密码从内存取(M4 换 Keychain)
        let credentials = Credentials(password: passwordStore[connectionID])
        let session = try await sessionPool.session(for: profile, credentials: credentials)
        activeSessions[connectionID] = session
        return session
    }

    /// 密码临时存储(M4 换成 Keychain)。
    public var passwordStore: [String: String] = [:]

    public struct ErrorToast: Identifiable, Equatable {
        public let id = UUID()
        public let message: String
    }
}
