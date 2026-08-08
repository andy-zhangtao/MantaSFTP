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
import os

private let logger = Logger(subsystem: "io.manta.sftp", category: "TransferExecutor")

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
        logger.info("executeUpload: START job=\(job.id) local=\(job.localURL.path) remote=\(job.remotePath) totalBytes=\(job.totalBytes)")
        job.phase = .running

        // 检查本地文件是否存在且可读
        if !FileManager.default.fileExists(atPath: job.localURL.path) {
            logger.error("executeUpload: local file does not exist: \(job.localURL.path)")
            job.error = "本地文件不存在: \(job.localURL.path)"
            job.phase = .failed
            return
        }

        // 检查本地文件大小
        let actualSize = localFileSize(at: job.localURL)
        logger.info("executeUpload: local file size=\(actualSize) bytes, job totalBytes=\(job.totalBytes)")
        if actualSize == 0 {
            logger.error("executeUpload: local file is empty (0 bytes)")
            job.error = "本地文件为空(0 字节)"
            job.phase = .failed
            return
        }

        // 断点续传:检查远端文件是否已有部分上传
        var resumeOffset: Int64 = 0
        do {
            logger.info("executeUpload: checking remote stat for \(job.remotePath)")
            let remoteStat = try await session.stat(path: job.remotePath)
            logger.info("executeUpload: remote stat size=\(remoteStat.size) mtime=\(remoteStat.mtime)")
            if remoteStat.size > 0 && remoteStat.size < job.totalBytes {
                job.resumeToken = ResumeToken(stat: remoteStat)
                resumeOffset = remoteStat.size
                logger.info("executeUpload: resuming from offset=\(resumeOffset)")
            } else if remoteStat.size >= job.totalBytes {
                logger.info("executeUpload: remote file already complete, skipping")
                job.transferredBytes = job.totalBytes
                job.phase = .done
                return
            }
        } catch {
            logger.info("executeUpload: remote file does not exist (new upload): \(error.localizedDescription)")
        }

        // 启动进度采样(15Hz)
        logger.info("executeUpload: starting progress sampler")
        await MainActor.run { job.startSampling() }

        do {
            logger.info("executeUpload: calling session.upload resumeOffset=\(resumeOffset)")
            try await session.upload(
                local: job.localURL,
                remote: job.remotePath,
                resumeOffset: resumeOffset
            ) { transferred in
                job.updateProgress(transferred)
                return job.phase != .cancelled
            } shouldSuspend: {
                if job.phase == .paused { return true }
                return job.phase == .cancelled
            }
            logger.info("executeUpload: session.upload returned successfully")

            // 停止采样,写最终值
            job.stopSampling()
            if job.phase != .cancelled {
                job.transferredBytes = job.totalBytes
                job.phase = .done
                logger.info("executeUpload: DONE job=\(job.id) transferred=\(job.transferredBytes)")
            }
        } catch {
            logger.error("executeUpload: FAILED job=\(job.id) error=\(error.localizedDescription)")
            job.stopSampling()
            if job.phase != .cancelled {
                job.error = error.localizedDescription
                job.phase = .failed
            }
        }

        // 上传后完整性校验:stat 远端文件,确认 size 与本地一致。
        // 如果引擎层的短写处理/字节校验有遗漏,这里兜底。
        if job.phase == .done {
            do {
                let remoteStat = try await session.stat(path: job.remotePath)
                if remoteStat.size != job.totalBytes {
                    logger.error("executeUpload: POST-CHECK FAILED remote size=\(remoteStat.size) != local size=\(job.totalBytes)")
                    job.error = "上传后校验失败: 远端 \(remoteStat.size) 字节, 本地 \(job.totalBytes) 字节"
                    job.phase = .failed
                } else {
                    logger.info("executeUpload: POST-CHECK OK remote size=\(remoteStat.size) matches local")
                }
            } catch {
                logger.error("executeUpload: POST-CHECK stat failed: \(error.localizedDescription)")
                // stat 失败不标记 failed(可能权限问题),仅记录
            }
        }
    }

    /// 执行下载任务。
    public static func executeDownload(job: TransferJob, session: SFTPSession) async {
        logger.info("executeDownload: START job=\(job.id) remote=\(job.remotePath) local=\(job.localURL.path) totalBytes=\(job.totalBytes)")
        job.phase = .running

        var resumeOffset: Int64 = 0
        let fm = FileManager.default
        if fm.fileExists(atPath: job.localURL.path) {
            let attrs = try? fm.attributesOfItem(atPath: job.localURL.path)
            let localSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            if localSize > 0 && localSize < job.totalBytes {
                resumeOffset = localSize
                logger.info("executeDownload: resuming from local offset=\(resumeOffset)")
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
                logger.info("executeDownload: DONE job=\(job.id)")
            }
        } catch {
            logger.error("executeDownload: FAILED job=\(job.id) error=\(error.localizedDescription)")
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

    /// 等待任务完成(用于上传后清理临时文件)。
    public static func waitForCompletion(_ job: TransferJob) async {
        while job.phase == .queued || job.phase == .running || job.phase == .paused {
            try? await Task.sleep(nanoseconds: 200_000_000) // 200ms
        }
    }
}
