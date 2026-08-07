//
//  MantaSFTPApp.swift
//  MantaSFTP
//
//  应用入口。负责窗口生命周期、菜单栏常驻指示灯、全局状态注入。
//
//  设计要点:
//  - 单窗口为主,菜单栏常驻一个"呼吸指示灯"反映连接/传输状态(M5 动效)。
//  - AppState 作为 @Observable 注入环境,避免层层 prop drilling。
//

import SwiftUI

@main
struct MantaSFTPApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
        }
        .commands {
            // 命令菜单(M4 起补齐:新建连接、传输、偏好设置等)
            CommandGroup(replacing: .newItem) {}
        }

        // 菜单栏常驻(M5):状态指示灯 + 快速连接
        // MenuBarExtra("MantaSFTP", systemImage: "manta.fill") { ... }
    }
}

private struct ContentView: View {
    var body: some View {
        // M3 起替换为真正的三栏 NavigationSplitView(连接列表 / 浏览 / 传输面板)
        Text("MantaSFTP")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
