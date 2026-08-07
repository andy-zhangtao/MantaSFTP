//
//  ConnectionsView.swift
//  MantaSFTP
//
//  侧边栏连接列表。展示已保存连接,点击选中,右键删除,+ 新建。
//  密码/passphrase 存 Keychain,配置存 Application Support。
//
//  动效(M5):
//  - 状态点:Animations.spring 透明度过渡
//  - 删除:withAnimation(Animations.listAnimation) 滑出
//

import SwiftUI

struct ConnectionsView: View {
    @Environment(AppState.self) private var state
    @State private var showingForm = false

    var body: some View {
        List(selection: Binding(
            get: { state.activeConnectionID },
            set: { state.activeConnectionID = $0 }
        )) {
            ForEach(state.connections) { connection in
                HStack {
                    Image(systemName: "server.rack")
                        .foregroundStyle(.secondary)
                    Text(connection.name)
                    Spacer()
                    Circle()
                        .fill(isConnected(connection.id) ? Color.green : Color.gray.opacity(0.3))
                        .frame(width: 6, height: 6)
                        .animation(Animations.spring, value: state.activeConnectionID)
                }
                .tag(connection.id)
                .contextMenu {
                    Button("删除", role: .destructive) {
                        withAnimation(Animations.listAnimation) {
                            state.removeConnection(connection.id)
                        }
                    }
                }
            }
        }
        .frame(minWidth: 200)
        .animation(Animations.listAnimation, value: state.connections.count)
        .toolbar {
            ToolbarItem {
                Button {
                    showingForm = true
                } label: {
                    Label("新建连接", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showingForm) {
            ConnectionFormView { profile, password, passphrase in
                state.addConnection(profile)
                if let pw = password {
                    Credentials.savePassword(pw, for: profile.id)
                }
                if let pp = passphrase {
                    Credentials.savePassphrase(pp, for: profile.id)
                }
                withAnimation(Animations.spring) {
                    state.activeConnectionID = profile.id
                }
            }
        }
        .overlay {
            if state.connections.isEmpty {
                ContentUnavailableView(
                    "还没有连接",
                    systemImage: "server.rack",
                    description: Text("点 + 新建一个 SFTP 连接")
                )
                .transition(.opacity)
            }
        }
    }

    /// 连接是否活跃(选中的连接视为活跃)。
    private func isConnected(_ id: String) -> Bool {
        state.activeConnectionID == id
    }
}
