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
//  - 连接按钮:选中节点时显示醒目"连接"按钮,双击也可连接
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
                    status: state.testStatuses[connection.id] ?? .untested,
                    isActive: state.activeConnectionID == connection.id
                )
                .tag(connection.id)
                .contextMenu {
                    Button("连接") {
                        connectTo(connection.id)
                    }
                    Button("测试连接") {
                        Task { await state.testSavedConnection(connection.id) }
                    }
                    Divider()
                    Button("编辑...") {
                        editingProfile = connection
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
        .safeAreaInset(edge: .bottom) {
            // 底部醒目连接按钮
            if let id = state.activeConnectionID {
                Button {
                    connectTo(id)
                } label: {
                    Label("连接到选中节点", systemImage: "arrow.right.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, Theme.Spacing.comfortable)
                .padding(.bottom, Theme.Spacing.standard)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Text("选择一个节点或新建连接")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 8)
            }
        }
        .animation(Animations.spring, value: state.activeConnectionID)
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
                EmptyStateView(
                    systemImage: "server.rack",
                    title: "还没有连接",
                    description: "点 + 新建一个 SFTP 连接",
                    actionTitle: "新建连接",
                    action: { showingForm = true }
                )
                .transition(.opacity)
            }
        }
    }

    // MARK: - 操作

    /// 连接到指定节点。
    /// 设置 activeConnectionID 并触发强制重连:
    /// 如果节点已选中(activeConnectionID 未变),SwiftUI 不会重建 BrowserView,
    /// 必须通过 connectionAttempt 计数强制 .task(id:) 重新执行。
    private func connectTo(_ id: String) {
        withAnimation(Animations.spring) {
            state.activeConnectionID = id
        }
        // 即使 activeConnectionID 没变,也强制 BrowserView 重新连接
        state.forceReconnect()
    }

    // MARK: - Sheets

    private var newConnectionSheet: some View {
        ConnectionFormView(
            onSave: { profile, password, passphrase, keyBookmark in
                state.addConnection(profile)
                if let pw = password { Credentials.savePassword(pw, for: profile.id) }
                if let pp = passphrase { Credentials.savePassphrase(pp, for: profile.id) }
                if let bm = keyBookmark { Credentials.savePrivateKeyBookmark(bm, for: profile.id) }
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
            onSave: { updatedProfile, password, passphrase, keyBookmark in
                state.updateConnection(updatedProfile)
                if let pw = password { Credentials.savePassword(pw, for: updatedProfile.id) }
                if let pp = passphrase { Credentials.savePassphrase(pp, for: updatedProfile.id) }
                if let bm = keyBookmark { Credentials.savePrivateKeyBookmark(bm, for: updatedProfile.id) }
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
    let isActive: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "server.rack")
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)

            Text(connection.name)
                .fontWeight(isActive ? .medium : .regular)

            Spacer()

            statusIndicator

            // 选中时显示醒目"连接"按钮
            if isActive {
                Text("已连接")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Animations.spring, value: isActive)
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
