//
//  RemoteFilesystem.swift
//  MantaSFTP
//
//  远程文件系统协议抽象。
//
//  目的:首版只有 SFTP 实现,但 UI 层只依赖这个协议。
//  v2 加 FTP/FTPS 时新增实现即可,UI 与传输层不动。
//  参考 Cyberduck 的 Feature 抽象模式。
//

import Foundation

/// 远程文件系统协议。UI 与传输层只依赖此协议,不绑定具体引擎。
protocol RemoteFilesystem: AnyObject {
    func list(path: String) async throws -> [RemoteEntry]
    func stat(path: String) async throws -> RemoteFileStat
    func upload(local: URL, remote: String, resumeOffset: Int64, progress: (Int64) -> Bool) async throws
    func download(remote: String, local: URL, resumeOffset: Int64, progress: (Int64, Int64) -> Bool) async throws
    func rename(from: String, to: String) async throws
    func makeDirectory(at: String) async throws
    func remove(at: String) async throws
}

/// 让 SFTPSession 符合协议(M2 实现后即可)。
extension SFTPSession: RemoteFilesystem {
    func rename(from: String, to: String) async throws { fatalError("M2") }
    func makeDirectory(at: String) async throws { fatalError("M2") }
    func remove(at: String) async throws { fatalError("M2") }
}
