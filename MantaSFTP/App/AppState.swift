//
//  AppState.swift
//  MantaSFTP
//
//  全局应用状态。用 @Observable(macOS 14+)而非 ObservableObject,
//  让 SwiftUI 按属性粒度精确订阅,避免传输进度高频更新牵连整树重算。
//
//  持有:连接列表、传输队列、当前活动连接、全局错误 toast。
//  凭据:密码/passphrase 通过 Keychain 存取,不在内存中长期持有。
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

    /// Host key 校验确认回调(由 UI 设置,connect 时调用)。
    /// 参数:host, fingerprint, isMismatch -> 返回 true 表示用户信任。
    public var hostKeyConfirmationHandler: ((String, String, Bool) async -> Bool)?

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

    /// 删除连接:清理 Keychain 凭据 + 关闭会话 + 持久化。
    public func removeConnection(_ id: String) {
        // 清理 Keychain
        Credentials.deletePassword(for: id)
        Credentials.deletePassphrase(for: id)

        // 关闭会话池中的对应会话
        if let profile = connections.first(where: { $0.id == id }) {
            let identity = SSHSessionPool.Identity(host: profile.host, port: profile.port, user: profile.user)
            sessionPool.invalidate(identity)
        }

        connections.removeAll { $0.id == id }
        if activeConnectionID == id {
            activeConnectionID = nil
        }
        persistConnections()
    }

    /// 获取或创建指定连接的 SFTP 会话。
    /// 凭据从 Keychain 读取,不在内存中长期保留。
    public func session(for connectionID: String) async throws -> SFTPSession {
        guard let profile = connections.first(where: { $0.id == connectionID }) else {
            throw SFTPError.operationFailed("找不到连接配置")
        }

        // 从 Keychain 读凭据
        let password = Credentials.loadPassword(for: connectionID)
        let passphrase = Credentials.loadPassphrase(for: connectionID)
        let credentials = Credentials(
            password: password,
            privateKeyPath: profile.privateKeyPath,
            passphrase: passphrase
        )

        let session = try await sessionPool.session(
            for: profile,
            credentials: credentials,
            hostKeyConfirmation: hostKeyConfirmationHandler
        )
        return session
    }

    public struct ErrorToast: Identifiable, Equatable {
        public let id = UUID()
        public let message: String
    }
}
