//
//  TransferScheduler.swift
//  MantaSFTP
//
//  并发传输调度器。纯逻辑,与实际 I/O 解耦,可单测。
//
//  职责:给定 maxConcurrency 和任务列表,决定哪些任务可以开始运行。
//  不执行 I/O,只做状态判定,实际启动由 TransferQueue 负责。
//

import Foundation

/// 并发调度逻辑。纯函数式,无副作用。
public enum TransferScheduler {

    /// 返回当前可以开始运行的任务(从 queued 中取,不超过并发上限)。
    /// - Parameters:
    ///   - jobs: 全部任务
    ///   - maxConcurrency: 最大并发数
    /// - Returns: 可以从 queued -> running 的任务数组
    public static func runnableJobs(from jobs: [TransferJob], maxConcurrency: Int) -> [TransferJob] {
        let runningCount = jobs.filter { $0.phase == .running || $0.phase == .paused }.count
        let availableSlots = max(0, maxConcurrency - runningCount)
        guard availableSlots > 0 else { return [] }
        return jobs
            .filter { $0.phase == .queued }
            .prefix(availableSlots)
            .map { $0 }
    }

    /// 是否还有未完成的任务(queued / running / paused)。
    public static func hasPending(_ jobs: [TransferJob]) -> Bool {
        jobs.contains { $0.phase == .queued || $0.phase == .running || $0.phase == .paused }
    }

    /// 统计各状态数量。
    public static func phaseCounts(_ jobs: [TransferJob]) -> [TransferJob.Phase: Int] {
        var counts: [TransferJob.Phase: Int] = [:]
        for job in jobs {
            counts[job.phase, default: 0] += 1
        }
        return counts
    }

    /// 整体进度(已传字节 / 总字节)。
    public static func overallProgress(_ jobs: [TransferJob]) -> (transferred: Int64, total: Int64) {
        let transferred = jobs.reduce(Int64(0)) { $0 + $1.transferredBytes }
        let total = jobs.reduce(Int64(0)) { $0 + $1.totalBytes }
        return (transferred, total)
    }
}
