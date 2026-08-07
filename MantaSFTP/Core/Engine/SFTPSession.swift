//
//  SFTPSession.swift
//  MantaSFTP
//
//  SFTP 会话:连接 / 认证 / SFTP 子系统 / 文件操作。
//
//  API 全部 async,内部经 LibSSH2Bridge 串行化。
//  认证支持:密码、公钥(passphrase 进 Keychain)、ssh-agent。
//  文件操作:list / stat / upload / download / rename / mkdir / delete / symlink。
//
//  M2 实现。
//

import Foundation

/// 一个已建立的 SFTP 会话。
final class SFTPSession: @unchecked Sendable {
    private let bridge = LibSSH2Bridge()

    /// 连接并认证。
    func connect(profile: ConnectionProfile, credentials: Credentials) async throws {
        // M2: libssh2_session_init_ex -> handshake -> authenticate -> open SFTP channel
        fatalError("Not implemented - M2")
    }

    /// 列举目录条目。
    func list(path: String) async throws -> [RemoteEntry] {
        // M2: libssh2_sftp_open_dir + libssh2_sftp_readdir
        fatalError("Not implemented - M2")
    }

    /// 上传本地文件,带进度回调与断点续传 offset。
    func upload(
        local: URL,
        remote: String,
        resumeOffset: Int64 = 0,
        progress: @escaping (Int64) -> Bool
    ) async throws {
        // M2/M4: libssh2_sftp_open(WRITE|CREAT) + seek(offset) + libssh2_sftp_write
        fatalError("Not implemented - M2")
    }

    /// 下载远端文件,带进度回调与断点续传 offset。
    func download(
        remote: String,
        local: URL,
        resumeOffset: Int64 = 0,
        progress: @escaping (Int64, Int64) -> Bool
    ) async throws {
        // M2/M4: libssh2_sftp_open(READ) + seek(offset) + libssh2_sftp_read
        fatalError("Not implemented - M2")
    }

    /// 远端文件属性(用于断点续传的 mtime:size 乐观锁)。
    func stat(path: String) async throws -> RemoteFileStat {
        // M2: libssh2_sftp_stat
        fatalError("Not implemented - M2")
    }

    // rename / mkdir / delete / symlink 在 M2/M4 补齐
}

/// 远端文件属性快照。
struct RemoteFileStat {
    var size: Int64
    var mtime: Int64   // 修改时间,作断点续传乐观锁 version token
    var mode: Int32
}
