//
//  ConnectionsView.swift
//  MantaSFTP
//
//  侧边栏连接列表。展示已保存连接,点击选中,右键删除/编辑,+ 新建。
//  密码/passphrase 存 Keychain,配置存 Application Support。
//
//  M6:
//  - 颜色标记测试状态(绿=通过,红=失败,灰=未测试,黄=测试中)
//  - 右键编辑节点
//

import SwiftUI

struct ConnectionsView: View {
    @Environment(AppState.self) private var state
    @State private var showingForm = false
    @State private var editingProfile: ConnectionProfile?

    var body: some View {
        List(selection: Binding(
            get: { state.activeConnectionID },
            set: { state.activeConnectionID = $0 }
        )) {
            ForEach(state.connections) { connection in
                ConnectionRow(
                    connection: connection,
                    status: state.testStatuses[connection.id] ?? .untested
                )
                .tag(connection.id)
                .contextMenu {
                    Button("编辑...") {
                        editingProfile = connection
                    }
                    Button("测试连接") {
                        Task { await state.testSavedConnection(connection.id) }
                    }
                    Divider()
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
        .animation(Animations.spring, value: state.testStatuses)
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
            newConnectionSheet
        }
        .sheet(item: $editingProfile) { profile in
            editConnectionSheet(for: profile)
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

    // MARK: - Sheets

    private var newConnectionSheet: some View {
        ConnectionFormView(
            onSave: { profile, password, passphrase in
                state.addConnection(profile)
                if let pw = password { Credentials.savePassword(pw, for: profile.id) }
                if let pp = passphrase { Credentials.savePassphrase(pp, for: profile.id) }
                withAnimation(Animations.spring) {
                    state.activeConnectionID = profile.id
                }
            },
            onTest: { profile, password, passphrase in
                await state.testConnection(profile: profile, password: password, passphrase: passphrase)
                return state.testStatuses[profile.id] ?? .untested
            },
            existingProfile: nil
        )
    }

    private func editConnectionSheet(for profile: ConnectionProfile) -> some View {
        ConnectionFormView(
            onSave: { updatedProfile, password, passphrase in
                state.updateConnection(updatedProfile)
                if let pw = password { Credentials.savePassword(pw, for: updatedProfile.id) }
                if let pp = passphrase { Credentials.savePassphrase(pp, for: updatedProfile.id) }
            },
            onTest: { testProfile, password, passphrase in
                await state.testConnection(profile: testProfile, password: password, passphrase: passphrase)
                return state.testStatuses[testProfile.id] ?? .untested
            },
            existingProfile: profile
        )
    }
}

/// 连接列表行(拆分避免编译器超时)。
private struct ConnectionRow: View {
    let connection: ConnectionProfile
    let status: ConnectionTestStatus

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "server.rack")
                .foregroundStyle(.secondary)
            Text(connection.name)
            Spacer()
            statusIndicator
        }
    }

    @ViewBuilder
    private var statusIndicator: some View {
        switch status {
        case .untested:
            Circle()
                .fill(Color.gray.opacity(0.3))
                .frame(width: 8, height: 8)
        case .testing:
            ProgressView()
                .controlSize(.mini)
                .frame(width: 8, height: 8)
        case .passed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.system(size: 12))
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
                .font(.system(size: 12))
        }
    }
}
