//
//  TransferExecutor.swift
//  MantaSFTP
//
//  把文件操作包装成 TransferJob 并执行。
//
//  分层:
//  - TransferExecutor.createJob:纯逻辑,创建任务对象,可单测。
//  - TransferExecutor.execute:I/O,调 SFTPSession.upload/download,靠手动验证。
//  - 断点续传:上传前 stat 远端文件记录 ResumeToken,续传前比对。
//  - 暂停/恢复:通过 shouldSuspend 回调 + SFTPSession.resumeTransfer() 实现。
//

import Foundation

/// 传输执行器:创建并执行传输任务。
public final class TransferExecutor {

    /// 创建上传任务对象(纯逻辑,可单测)。
    public static func createUploadJob(localURL: URL, remotePath: String, fileSize: Int64) -> TransferJob {
        TransferJob(direction: .upload, localURL: localURL,
                    remotePath: remotePath, totalBytes: fileSize)
    }

    /// 创建下载任务对象(纯逻辑,可单测)。
    public static func createDownloadJob(remotePath: String, localURL: URL, fileSize: Int64) -> TransferJob {
        TransferJob(direction: .download, localURL: localURL,
                    remotePath: remotePath, totalBytes: fileSize)
    }

    /// 执行上传任务。
    /// - 断点续传:上传前 stat 远端文件,若有部分上传则记录 ResumeToken 并续传。
    /// - 暂停/恢复:shouldSuspend 检查 job.phase == .paused。
    public static func executeUpload(job: TransferJob, session: SFTPSession) async {
        job.phase = .running

        // 断点续传:检查远端文件是否已有部分上传
        var resumeOffset: Int64 = 0
        do {
            let remoteStat = try await session.stat(path: job.remotePath)
            if remoteStat.size > 0 && remoteStat.size < job.totalBytes {
                // 远端有部分文件,可以续传
                job.resumeToken = ResumeToken(stat: remoteStat)
                resumeOffset = remoteStat.size
                job.transferredBytes = resumeOffset
            }
        } catch {
            // 远端文件不存在,全新上传,resumeOffset = 0
        }

        do {
            try await session.upload(
                local: job.localURL,
                remote: job.remotePath,
                resumeOffset: resumeOffset
            ) { transferred in
                job.transferredBytes = transferred
                // 取消时中止
                return job.phase != .cancelled
            } shouldSuspend: {
                // 暂停时返回 true,引擎会挂起
                if job.phase == .paused {
                    return true
                }
                return job.phase == .cancelled  // 取消也触发挂起以便退出
            }

            if job.phase != .cancelled {
                job.transferredBytes = job.totalBytes
                job.phase = .done
            }
        } catch {
            if job.phase != .cancelled {
                job.error = error.localizedDescription
                job.phase = .failed
            }
        }
    }

    /// 执行下载任务。
    public static func executeDownload(job: TransferJob, session: SFTPSession) async {
        job.phase = .running

        // 断点续传:检查本地文件是否已有部分下载
        var resumeOffset: Int64 = 0
        let fm = FileManager.default
        if fm.fileExists(atPath: job.localURL.path) {
            let attrs = try? fm.attributesOfItem(atPath: job.localURL.path)
            let localSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            if localSize > 0 && localSize < job.totalBytes {
                resumeOffset = localSize
                job.transferredBytes = resumeOffset
            }
        }

        do {
            try await session.download(
                remote: job.remotePath,
                local: job.localURL,
                resumeOffset: resumeOffset
            ) { transferred, total in
                job.transferredBytes = transferred
                return job.phase != .cancelled
            } shouldSuspend: {
                if job.phase == .paused {
                    return true
                }
                return job.phase == .cancelled
            }

            if job.phase != .cancelled {
                job.transferredBytes = job.totalBytes
                job.phase = .done
            }
        } catch {
            if job.phase != .cancelled {
                job.error = error.localizedDescription
                job.phase = .failed
            }
        }
    }

    /// 获取本地文件大小(用于创建上传任务时填 totalBytes)。
    public static func localFileSize(at url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// 计算上传续传偏移量(纯逻辑,可单测)。
    /// - Returns: 若远端有部分文件且 token 匹配,返回远端大小;否则返回 0(全新上传)。
    public static func calculateResumeOffset(remoteStat: RemoteFileStat?, localSize: Int64, previousToken: ResumeToken?) -> Int64 {
        guard let stat = remoteStat, stat.size > 0, stat.size < localSize else {
            return 0  // 远端无文件或已完整,全新上传
        }
        // 若有之前的 token,检查远端文件是否被修改
        if let token = previousToken {
            let currentToken = ResumeToken(stat: stat)
            if token != currentToken {
                return 0  // 远端文件已变,不能续传,全新上传(覆盖)
            }
        }
        return stat.size  // 续传
    }
}
