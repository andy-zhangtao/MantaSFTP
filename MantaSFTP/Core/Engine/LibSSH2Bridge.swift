//
//  LibSSH2Bridge.swift
//  MantaSFTP
//
//  libssh2 C 接口 -> Swift async 桥接层。
//
//  核心约束(来自 libssh2 文档与社区实践):
//  - libssh2 单会话【非线程安全】,所有调用必须经同一条串行队列。
//  - 阻塞调用用 withCheckedContinuation 桥成 async, continuation 在串行队列里 resume。
//  - 句柄(LIBSSH2_SFTP_HANDLE* 等)用不透明 Data(id->指针映射)对外暴露,防野指针。
//
//  M2 实现:初始化 libssh2、channel/sftp 句柄的受控生命周期。
//

import Foundation

/// libssh2 桥接层。所有 C 调用都在内部串行队列上执行。
final class LibSSH2Bridge: @unchecked Sendable {
    /// 串行化所有 libssh2 调用的唯一队列。
    private let queue = DispatchQueue(label: "manta.sftp.libssh2")

    /// 在串行队列上执行一个阻塞操作并返回结果。
    func perform<T>(_ block: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: block()) }
        }
    }

    // M2: global init / session create / sftp open 在此扩展
}
