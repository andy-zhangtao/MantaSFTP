//
//  TransferJob.swift
//  MantaSFTP
//
//  单个传输任务的状态机。
//
//  状态:queued -> running ⇄ paused -> done | cancelled | failed
//
//  暂停/恢复实现:
//  - 暂停时用一个 CheckedContinuation 把任务挂起;
//  - 恢复时 resume 该 continuation,任务从断点继续。
//  - 取消时抛 CancellationError,已传字节记入 ResumeToken 供下次续传。
//

import Foundation

/// 传输任务状态机。
@Observable
final class TransferJob: Identifiable {
    let id = UUID()
    enum Direction: String { case upload, download }
    enum Phase: String { case queued, running, paused, done, cancelled, failed }

    let direction: Direction
    let localURL: URL
    let remotePath: String
    let totalBytes: Int64

    var phase: Phase = .queued
    var transferredBytes: Int64 = 0
    var error: String?

    /// 暂停挂起点。
    private var pauseCont: CheckedContinuation<Void, Never>?

    init(direction: Direction, localURL: URL, remotePath: String, totalBytes: Int64) {
        self.direction = direction
        self.localURL = localURL
        self.remotePath = remotePath
        self.totalBytes = totalBytes
    }

    /// 请求暂停。实际在下次进度回调时挂起。
    func requestPause() {
        guard phase == .running else { return }
        phase = .paused
    }

    /// 恢复传输。
    func resume() {
        guard phase == .paused else { return }
        phase = .running
        pauseCont?.resume()
        pauseCont = nil
    }

    /// 在传输循环中检查暂停点。由 TransferQueue 调用。
    func awaitIfPaused() async {
        guard phase == .paused else { return }
        await withCheckedContinuation { cont in
            pauseCont = cont
        }
    }

    func cancel() {
        phase = .cancelled
        pauseCont?.resume()
        pauseCont = nil
    }
}
