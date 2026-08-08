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
import os

private let sftpLogger = Logger(subsystem: "io.manta.sftp", category: "SFTPSession")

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
    /// - Parameter hostKeyConfirmation: host key 需要用户确认时调用,
    ///   参数为 (host, fingerprint, isMismatch),返回 true 表示信任。
    public func connect(
        profile: ConnectionProfile,
        credentials: Credentials,
        hostKeyConfirmation: ((String, String, Bool) async -> Bool)? = nil
    ) async throws {
        // 1. TCP 连接
        fd = try await bridge.connectSocket(host: profile.host, port: profile.port)

        // 2. 创建 session
        session = try await bridge.createSession()

        // 3. SSH 握手
        try await bridge.handshake(session: session!, fd: fd)

        // 4. host key 校验
        let verifier = HostKeyVerifier()
        let decision = verifier.verify(session: session!, host: profile.host)
        switch decision {
        case .trusted:
            break  // 已知且匹配,放行
        case .trustFirstTime:
            // 首次连接,需要用户确认
            let fingerprint = verifier.currentFingerprint
            if let handler = hostKeyConfirmation {
                let accepted = await handler(profile.host, fingerprint, false)
                if !accepted {
                    throw SFTPError.handshakeFailed("用户拒绝了主机密钥")
                }
                // 用户信任,持久化到 known_hosts
                verifier.trustAndPersist(session: session!, host: profile.host)
            } else {
                // 无 UI 回调(M4 验证脚本场景),首次信任放行
                verifier.trustAndPersist(session: session!, host: profile.host)
            }
        case .mismatch(let previousFingerprint):
            // 密钥不匹配,可能中间人,必须用户确认
            if let handler = hostKeyConfirmation {
                let accepted = await handler(profile.host, previousFingerprint, true)
                if !accepted {
                    throw SFTPError.handshakeFailed("主机密钥不匹配,用户拒绝连接")
                }
                verifier.trustAndPersist(session: session!, host: profile.host)
            } else {
                throw SFTPError.handshakeFailed("主机密钥不匹配: \(previousFingerprint)")
            }
        case .rejected:
            throw SFTPError.handshakeFailed("主机密钥校验被拒绝")
        }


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
            throw SFTPError.authFailed("ssh-agent 认证待实现(M5)")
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
    /// - Parameters:
    ///   - progress: 返回 false 中止传输。
    ///   - shouldSuspend: 每块传输后检查,返回 true 则挂起(暂停)。
    public func upload(
        local: URL,
        remote: String,
        resumeOffset: Int64 = 0,
        progress: @escaping (Int64) -> Bool,
        shouldSuspend: @escaping () -> Bool = { false }
    ) async throws {
        sftpLogger.info("upload: START local=\(local.path) remote=\(remote) resumeOffset=\(resumeOffset) chunkSize=\(self.chunkSize)")
        guard let sftp = sftp else {
            sftpLogger.error("upload: SFTP not initialized")
            throw SFTPError.sftpInitFailed("SFTP 未初始化")
        }

        sftpLogger.info("upload: opening local file handle")
        let fileHandle = try FileHandle(forReadingFrom: local)
        defer { try? fileHandle.close() }

        if resumeOffset > 0 {
            sftpLogger.info("upload: seeking local file to offset=\(resumeOffset)")
            try fileHandle.seek(toOffset: UInt64(resumeOffset))
        }

        // 打开远端文件(在串行队列上)
        sftpLogger.info("upload: opening remote file with flags")
        let handle: OpaquePointer = try await bridge.performThrowing {
            let flags: UInt
            if resumeOffset > 0 {
                flags = UInt(LIBSSH2_FXF_WRITE) | UInt(LIBSSH2_FXF_CREAT)
            } else {
                flags = UInt(LIBSSH2_FXF_WRITE) | UInt(LIBSSH2_FXF_CREAT) | UInt(LIBSSH2_FXF_TRUNC)
            }
            guard let h = libssh2_sftp_open_ex(sftp, remote, UInt32(remote.utf8.count),
                                                 flags, 0o644, Int32(LIBSSH2_SFTP_OPENFILE)) else {
                sftpLogger.error("upload: libssh2_sftp_open_ex returned NULL")
                throw SFTPError.openFailed("无法打开远端文件 \(remote)")
            }
            if resumeOffset > 0 {
                libssh2_sftp_seek64(h, libssh2_uint64_t(resumeOffset))
            }
            return OpaquePointer(bitPattern: Int(bitPattern: h))!
        }
        sftpLogger.info("upload: remote file handle opened successfully")

        var totalSent = resumeOffset
        var chunkCount = 0

        // 传输循环:每块在串行队列上写,循环本身在 async 上下文(可检查暂停)
        while true {
            let data = fileHandle.readData(ofLength: chunkSize)
            if data.isEmpty {
                sftpLogger.info("upload: local file EOF at chunk=\(chunkCount)")
                break
            }

            // 写入一块数据。libssh2_sftp_write 可能部分写入(短写),
            // 必须循环处理:seek 回退未写入部分,重试直到整块写完。
            var dataOffset = 0
            while dataOffset < data.count {
                let bytesWritten: ssize_t = try await bridge.performThrowing {
                    data.withUnsafeBytes { (rawBuf: UnsafeRawBufferPointer) -> ssize_t in
                        guard let base = rawBuf.baseAddress else { return 0 }
                        let start = base.advanced(by: dataOffset)
                        let remaining = data.count - dataOffset
                        return libssh2_sftp_write(handle, start.assumingMemoryBound(to: CChar.self), remaining)
                    }
                }

                if bytesWritten < 0 {
                    sftpLogger.error("upload: write failed at chunk=\(chunkCount) offset=\(dataOffset) rc=\(bytesWritten)")
                    throw SFTPError.writeFailed("写入失败 (rc=\(bytesWritten))")
                }
                if bytesWritten == 0 {
                    sftpLogger.error("upload: write returned 0 bytes (possible error)")
                    throw SFTPError.writeFailed("写入返回 0 字节")
                }

                dataOffset += Int(bytesWritten)
                totalSent += Int64(bytesWritten)
            }

            chunkCount += 1

            // 每 10 块打一次日志(避免日志过多)
            if chunkCount % 10 == 0 {
                sftpLogger.info("upload: chunk=\(chunkCount) written=\(data.count) totalSent=\(totalSent)")
            }

            let shouldContinue = progress(totalSent)
            if !shouldContinue {
                sftpLogger.info("upload: progress callback returned false (cancelled?), stopping at totalSent=\(totalSent)")
                break
            }

            // 检查暂停:挂起直到恢复或取消
            if shouldSuspend() {
                sftpLogger.info("upload: suspending at totalSent=\(totalSent)")
                await withCheckedContinuation { cont in
                    self.suspendContinuation = cont
                }
                sftpLogger.info("upload: resumed from totalSent=\(totalSent)")
            }
        }

        // 上传完整性校验:确认实际传输字节数等于本地文件大小
        let localSize = Int64((try? FileHandle(forReadingFrom: local).seekToEnd()) ?? 0)
        sftpLogger.info("upload: loop done, totalSent=\(totalSent) localSize=\(localSize) chunks=\(chunkCount), closing handle")
        if totalSent < localSize {
            sftpLogger.error("upload: INCOMPLETE totalSent=\(totalSent) < localSize=\(localSize)")
            // 关闭句柄后抛错
            await bridge.perform { libssh2_sftp_close_handle(handle) }
            throw SFTPError.writeFailed("上传不完整: 已传 \(totalSent)/\(localSize) 字节")
        }

        // 同步关闭句柄
        await bridge.perform { libssh2_sftp_close_handle(handle) }
        sftpLogger.info("upload: COMPLETE totalSent=\(totalSent)")
    }

    /// 下载远端文件,带进度回调与断点续传 offset。
    public func download(
        remote: String,
        local: URL,
        resumeOffset: Int64 = 0,
        progress: @escaping (Int64, Int64) -> Bool,
        shouldSuspend: @escaping () -> Bool = { false }
    ) async throws {
        guard let sftp = sftp else { throw SFTPError.sftpInitFailed("SFTP 未初始化") }

        let fileStat = try await stat(path: remote)
        let totalSize = fileStat.size

        let fm = FileManager.default
        if resumeOffset == 0 || !fm.fileExists(atPath: local.path) {
            fm.createFile(atPath: local.path, contents: nil)
        }

        let fileHandle = try FileHandle(forWritingTo: local)
        defer { try? fileHandle.close() }

        if resumeOffset > 0 {
            try fileHandle.seek(toOffset: UInt64(resumeOffset))
        }

        // 打开远端文件(在串行队列上)
        let handle: OpaquePointer = try await bridge.performThrowing {
            let readFlags = UInt(LIBSSH2_FXF_READ)
            guard let h = libssh2_sftp_open_ex(sftp, remote, UInt32(remote.utf8.count),
                                                 readFlags, 0, Int32(LIBSSH2_SFTP_OPENFILE)) else {
                throw SFTPError.openFailed("无法打开远端文件 \(remote)")
            }
            if resumeOffset > 0 {
                libssh2_sftp_seek64(h, libssh2_uint64_t(resumeOffset))
            }
            return OpaquePointer(bitPattern: Int(bitPattern: h))!
        }

        var totalRead = resumeOffset
        let buffer = UnsafeMutablePointer<CChar>.allocate(capacity: chunkSize)
        defer { buffer.deallocate() }

        // 传输循环
        while true {
            let bytesRead: ssize_t = try await bridge.performThrowing {
                libssh2_sftp_read(handle, buffer, self.chunkSize)
            }

            if bytesRead == 0 { break }
            if bytesRead < 0 {
                throw SFTPError.readFailed("读取失败 (rc=\(bytesRead))")
            }

            let data = Data(bytes: buffer, count: bytesRead)
            try fileHandle.write(contentsOf: data)

            totalRead += Int64(bytesRead)
            let shouldContinue = progress(totalRead, totalSize)
            if !shouldContinue { break }

            // 检查暂停
            if shouldSuspend() {
                await withCheckedContinuation { cont in
                    self.suspendContinuation = cont
                }
            }
        }

        await bridge.perform { libssh2_sftp_close_handle(handle) }
    }

    /// 暂停挂起点(由外部 resume 唤醒)。
    private var suspendContinuation: CheckedContinuation<Void, Never>?

    /// 唤醒暂停的传输。
    public func resumeTransfer() {
        suspendContinuation?.resume()
        suspendContinuation = nil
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
