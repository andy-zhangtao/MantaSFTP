//
//  SSHSessionPool.swift
//  MantaSFTP
//
//  连接池:按 host+port+user 复用 SSH 会话。
//
//  为什么要复用:SSH 握手 + 认证开销大,重复连接会拖垮交互体验。
//  为什么 SFTP 要独占:避免短命令 exec 与长 SFTP 传输互相阻塞。
//
//  策略:
//  - 同一身份(host+port+user)复用底层 SSH 会话。
//  - SFTP 走独占长连接(dedicated),exec 走短复用通道。
//  - 空闲超时回收。
//

import Foundation

/// 按 host+port+user 复用 SSH/SFTP 会话的连接池。
public final class SSHSessionPool: @unchecked Sendable {
    /// 连接身份。
    public struct Identity: Hashable {
        public let host: String
        public let port: Int
        public let user: String

        public init(host: String, port: Int, user: String) {
            self.host = host
            self.port = port
            self.user = user
        }
    }

    private var sessions: [Identity: SFTPSession] = [:]
    private let lock = NSLock()

    public init() {}

    /// 获取或创建指定身份的 SFTP 会话。
    /// - Parameter hostKeyConfirmation: host key 校验需要用户确认时的回调。
    public func session(
        for profile: ConnectionProfile,
        credentials: Credentials,
        hostKeyConfirmation: ((String, String, Bool) async -> Bool)?
    ) async throws -> SFTPSession {
        let id = Identity(host: profile.host, port: profile.port, user: profile.user)
        lock.lock()
        if let existing = sessions[id] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let session = SFTPSession()
        try await session.connect(
            profile: profile,
            credentials: credentials,
            hostKeyConfirmation: hostKeyConfirmation
        )

        lock.lock()
        sessions[id] = session
        lock.unlock()
        return session
    }

    /// 关闭并移除指定身份的会话。
    public func invalidate(_ id: Identity) {
        lock.lock()
        let session = sessions.removeValue(forKey: id)
        lock.unlock()
        if let session = session {
            Task { await session.close() }
        }
    }
}
