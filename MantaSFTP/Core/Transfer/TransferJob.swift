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
//  进度采样(M5):
//  - libssh2 回调是高频字节流,直接写 transferredBytes 会触发 SwiftUI 重绘风暴。
//  - 通过 ProgressSampler 以 15Hz 采样后才写 transferredBytes,UI 只看采样后的值。
//

import Foundation

/// 传输任务状态机。
@Observable
public final class TransferJob: Identifiable {
    public let id = UUID()
    public enum Direction: String { case upload, download }
    public enum Phase: String { case queued, running, paused, done, cancelled, failed }

    public let direction: Direction
    public let localURL: URL
    public let remotePath: String
    public let totalBytes: Int64

    public var phase: Phase = .queued
    public var transferredBytes: Int64 = 0
    public var error: String?
    public var resumeToken: ResumeToken?

    /// 暂停挂起点。
    private var pauseCont: CheckedContinuation<Void, Never>?

    /// 进度采样器:高频回调 -> 15Hz 低频写 transferredBytes。
    private let sampler = ProgressSampler(interval: 1.0 / 15.0)

    public init(direction: Direction, localURL: URL, remotePath: String, totalBytes: Int64) {
        self.direction = direction
        self.localURL = localURL
        self.remotePath = remotePath
        self.totalBytes = totalBytes
    }

    // MARK: - 进度采样

    /// 启动进度采样。在 TransferExecutor 执行前调用。
    @MainActor
    public func startSampling() {
        sampler.start { [weak self] value in
            self?.transferredBytes = value
        }
    }

    /// 停止进度采样。在传输完成/取消/失败后调用。
    public func stopSampling() {
        sampler.stop()
    }

    /// libssh2 高频回调调用此方法(不直接触发 UI 更新)。
    public func updateProgress(_ bytes: Int64) {
        sampler.update(bytes)
    }

    // MARK: - 状态控制

    /// 请求暂停。实际在下次进度回调时挂起。
    public func requestPause() {
        guard phase == .running else { return }
        phase = .paused
    }

    /// 恢复传输。
    public func resume() {
        guard phase == .paused else { return }
        phase = .running
        pauseCont?.resume()
        pauseCont = nil
    }

    /// 在传输循环中检查暂停点。由 TransferQueue 调用。
    public func awaitIfPaused() async {
        guard phase == .paused else { return }
        await withCheckedContinuation { cont in
            pauseCont = cont
        }
    }

    public func cancel() {
        phase = .cancelled
        pauseCont?.resume()
        pauseCont = nil
        stopSampling()
    }
}
