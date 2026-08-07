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
final class SSHSessionPool: @unchecked Sendable {
    /// 连接身份。
    struct Identity: Hashable {
        let host: String
        let port: Int
        let user: String
    }

    private var sessions: [Identity: SFTPSession] = [:]
    private let lock = NSLock()

    /// 获取或创建指定身份的 SFTP 会话。
    func session(for profile: ConnectionProfile, credentials: Credentials) async throws -> SFTPSession {
        let id = Identity(host: profile.host, port: profile.port, user: profile.user)
        lock.lock()
        if let existing = sessions[id] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let session = SFTPSession()
        try await session.connect(profile: profile, credentials: credentials)

        lock.lock()
        sessions[id] = session
        lock.unlock()
        return session
    }

    /// 关闭并移除指定身份的会话。
    func invalidate(_ id: Identity) {
        lock.lock()
        sessions[id] = nil
        lock.unlock()
        // M2: 优雅关闭底层 libssh2 会话
    }
}
