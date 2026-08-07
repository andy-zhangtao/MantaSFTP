//
//  TransferQueue.swift
//  MantaSFTP
//
//  并发传输队列。
//
//  - 默认 4 并发(M4 可调)。
//  - 暂停 / 恢复 / 取消 / 重试作用于单个 job。
//  - 全局速度限制(M4)。
//  - 进度更新经 ProgressSampler 节流后再推 UI,避免重绘风暴。
//

import Foundation

/// 传输队列。管理所有待执行/执行中/已完成的传输任务。
@Observable
public final class TransferQueue {
    private(set) public var jobs: [TransferJob] = []
    public let maxConcurrency = 4

    /// 添加传输任务。
    public func enqueue(_ job: TransferJob) {
        jobs.append(job)
        // M4: 调度执行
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
        jobs.removeAll { $0.phase == .done || $0.phase == .cancelled }
    }
}
