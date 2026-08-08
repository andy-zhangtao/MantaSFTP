//
//  TransferQueue.swift
//  MantaSFTP
//
//  并发传输队列。
//
//  - 默认 4 并发。
//  - 暂停 / 恢复 / 取消 / 重试作用于单个 job。
//  - M4: enqueue 后通过 TransferScheduler 调度执行。
//

import Foundation
import os

private let logger = Logger(subsystem: "io.manta.sftp", category: "TransferQueue")

/// 传输队列。管理所有待执行/执行中/已完成的传输任务。
@Observable
public final class TransferQueue {
    private(set) public var jobs: [TransferJob] = []
    public let maxConcurrency = 4

    /// 会话获取闭包(由 AppState 设置)。
    public var sessionProvider: ((String) async throws -> SFTPSession)?

    /// 当前活跃的连接 ID。
    public var activeConnectionID: String?

    public init() {}

    /// 添加传输任务并触发调度。
    public func enqueue(_ job: TransferJob) {
        logger.info("enqueue: direction=\(job.direction.rawValue) local=\(job.localURL.path) remote=\(job.remotePath) size=\(job.totalBytes) bytes")
        jobs.append(job)
        scheduleNext()
    }

    /// 暂停指定任务。
    public func pause(_ id: UUID) {
        logger.info("pause: job=\(id)")
        jobs.first { $0.id == id }?.requestPause()
    }

    /// 恢复指定任务。
    public func resume(_ id: UUID) {
        logger.info("resume: job=\(id)")
        jobs.first { $0.id == id }?.resume()
    }

    /// 取消指定任务。
    public func cancel(_ id: UUID) {
        logger.info("cancel: job=\(id)")
        jobs.first { $0.id == id }?.cancel()
    }

    /// 重试失败的任务(断点续传)。
    /// 把 failed 的 job 重置为 queued 并重新调度,
    /// TransferExecutor 执行时会 stat 远端文件自动续传。
    public func retry(_ id: UUID) {
        logger.info("retry: job=\(id)")
        guard let job = jobs.first(where: { $0.id == id }), job.phase == .failed else {
            logger.info("retry: job not found or not failed, skipping")
            return
        }
        job.phase = .queued
        job.error = nil
        // 保留 transferredBytes 作为续传进度显示
        scheduleNext()
    }

    /// 清除已完成/已取消的任务。
    public func clearFinished() {
        let before = jobs.count
        jobs.removeAll { $0.phase == .done || $0.phase == .cancelled || $0.phase == .failed }
        let after = jobs.count
        logger.info("clearFinished: removed \(before - after) jobs, \(after) remaining")
    }

    /// 调度下一个可运行的任务。
    private func scheduleNext() {
        guard let connectionID = activeConnectionID else {
            logger.warning("scheduleNext: no activeConnectionID, cannot schedule")
            return
        }
        guard let provider = sessionProvider else {
            logger.warning("scheduleNext: no sessionProvider, cannot schedule")
            return
        }

        let runnable = TransferScheduler.runnableJobs(from: jobs, maxConcurrency: maxConcurrency)
        logger.info("scheduleNext: connectionID=\(connectionID) runnable=\(runnable.count)")

        for job in runnable where job.phase == .queued {
            job.phase = .running
            logger.info("scheduleNext: starting job=\(job.id) direction=\(job.direction.rawValue) remote=\(job.remotePath)")

            Task { [weak self] in
                guard let self = self else { return }
                do {
                    let session = try await provider(connectionID)
                    logger.info("scheduleNext: got session for job=\(job.id)")

                    if job.direction == .upload {
                        await TransferExecutor.executeUpload(job: job, session: session)
                    } else {
                        await TransferExecutor.executeDownload(job: job, session: session)
                    }
                    logger.info("scheduleNext: job=\(job.id) completed with phase=\(job.phase.rawValue)")
                } catch {
                    logger.error("scheduleNext: job=\(job.id) failed: \(error.localizedDescription)")
                    job.error = error.localizedDescription
                    job.phase = .failed
                }
                Task { @MainActor in
                    self.scheduleNext()
                }
            }
        }
    }
}
