//
//  SFTPSession.swift
//  MantaSFTP
//
//  SFTP 会话:连接 / 认证 / SFTP 子系统 / 文件操作。
//
//  分层:
//  - 纯逻辑(解析/路径/状态机)已抽到 SFTPAttributes/SFTPPath,可单测。
//  - 本类是编排 libssh2 调用的 I/O 薄层,靠手动连真实服务器验证。
//
//  线程模型:所有 libssh2 调用经 LibSSH2Bridge 的串行队列。
//  阻塞模式:M2 用阻塞(简单可靠),非阻塞+EAGAIN 留到性能优化。
//

import Foundation
import Libssh2

/// 一个已建立的 SFTP 会话。I/O 层,不单测,靠手动验证。
public final class SFTPSession: @unchecked Sendable {

    private let bridge = LibSSH2Bridge()
    private var session: OpaquePointer?
    private var sftp: OpaquePointer?
    private var fd: Int32 = -1

    /// 传输块大小(32KB,libssh2 推荐范围)。
    private let chunkSize: Int = 32 * 1024

    // MARK: - 连接与认证

    /// 连接并认证。
    public func connect(profile: ConnectionProfile, credentials: Credentials) async throws {
        // 1. TCP 连接
        fd = try await bridge.connectSocket(host: profile.host, port: profile.port)

        // 2. 创建 session
        session = try await bridge.createSession()

        // 3. SSH 握手
        try await bridge.handshake(session: session!, fd: fd)

        // 4. host key 校验(首次信任策略,M4 补完整交互)
        // M2: 先放行,完整 known_hosts 校验在 M4

        // 5. 认证
        switch profile.authMethod {
        case .password:
            guard let password = credentials.password else {
                throw SFTPError.authFailed("未提供密码")
            }
            try await bridge.authPassword(session: session!, username: profile.user, password: password)
        case .publicKey:
            guard let keyPath = credentials.privateKeyPath else {
                throw SFTPError.authFailed("未提供私钥路径")
            }
            try await bridge.authPublicKey(session: session!, username: profile.user,
                                           publicKeyPath: nil, privateKeyPath: keyPath,
                                           passphrase: credentials.passphrase)
        case .agent:
            // M4 实现 ssh-agent 认证
            throw SFTPError.authFailed("ssh-agent 认证待实现(M4)")
        }

        // 6. 初始化 SFTP 子系统
        sftp = try await bridge.initSFTP(session: session!)
    }

    // MARK: - 文件操作

    /// 列举目录条目。
    public func list(path: String) async throws -> [RemoteEntry] {
        guard let sftp = sftp else { throw SFTPError.sftpInitFailed("SFTP 未初始化") }

        return try await bridge.performThrowing {
            // 打开目录(libssh2_sftp_opendir 是宏,用原始 open_ex + OPENDIR)
            guard let handle = libssh2_sftp_open_ex(sftp, path, UInt32(path.utf8.count),
                                                     0, 0, Int32(LIBSSH2_SFTP_OPENDIR)) else {
                throw SFTPError.openFailed("无法打开目录 \(path)")
            }
            defer { libssh2_sftp_close_handle(handle) }

            var entries: [RemoteEntry] = []
            var nameBuf = [CChar](repeating: 0, count: 512)
            var longBuf = [CChar](repeating: 0, count: 1024)
            var attrs = LIBSSH2_SFTP_ATTRIBUTES()

            while true {
                let rc = nameBuf.withUnsafeMutableBufferPointer { namePtr in
                    longBuf.withUnsafeMutableBufferPointer { longPtr in
                        libssh2_sftp_readdir_ex(handle,
                                                namePtr.baseAddress, namePtr.count,
                                                longPtr.baseAddress, longPtr.count,
                                                &attrs)
                    }
                }

                if rc == 0 { break }  // 目录读完
                if rc < 0 {
                    throw SFTPError.readFailed("读取目录失败 (rc=\(rc))")
                }

                let name = String(cString: nameBuf)
                // 跳过 . 和 ..
                if name == "." || name == ".." { continue }

                let values = self.attributeValues(from: attrs)
                let entry = SFTPAttributesParser.makeRemoteEntry(name: name, parentPath: path, values: values)
                entries.append(entry)
            }

            return entries
        }
    }

    /// 远端文件属性(用于断点续传的 mtime:size 乐观锁)。
    public func stat(path: String) async throws -> RemoteFileStat {
        guard let sftp = sftp else { throw SFTPError.sftpInitFailed("SFTP 未初始化") }

        return try await bridge.performThrowing {
            var attrs = LIBSSH2_SFTP_ATTRIBUTES()
            let rc = libssh2_sftp_stat_ex(sftp, path, UInt32(path.utf8.count),
                                          Int32(LIBSSH2_SFTP_STAT), &attrs)
            if rc != 0 {
                throw SFTPError.statFailed("stat 失败: \(path) (rc=\(rc))")
            }
            let values = self.attributeValues(from: attrs)
            return SFTPAttributesParser.makeFileStat(values)
        }
    }

    /// 上传本地文件,带进度回调与断点续传 offset。
    /// - Parameter progress: 返回 false 中止传输。
    public func upload(
        local: URL,
        remote: String,
        resumeOffset: Int64 = 0,
        progress: @escaping (Int64) -> Bool
    ) async throws {
        guard let sftp = sftp else { throw SFTPError.sftpInitFailed("SFTP 未初始化") }

        let fileHandle = try FileHandle(forReadingFrom: local)
        defer { try? fileHandle.close() }

        // 如果有 resumeOffset,定位本地文件
        if resumeOffset > 0 {
            try fileHandle.seek(toOffset: UInt64(resumeOffset))
        }

        try await bridge.performThrowing {
            // 打开远端文件:写 + 创建 + 截断(无续传)或写 + 创建(有续传)
            let flags: UInt
            if resumeOffset > 0 {
                flags = UInt(LIBSSH2_FXF_WRITE) | UInt(LIBSSH2_FXF_CREAT)
            } else {
                flags = UInt(LIBSSH2_FXF_WRITE) | UInt(LIBSSH2_FXF_CREAT) | UInt(LIBSSH2_FXF_TRUNC)
            }

            guard let handle = libssh2_sftp_open_ex(sftp, remote, UInt32(remote.utf8.count),
                                                     flags, 0o644, Int32(LIBSSH2_SFTP_OPENFILE)) else {
                throw SFTPError.openFailed("无法打开远端文件 \(remote)")
            }
            defer { libssh2_sftp_close_handle(handle) }

            // 续传:seek 到 offset
            if resumeOffset > 0 {
                libssh2_sftp_seek64(handle, libssh2_uint64_t(resumeOffset))
            }

            var totalSent = resumeOffset

            while true {
                let data = fileHandle.readData(ofLength: self.chunkSize)
                if data.isEmpty { break }

                let bytesWritten = data.withUnsafeBytes { (rawBuf: UnsafeRawBufferPointer) -> ssize_t in
                    guard let base = rawBuf.baseAddress else { return 0 }
                    return libssh2_sftp_write(handle, base.assumingMemoryBound(to: CChar.self), data.count)
                }

                if bytesWritten < 0 {
                    throw SFTPError.writeFailed("写入失败 (rc=\(bytesWritten))")
                }

                totalSent += Int64(bytesWritten)
                let shouldContinue = progress(totalSent)
                if !shouldContinue { break }
            }
        }
    }

    /// 下载远端文件,带进度回调与断点续传 offset。
    public func download(
        remote: String,
        local: URL,
        resumeOffset: Int64 = 0,
        progress: @escaping (Int64, Int64) -> Bool
    ) async throws {
        guard let sftp = sftp else { throw SFTPError.sftpInitFailed("SFTP 未初始化") }

        // 先 stat 拿文件大小(进度分母)
        let fileStat = try await stat(path: remote)
        let totalSize = fileStat.size

        // 准备本地文件
        let fm = FileManager.default
        if resumeOffset == 0 {
            // 全新下载:覆盖创建
            fm.createFile(atPath: local.path, contents: nil)
        } else if !fm.fileExists(atPath: local.path) {
            // 续传但本地文件不存在:从头开始
            fm.createFile(atPath: local.path, contents: nil)
        }

        let fileHandle = try FileHandle(forWritingTo: local)
        defer { try? fileHandle.close() }

        if resumeOffset > 0 {
            try fileHandle.seek(toOffset: UInt64(resumeOffset))
        }

        try await bridge.performThrowing {
            let readFlags = UInt(LIBSSH2_FXF_READ)
            guard let handle = libssh2_sftp_open_ex(sftp, remote, UInt32(remote.utf8.count),
                                                     readFlags, 0, Int32(LIBSSH2_SFTP_OPENFILE)) else {
                throw SFTPError.openFailed("无法打开远端文件 \(remote)")
            }
            defer { libssh2_sftp_close_handle(handle) }

            if resumeOffset > 0 {
                libssh2_sftp_seek64(handle, libssh2_uint64_t(resumeOffset))
            }

            var totalRead = resumeOffset
            var buffer = [CChar](repeating: 0, count: self.chunkSize)

            while true {
                let bytesRead = buffer.withUnsafeMutableBufferPointer { bufPtr -> ssize_t in
                    libssh2_sftp_read(handle, bufPtr.baseAddress, self.chunkSize)
                }

                if bytesRead == 0 { break }  // EOF
                if bytesRead < 0 {
                    throw SFTPError.readFailed("读取失败 (rc=\(bytesRead))")
                }

                let data = Data(bytes: buffer, count: bytesRead)
                try fileHandle.write(contentsOf: data)

                totalRead += Int64(bytesRead)
                let shouldContinue = progress(totalRead, totalSize)
                if !shouldContinue { break }
            }
        }
    }

    // MARK: - RemoteFilesystem 协议

    public func rename(from: String, to: String) async throws {
        guard let sftp = sftp else { throw SFTPError.sftpInitFailed("SFTP 未初始化") }
        try await bridge.performThrowing {
            let rc = libssh2_sftp_rename_ex(sftp, from, UInt32(from.utf8.count),
                                            to, UInt32(to.utf8.count),
                                            Int(LIBSSH2_SFTP_RENAME_OVERWRITE | LIBSSH2_SFTP_RENAME_ATOMIC))
            if rc != 0 {
                throw SFTPError.operationFailed("rename 失败 (rc=\(rc))")
            }
        }
    }

    public func makeDirectory(at: String) async throws {
        guard let sftp = sftp else { throw SFTPError.sftpInitFailed("SFTP 未初始化") }
        try await bridge.performThrowing {
            let rc = libssh2_sftp_mkdir_ex(sftp, at, UInt32(at.utf8.count), 0o755)
            if rc != 0 {
                throw SFTPError.operationFailed("mkdir 失败 (rc=\(rc))")
            }
        }
    }

    public func remove(at: String) async throws {
        guard let sftp = sftp else { throw SFTPError.sftpInitFailed("SFTP 未初始化") }
        try await bridge.performThrowing {
            let rc = libssh2_sftp_unlink_ex(sftp, at, UInt32(at.utf8.count))
            if rc != 0 {
                throw SFTPError.operationFailed("remove 失败 (rc=\(rc))")
            }
        }
    }

    public func removeDirectory(at: String) async throws {
        guard let sftp = sftp else { throw SFTPError.sftpInitFailed("SFTP 未初始化") }
        try await bridge.performThrowing {
            let rc = libssh2_sftp_rmdir_ex(sftp, at, UInt32(at.utf8.count))
            if rc != 0 {
                throw SFTPError.operationFailed("rmdir 失败 (rc=\(rc))")
            }
        }
    }

    // MARK: - 关闭

    public func close() async {
        if let sftp = sftp {
            await bridge.shutdownSFTP(sftp)
            self.sftp = nil
        }
        if let session = session {
            await bridge.disconnect(session: session)
            self.session = nil
        }
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
    }

    // MARK: - Private: C struct -> Swift 中间结构

    /// 把 libssh2 的 C 结构转成纯 Swift 的 SFTPAttributeValues(可测逻辑层用)。
    private func attributeValues(from attrs: LIBSSH2_SFTP_ATTRIBUTES) -> SFTPAttributeValues {
        SFTPAttributeValues(
            flags: UInt32(attrs.flags),
            filesize: attrs.filesize,
            uid: UInt32(attrs.uid),
            gid: UInt32(attrs.gid),
            permissions: UInt32(attrs.permissions),
            atime: UInt32(attrs.atime),
            mtime: UInt32(attrs.mtime)
        )
    }
}
