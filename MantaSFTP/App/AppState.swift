//
//  AppState.swift
//  MantaSFTP
//
//  全局应用状态。用 @Observable(macOS 14+)而非 ObservableObject,
//  让 SwiftUI 按属性粒度精确订阅,避免传输进度高频更新牵连整树重算。
//
//  持有:连接列表、传输队列、当前活动连接、全局错误 toast、连接测试状态。
//  凭据:密码/passphrase 通过 Keychain 存取,不在内存中长期持有。
//

import SwiftUI

/// 连接测试状态。
public enum ConnectionTestStatus: Equatable {
    case untested       // 未测试
    case testing        // 测试中
    case passed         // 测试通过
    case failed(String) // 测试失败(错误信息)
}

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
    public var hostKeyConfirmationHandler: ((String, String, Bool) async -> Bool)?

    /// 连接测试状态(按 connectionID)。
    public var testStatuses: [String: ConnectionTestStatus] = [:]

    /// 连接重试计数。点击"连接"按钮时 +1,
    /// BrowserView 的 .task(id:) 依赖此值,强制重新连接(即使 activeConnectionID 没变)。
    public var connectionAttempt = 0

    public init() {
        connections = ConnectionProfileStore.loadAll()
    }

    /// 触发一次强制重新连接(activeConnectionID 未变时也生效)。
    public func forceReconnect() {
        connectionAttempt += 1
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

    /// 更新已有连接配置并持久化。
    public func updateConnection(_ profile: ConnectionProfile) {
        if let index = connections.firstIndex(where: { $0.id == profile.id }) {
            connections[index] = profile
            persistConnections()
        }
    }

    /// 删除连接:清理 Keychain 凭据 + 关闭会话 + 持久化。
    public func removeConnection(_ id: String) {
        Credentials.deletePassword(for: id)
        Credentials.deletePassphrase(for: id)
        Credentials.deletePrivateKeyBookmark(for: id)

        if let profile = connections.first(where: { $0.id == id }) {
            let identity = SSHSessionPool.Identity(host: profile.host, port: profile.port, user: profile.user)
            sessionPool.invalidate(identity)
        }

        connections.removeAll { $0.id == id }
        testStatuses[id] = nil
        if activeConnectionID == id {
            activeConnectionID = nil
        }
        persistConnections()
    }

    /// 获取或创建指定连接的 SFTP 会话。
    public func session(for connectionID: String) async throws -> SFTPSession {
        guard let profile = connections.first(where: { $0.id == connectionID }) else {
            throw SFTPError.operationFailed("找不到连接配置")
        }

        let password = Credentials.loadPassword(for: connectionID)
        let passphrase = Credentials.loadPassphrase(for: connectionID)
        let credentials = Credentials(
            password: password,
            privateKeyPath: resolvePrivateKeyPath(for: profile),
            passphrase: passphrase
        )

        let session = try await sessionPool.session(
            for: profile,
            credentials: credentials,
            hostKeyConfirmation: hostKeyConfirmationHandler
        )
        return session
    }

    /// 解析私钥路径:优先用 security-scoped bookmark 还原的路径。
    /// 沙盒下 App 重启后 NSOpenPanel 选择的文件失去访问权,
    /// bookmark 还原 + startAccessingSecurityScopedResource 恢复访问。
    /// 返回 nil 表示无法访问(调用方会报认证失败)。
    private func resolvePrivateKeyPath(for profile: ConnectionProfile) -> String? {
        guard profile.authMethod == .publicKey else { return nil }
        guard let path = profile.privateKeyPath else { return nil }

        // 尝试用 bookmark 还原 URL
        if let bookmarkData = Credentials.loadPrivateKeyBookmark(for: profile.id) {
            var isStale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                // 获取安全作用域访问权(保持到 App 生命周期结束,
                // 连接池复用的会话后续还需要访问)
                _ = url.startAccessingSecurityScopedResource()
                return url.path
            }
        }

        // 无 bookmark 或还原失败:退回原始路径(可能无权限,认证会失败)
        return path
    }

    /// 测试连接(不保存,只验证能否连上)。
    /// - Parameters:
    ///   - profile: 连接配置
    ///   - password: 密码(密码认证时需要)
    ///   - passphrase: 私钥口令(公钥认证时可选)
    public func testConnection(
        profile: ConnectionProfile,
        password: String?,
        passphrase: String?
    ) async {
        let credentials = Credentials(
            password: password,
            privateKeyPath: resolvePrivateKeyPath(for: profile),
            passphrase: passphrase
        )

        // 标记测试中
        testStatuses[profile.id] = .testing

        do {
            // 创建临时会话测试连接
            // 测试时传 nil 给 hostKeyConfirmation:
            // 1. sheet 内无法弹 alert(macOS 限制),传 handler 会卡死
            // 2. 测试场景用户已在主动验证,首次信任自动放行合理
            // 3. mismatch 仍会抛错(安全考虑)
            let session = SFTPSession()
            try await session.connect(
                profile: profile,
                credentials: credentials,
                hostKeyConfirmation: nil
            )
            // 连接成功,尝试列根目录确认 SFTP 可用
            _ = try await session.list(path: profile.defaultRemotePath ?? "/")
            await session.close()
            testStatuses[profile.id] = .passed
        } catch {
            testStatuses[profile.id] = .failed(error.localizedDescription)
        }
    }

    /// 测试已保存的连接(凭据从 Keychain 读取)。
    public func testSavedConnection(_ connectionID: String) async {
        guard let profile = connections.first(where: { $0.id == connectionID }) else { return }
        let password = Credentials.loadPassword(for: connectionID)
        let passphrase = Credentials.loadPassphrase(for: connectionID)
        await testConnection(profile: profile, password: password, passphrase: passphrase)
    }

    public struct ErrorToast: Identifiable, Equatable {
        public let id = UUID()
        public let message: String
    }
}
