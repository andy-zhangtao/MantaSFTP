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
//  - 进度采样(M5):回调里调 job.updateProgress(不直接写 transferredBytes),
//    15Hz 采样后才更新 @Observable 属性,避免重绘风暴。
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
    public static func executeUpload(job: TransferJob, session: SFTPSession) async {
        job.phase = .running

        // 断点续传:检查远端文件是否已有部分上传
        var resumeOffset: Int64 = 0
        do {
            let remoteStat = try await session.stat(path: job.remotePath)
            if remoteStat.size > 0 && remoteStat.size < job.totalBytes {
                job.resumeToken = ResumeToken(stat: remoteStat)
                resumeOffset = remoteStat.size
            }
        } catch {
            // 远端文件不存在,全新上传
        }

        // 启动进度采样(15Hz)
        await MainActor.run { job.startSampling() }

        do {
            try await session.upload(
                local: job.localURL,
                remote: job.remotePath,
                resumeOffset: resumeOffset
            ) { transferred in
                // 高频回调:经采样器节流,不直接写 transferredBytes
                job.updateProgress(transferred)
                return job.phase != .cancelled
            } shouldSuspend: {
                if job.phase == .paused { return true }
                return job.phase == .cancelled
            }

            // 停止采样,写最终值
            job.stopSampling()
            if job.phase != .cancelled {
                job.transferredBytes = job.totalBytes
                job.phase = .done
            }
        } catch {
            job.stopSampling()
            if job.phase != .cancelled {
                job.error = error.localizedDescription
                job.phase = .failed
            }
        }
    }

    /// 执行下载任务。
    public static func executeDownload(job: TransferJob, session: SFTPSession) async {
        job.phase = .running

        var resumeOffset: Int64 = 0
        let fm = FileManager.default
        if fm.fileExists(atPath: job.localURL.path) {
            let attrs = try? fm.attributesOfItem(atPath: job.localURL.path)
            let localSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            if localSize > 0 && localSize < job.totalBytes {
                resumeOffset = localSize
            }
        }

        await MainActor.run { job.startSampling() }

        do {
            try await session.download(
                remote: job.remotePath,
                local: job.localURL,
                resumeOffset: resumeOffset
            ) { transferred, _ in
                job.updateProgress(transferred)
                return job.phase != .cancelled
            } shouldSuspend: {
                if job.phase == .paused { return true }
                return job.phase == .cancelled
            }

            job.stopSampling()
            if job.phase != .cancelled {
                job.transferredBytes = job.totalBytes
                job.phase = .done
            }
        } catch {
            job.stopSampling()
            if job.phase != .cancelled {
                job.error = error.localizedDescription
                job.phase = .failed
            }
        }
    }

    /// 获取本地文件大小。
    public static func localFileSize(at url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// 计算上传续传偏移量(纯逻辑,可单测)。
    public static func calculateResumeOffset(remoteStat: RemoteFileStat?, localSize: Int64, previousToken: ResumeToken?) -> Int64 {
        guard let stat = remoteStat, stat.size > 0, stat.size < localSize else {
            return 0
        }
        if let token = previousToken {
            let currentToken = ResumeToken(stat: stat)
            if token != currentToken {
                return 0
            }
        }
        return stat.size
    }
}
