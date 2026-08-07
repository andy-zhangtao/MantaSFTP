//
//  MainView.swift
//  MantaSFTP
//
//  主视图:三栏布局。
//  - 左:连接列表(ConnectionsView)
//  - 右:文件浏览(BrowserView)
//  - 底:传输面板(TransferPanelView,通过 safeAreaInset 常驻)
//

import SwiftUI

struct MainView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        NavigationSplitView {
            ConnectionsView()
        } detail: {
            if let connectionID = state.activeConnectionID,
               let connection = state.connections.first(where: { $0.id == connectionID }) {
                BrowserView(connection: connection)
            } else {
                ContentUnavailableView(
                    "选择一个连接",
                    systemImage: "server.rack",
                    description: Text("从左侧选择或新建一个 SFTP 连接")
                )
            }
        }
        .safeAreaInset(edge: .bottom) {
            TransferPanelView()
        }
        .overlay(alignment: .top) {
            if let toast = state.errorToast {
                ErrorToastView(message: toast.message) {
                    state.errorToast = nil
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .padding()
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.errorToast)
    }
}

private struct ErrorToastView: View {
    let message: String
    var onDismiss: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(message)
                .lineLimit(2)
            Spacer()
            Button("关闭", action: onDismiss)
                .buttonStyle(.borderless)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .shadow(radius: 4)
        .onAppear {
            // 3 秒后自动消失
            Task {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                onDismiss()
            }
        }
    }
}
