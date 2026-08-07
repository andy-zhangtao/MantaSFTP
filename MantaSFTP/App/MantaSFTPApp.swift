//
//  MantaSFTPApp.swift
//  MantaSFTP
//
//  应用入口。负责窗口生命周期、全局状态注入、Sparkle 自动更新。
//

import SwiftUI
import Sparkle

@main
struct MantaSFTPApp: App {
    @State private var appState = AppState()

    // Sparkle 自动更新控制器
    private let updaterController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )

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
                }
                .keyboardShortcut("n", modifiers: .command)
            }

            // Sparkle 检查更新菜单
            CommandGroup(after: .appSettings) {
                Button("检查更新...") {
                    updaterController.checkForUpdates(nil)
                }
                .keyboardShortcut("u", modifiers: .command)
            }
        }
    }
}
