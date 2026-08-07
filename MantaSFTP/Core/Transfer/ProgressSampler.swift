//
//  ProgressSampler.swift
//  MantaSFTP
//
//  进度节流采样器。
//
//  问题:libssh2 的传输回调是高频字节流(可能每毫秒触发),直接推 @Observable
//  会导致 SwiftUI 重绘风暴(WWDC23 明确警告)。
//
//  方案:用一个独立 Task 以固定频率(10-20Hz)采样最新字节计数,
//  只把采样后的值推给 UI。原始高频回调只更新内部计数,不触发 UI 更新。
//

import Foundation

/// 高频进度回调 -> 固定频率采样的节流器。
public final class ProgressSampler {
    private var latestBytes: Int64 = 0
    private let lock = NSLock()
    private var samplerTask: Task<Void, Never>?
    private let interval: TimeInterval

    /// 采样间隔,默认 1/15 秒(15Hz)。
    public init(interval: TimeInterval = 1.0 / 15.0) {
        self.interval = interval
    }

    /// libssh2 回调调用此方法更新原始字节(高频,不触发 UI)。
    public func update(_ bytes: Int64) {
        lock.lock()
        latestBytes = bytes
        lock.unlock()
    }

    /// 启动采样,每次采样调用 onUpdate(低频,触发 UI)。
    public func start(onUpdate: @escaping (Int64) -> Void) {
        samplerTask?.cancel()
        samplerTask = Task { [interval] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                // sleep 被取消后这里还会执行,再检查一次防止多余回调
                guard !Task.isCancelled else { break }
                let snapshot = self.locked { self.latestBytes }
                onUpdate(snapshot)
            }
        }
    }

    public func stop() {
        samplerTask?.cancel()
        samplerTask = nil
    }

    private func locked<T>(_ block: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return block()
    }
}
