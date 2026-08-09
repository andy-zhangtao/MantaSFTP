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

            // "前往"菜单:键盘全流程导航
            BrowserNavigationCommands()
        }
    }
}

// MARK: - 焦点状态

/// 当前浏览器视图的焦点状态(供"前往"命令菜单读取)。
/// 用结构体而非直接暴露 VM:选中变化时 Equatable 差异触发命令菜单刷新。
struct BrowserFocusState: Equatable {
    let viewModel: BrowserViewModel
    let selection: Set<RemoteEntry.ID>

    static func == (lhs: BrowserFocusState, rhs: BrowserFocusState) -> Bool {
        lhs.viewModel === rhs.viewModel && lhs.selection == rhs.selection
    }
}

private struct BrowserFocusKey: FocusedValueKey {
    typealias Value = BrowserFocusState
}

extension FocusedValues {
    var browserFocus: BrowserFocusState? {
        get { self[BrowserFocusKey.self] }
        set { self[BrowserFocusKey.self] = newValue }
    }
}

// MARK: - 前往菜单

/// "前往"命令菜单:心流关键——手不离键盘完成浏览。
/// Enter 进入选中目录、⌘[ 后退、⌘↑ 上级、⌘R 刷新。
/// 通过 @FocusedValue 只作用于当前聚焦窗口的浏览器。
private struct BrowserNavigationCommands: Commands {
    @FocusedValue(\.browserFocus) private var focus: BrowserFocusState?

    var body: some Commands {
        CommandMenu("前往") {
            Button("进入目录") {
                withAnimation(Animations.spring) {
                    focus?.viewModel.enterSelectedDirectory()
                }
            }
            .keyboardShortcut(.return, modifiers: [])
            .disabled(focus?.selection.isEmpty ?? true)

            Button("上级目录") {
                withAnimation(Animations.spring) {
                    focus?.viewModel.goToParent()
                }
            }
            .keyboardShortcut(.upArrow, modifiers: .command)

            Button("后退") {
                withAnimation(Animations.spring) {
                    focus?.viewModel.goBack()
                }
            }
            .keyboardShortcut("[", modifiers: .command)

            Divider()

            Button("刷新") {
                focus?.viewModel.refresh()
            }
            .keyboardShortcut("r", modifiers: .command)
        }
    }
}
