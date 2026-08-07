//
//  LibSSH2Bridge.swift
//  MantaSFTP
//
//  libssh2 C 接口 -> Swift 桥接层。
//
//  核心约束:
//  - libssh2 单会话【非线程安全】,所有调用经同一条串行队列。
//  - 阻塞调用用 withCheckedContinuation 桥成 async。
//  - 全局 libssh2_init 只调一次(进程级)。
//
//  错误模型:libssh2 返回负数表示错误,用 SFTPError 包装 errno + 消息。
//

import Foundation
import Libssh2
import Darwin

/// SFTP 引擎错误。
public enum SFTPError: Error, LocalizedError {
    case initFailed(String)
    case socketFailed(String)
    case handshakeFailed(String)
    case authFailed(String)
    case sftpInitFailed(String)
    case openFailed(String)
    case readFailed(String)
    case writeFailed(String)
    case statFailed(String)
    case operationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .initFailed(let m): return "libssh2 初始化失败: \(m)"
        case .socketFailed(let m): return "连接失败: \(m)"
        case .handshakeFailed(let m): return "SSH 握手失败: \(m)"
        case .authFailed(let m): return "认证失败: \(m)"
        case .sftpInitFailed(let m): return "SFTP 子系统初始化失败: \(m)"
        case .openFailed(let m): return "打开文件失败: \(m)"
        case .readFailed(let m): return "读取失败: \(m)"
        case .writeFailed(let m): return "写入失败: \(m)"
        case .statFailed(let m): return "获取文件信息失败: \(m)"
        case .operationFailed(let m): return "操作失败: \(m)"
        }
    }

    /// 从 libssh2 session 拿错误消息构造 SFTPError。
    static func fromSession(_ session: OpaquePointer?, errno: Int32, base: String) -> SFTPError {
        var errmsg: UnsafeMutablePointer<CChar>? = nil
        var errmsgLen: Int32 = 0
        let msg: String
        if let session = session {
            libssh2_session_last_error(session, &errmsg, &errmsgLen, 0)
            msg = errmsg.map { String(cString: $0) } ?? "errno=\(errno)"
        } else {
            msg = "errno=\(errno)"
        }
        return .operationFailed("\(base): \(msg) (errno=\(errno))")
    }
}

/// libssh2 桥接层。所有 C 调用都在内部串行队列上执行。
public final class LibSSH2Bridge: @unchecked Sendable {

    /// 串行化所有 libssh2 调用的唯一队列。
    private let queue = DispatchQueue(label: "manta.sftp.libssh2")

    /// 全局初始化标记(进程级,只 init 一次)。
    private static var initialized = false
    private static let initLock = NSLock()

    public init() {
        Self.ensureInitialized()
    }

    /// 进程级初始化 libssh2。线程安全,只调一次。
    private static func ensureInitialized() {
        initLock.lock()
        defer { initLock.unlock() }
        guard !initialized else { return }
        let rc = libssh2_init(0)
        if rc != 0 {
            // 初始化失败是致命的,但不应崩溃;记录并标记
            NSLog("libssh2_init failed: \(rc)")
        } else {
            initialized = true
        }
    }

    /// 在串行队列上执行一个操作并返回结果。
    public func perform<T>(_ block: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: block()) }
        }
    }

    /// 在串行队列上执行一个可抛错误的操作。
    public func performThrowing<T>(_ block: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    continuation.resume(returning: try block())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// 创建并连接一个 TCP socket 到 host:port,返回文件描述符。
    public func connectSocket(host: String, port: Int) async throws -> Int32 {
        try await performThrowing {
            // 解析主机
            var hints = addrinfo()
            hints.ai_family = AF_UNSPEC
            hints.ai_socktype = SOCK_STREAM
            var addrInfo: UnsafeMutablePointer<addrinfo>? = nil
            let rc = getaddrinfo(host, String(port), &hints, &addrInfo)
            if rc != 0 {
                throw SFTPError.socketFailed("无法解析主机 \(host) (rc=\(rc))")
            }
            guard let firstInfo = addrInfo else {
                throw SFTPError.socketFailed("无地址结果: \(host)")
            }
            defer { freeaddrinfo(firstInfo) }

            // 遍历地址链表尝试连接
            var current: UnsafeMutablePointer<addrinfo>? = firstInfo
            var fd: Int32 = -1
            var lastErrno: Int32 = 0

            while let info = current {
                fd = Darwin.socket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
                if fd >= 0 {
                    if Darwin.connect(fd, info.pointee.ai_addr, info.pointee.ai_addrlen) == 0 {
                        return fd  // 连接成功
                    }
                    lastErrno = errno
                    Darwin.close(fd)
                    fd = -1
                }
                current = info.pointee.ai_next
            }

            throw SFTPError.socketFailed("连接 \(host):\(port) 失败 (errno=\(lastErrno))")
        }
    }

    /// 创建一个新的 SSH session(未连接)。
    public func createSession() async throws -> OpaquePointer {
        try await performThrowing {
            guard let session = libssh2_session_init_ex(nil, nil, nil, nil) else {
                throw SFTPError.initFailed("无法创建 session")
            }
            // M2 用阻塞模式(简单可靠),非阻塞留到性能优化
            libssh2_session_set_blocking(session, 1)
            return OpaquePointer(bitPattern: Int(bitPattern: session))!
        }
    }

    /// 执行 SSH 握手。
    public func handshake(session: OpaquePointer, fd: Int32) async throws {
        try await performThrowing {
            let rc = libssh2_session_handshake(session, fd)
            if rc != 0 {
                throw SFTPError.fromSession(session, errno: rc, base: "handshake")
            }
        }
    }

    /// 密码认证。
    public func authPassword(session: OpaquePointer, username: String, password: String) async throws {
        try await performThrowing {
            let rc = libssh2_userauth_password_ex(session, username, UInt32(username.utf8.count),
                                                  password, UInt32(password.utf8.count), nil)
            if rc != 0 {
                throw SFTPError.fromSession(session, errno: rc, base: "password auth")
            }
            guard libssh2_userauth_authenticated(session) != 0 else {
                throw SFTPError.authFailed("认证未通过")
            }
        }
    }

    /// 公钥认证。
    public func authPublicKey(session: OpaquePointer, username: String,
                              publicKeyPath: String?, privateKeyPath: String,
                              passphrase: String?) async throws {
        try await performThrowing {
            let rc = libssh2_userauth_publickey_fromfile_ex(
                session, username, UInt32(username.utf8.count),
                publicKeyPath, privateKeyPath, passphrase
            )
            if rc != 0 {
                throw SFTPError.fromSession(session, errno: rc, base: "publickey auth")
            }
            guard libssh2_userauth_authenticated(session) != 0 else {
                throw SFTPError.authFailed("公钥认证未通过")
            }
        }
    }

    /// 初始化 SFTP 子系统,返回 sftp 句柄。
    public func initSFTP(session: OpaquePointer) async throws -> OpaquePointer {
        try await performThrowing {
            guard let sftp = libssh2_sftp_init(session) else {
                throw SFTPError.fromSession(session, errno: 0, base: "sftp_init")
            }
            return OpaquePointer(bitPattern: Int(bitPattern: sftp))!
        }
    }

    /// 安全关闭 session。
    public func disconnect(session: OpaquePointer) async {
        await perform {
            // SSH_DISCONNECT_BY_APPLICATION = 11
            libssh2_session_disconnect_ex(session, 11, "MantaSFTP closing", "en")
            libssh2_session_free(session)
        }
    }

    /// 关闭 SFTP 子系统。
    public func shutdownSFTP(_ sftp: OpaquePointer) async {
        await perform {
            libssh2_sftp_shutdown(sftp)
        }
    }
}
