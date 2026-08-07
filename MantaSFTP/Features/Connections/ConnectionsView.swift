//
//  ConnectionsView.swift
//  MantaSFTP
//
//  侧边栏连接列表。展示已保存连接,点击选中,右键删除,+ 新建。
//  密码/passphrase 存 Keychain,配置存 Application Support。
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
                        .fill(.green)
                        .frame(width: 6, height: 6)
                        .opacity(isConnected(connection.id) ? 1 : 0)
                }
                .tag(connection.id)
                .contextMenu {
                    Button("删除", role: .destructive) {
                        state.removeConnection(connection.id)
                    }
                }
            }
        }
        .frame(minWidth: 200)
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
                // 保存连接配置
                state.addConnection(profile)
                // 密码/passphrase 存 Keychain
                if let pw = password {
                    Credentials.savePassword(pw, for: profile.id)
                }
                if let pp = passphrase {
                    Credentials.savePassphrase(pp, for: profile.id)
                }
                // 自动选中
                state.activeConnectionID = profile.id
            }
        }
        .overlay {
            if state.connections.isEmpty {
                ContentUnavailableView(
                    "还没有连接",
                    systemImage: "server.rack",
                    description: Text("点 + 新建一个 SFTP 连接")
                )
            }
        }
    }

    /// 检查连接是否已建立会话(简化判断:M4 统一用 sessionPool 后,无法直接查;
    /// 这里用 activeConnectionID 作为近似)。
    private func isConnected(_ id: String) -> Bool {
        state.activeConnectionID == id
    }
}
