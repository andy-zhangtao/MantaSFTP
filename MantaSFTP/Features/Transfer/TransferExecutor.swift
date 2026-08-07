//
//  TransferExecutor.swift
//  MantaSFTP
//
//  把文件操作包装成 TransferJob 并执行。
//
//  分层:
//  - TransferExecutor.createJob:纯逻辑,创建任务对象,可单测。
//  - TransferExecutor.execute:I/O,调 SFTPSession.upload/download,靠手动验证。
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

    /// 执行上传任务。调 SFTPSession.upload,进度回写 job。
    /// I/O 层,不单测,靠手动验证。
    public static func executeUpload(job: TransferJob, session: SFTPSession) async {
        job.phase = .running
        do {
            try await session.upload(
                local: job.localURL,
                remote: job.remotePath,
                resumeOffset: 0
            ) { transferred in
                job.transferredBytes = transferred
                // 检查是否被取消
                return job.phase != .cancelled
            }
            if job.phase != .cancelled {
                job.transferredBytes = job.totalBytes
                job.phase = .done
            }
        } catch {
            job.error = error.localizedDescription
            job.phase = .failed
        }
    }

    /// 执行下载任务。调 SFTPSession.download,进度回写 job。
    /// I/O 层,不单测,靠手动验证。
    public static func executeDownload(job: TransferJob, session: SFTPSession) async {
        job.phase = .running
        do {
            try await session.download(
                remote: job.remotePath,
                local: job.localURL,
                resumeOffset: 0
            ) { transferred, total in
                job.transferredBytes = transferred
                return job.phase != .cancelled
            }
            if job.phase != .cancelled {
                job.transferredBytes = job.totalBytes
                job.phase = .done
            }
        } catch {
            job.error = error.localizedDescription
            job.phase = .failed
        }
    }

    /// 获取本地文件大小(用于创建上传任务时填 totalBytes)。
    public static func localFileSize(at url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }
}
