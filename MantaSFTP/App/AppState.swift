//
//  AppState.swift
//  MantaSFTP
//
//  全局应用状态。用 @Observable(macOS 14+)而非 ObservableObject,
//  让 SwiftUI 按属性粒度精确订阅,避免传输进度高频更新牵连整树重算。
//
//  持有:连接池、传输队列、当前活动连接、全局错误 toast。
//

import SwiftUI

@Observable
final class AppState {
    /// 所有已保存的连接配置(持久化到 Application Support)
    var connections: [ConnectionProfile] = []

    /// 当前选中的连接
    var activeConnectionID: String?

    /// 全局传输队列
    var transferQueue = TransferQueue()

    /// 错误 toast(M5:非阻塞滑入,3s 自动消失)
    var errorToast: ErrorToast?

    /// 连接池(按 host+port+user 复用 SSH 会话)
    let sessionPool = SSHSessionPool()

    struct ErrorToast: Identifiable {
        let id = UUID()
        let message: String
    }
}
