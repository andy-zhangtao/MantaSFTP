//
//  TransferPanelView.swift
//  MantaSFTP
//
//  传输面板:常驻窗口底部,展示所有传输任务及进度。
//
//  动效:
//  - 进度条绑 @Observable 的采样值(经 ProgressSampler 节流)。
//  - 任务增删用 withAnimation 包数据变更,SwiftUI 自动 diff 动画。
//  - 暂停/恢复:按钮 symbolEffect morph + 进度条半透明。
//  - 完成:对勾淡入。
//  - 错误:非阻塞 toast 滑入,3s 自动消失。
//

import SwiftUI

struct TransferPanelView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        // M3: List(state.transferQueue.jobs) + 进度条 + 暂停/取消按钮
        Text("Transfers (M3)")
    }
}
