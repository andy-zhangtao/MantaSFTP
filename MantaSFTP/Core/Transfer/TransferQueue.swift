//
//  TransferQueue.swift
//  MantaSFTP
//
//  并发传输队列。
//
//  - 默认 4 并发。
//  - 暂停 / 恢复 / 取消 / 重试作用于单个 job。
//  - 进度更新经 ProgressSampler 节流后再推 UI(M5)。
//  - M4: enqueue 后通过 TransferScheduler 调度执行。
//

import Foundation

/// 传输队列。管理所有待执行/执行中/已完成的传输任务。
@Observable
public final class TransferQueue {
    private(set) public var jobs: [TransferJob] = []
    public let maxConcurrency = 4

    /// 会话获取闭包(由 AppState 设置,避免 TransferQueue 直接依赖 AppState)。
    public var sessionProvider: ((String) async throws -> SFTPSession)?

    /// 当前活跃的连接 ID(用于执行传输时获取会话)。
    public var activeConnectionID: String?

    public init() {}

    /// 添加传输任务并触发调度。
    public func enqueue(_ job: TransferJob) {
        jobs.append(job)
        scheduleNext()
    }

    /// 暂停指定任务。
    public func pause(_ id: UUID) {
        jobs.first { $0.id == id }?.requestPause()
    }

    /// 恢复指定任务。
    public func resume(_ id: UUID) {
        jobs.first { $0.id == id }?.resume()
    }

    /// 取消指定任务。
    public func cancel(_ id: UUID) {
        jobs.first { $0.id == id }?.cancel()
    }

    /// 清除已完成/已取消的任务。
    public func clearFinished() {
        jobs.removeAll { $0.phase == .done || $0.phase == .cancelled || $0.phase == .failed }
    }

    /// 调度下一个可运行的任务。
    private func scheduleNext() {
        guard let connectionID = activeConnectionID else { return }
        guard let provider = sessionProvider else { return }

        let runnable = TransferScheduler.runnableJobs(from: jobs, maxConcurrency: maxConcurrency)
        for job in runnable where job.phase == .queued {
            job.phase = .running
            Task { [weak self] in
                guard let self = self else { return }
                do {
                    let session = try await provider(connectionID)
                    if job.direction == .upload {
                        await TransferExecutor.executeUpload(job: job, session: session)
                    } else {
                        await TransferExecutor.executeDownload(job: job, session: session)
                    }
                } catch {
                    job.error = error.localizedDescription
                    job.phase = .failed
                }
                // 任务完成后尝试调度下一个
                Task { @MainActor in
                    self.scheduleNext()
                }
            }
        }
    }
}
