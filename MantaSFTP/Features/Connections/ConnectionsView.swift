//
//  ConnectionsView.swift
//  MantaSFTP
//
//  侧边栏连接列表。展示已保存连接,点击选中,右键删除,+ 新建。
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
                    if state.activeSessions[connection.id] != nil {
                        Circle()
                            .fill(.green)
                            .frame(width: 6, height: 6)
                    }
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
            ConnectionFormView { profile, password in
                state.addConnection(profile)
                if let pw = password {
                    state.passwordStore[profile.id] = pw
                }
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
}
