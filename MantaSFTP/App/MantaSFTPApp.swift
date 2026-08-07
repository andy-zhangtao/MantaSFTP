//
//  MantaSFTPApp.swift
//  MantaSFTP
//
//  应用入口。负责窗口生命周期、全局状态注入。
//
//  设计要点:
//  - 单窗口为主,菜单栏常驻指示灯(M5)。
//  - AppState 作为 @Observable 注入环境,避免层层 prop drilling。
//

import SwiftUI

@main
struct MantaSFTPApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            MainView()
                .environment(appState)
                .frame(minWidth: 800, minHeight: 500)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建连接") {
                    appState.activeConnectionID = nil
                    // 触发 ConnectionsView 的 sheet(M3: 通过 notification 或 binding)
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }
    }
}
