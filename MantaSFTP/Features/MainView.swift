//
//  MainView.swift
//  MantaSFTP
//
//  主视图:三栏布局。
//  - 左:连接列表(ConnectionsView)
//  - 右:文件浏览(BrowserView)
//  - 底:传输面板(TransferPanelView,通过 safeAreaInset 常驻)
//  - Host key 确认弹窗 + 错误 toast(Animations 统一曲线)
//

import SwiftUI

struct MainView: View {
    @Environment(AppState.self) private var state
    @State private var hostKeyAlert: HostKeyAlertState?
    @State private var dismissTask: Task<Void, Never>?

    var body: some View {
        NavigationSplitView {
            ConnectionsView()
        } detail: {
            if let connectionID = state.activeConnectionID,
               let connection = state.connections.first(where: { $0.id == connectionID }) {
                BrowserView(connection: connection)
                    // .id 强制按连接重建(修复切换连接时旧文件列表残留)
                    // .transition 连接切换平滑过渡(Reduce Motion 下自动降级)
                    .id(connectionID)
                    .transition(Animations.transition)
            } else {
                EmptyStateView(
                    systemImage: "server.rack",
                    title: "选择一个连接",
                    description: "从左侧选择或新建一个 SFTP 连接"
                )
                .transition(.opacity)
            }
        }
        .animation(Animations.spring, value: state.activeConnectionID)
        .safeAreaInset(edge: .bottom) {
            TransferPanelView()
        }
        .overlay(alignment: .top) {
            if let toast = state.errorToast {
                ErrorToastView(message: toast.message) {
                    withAnimation(Animations.spring) {
                        state.errorToast = nil
                    }
                }
                .transition(Animations.toast)
                .padding()
            }
        }
        .animation(Animations.spring, value: state.errorToast?.id)
        .alert("主机密钥确认", isPresented: Binding(
            get: { hostKeyAlert != nil },
            set: { if !$0 { hostKeyAlert = nil } }
        )) {
            Button("信任并连接", role: .none) {
                hostKeyAlert?.continuation?.resume(returning: true)
                hostKeyAlert = nil
            }
            Button("拒绝", role: .cancel) {
                hostKeyAlert?.continuation?.resume(returning: false)
                hostKeyAlert = nil
            }
        } message: {
            if let alert = hostKeyAlert {
                if alert.isMismatch {
                    Text("⚠️ \(alert.host) 的主机密钥已变更!\n\n旧指纹: \(alert.fingerprint.prefix(32))...\n\n这可能是中间人攻击。确认安全才可信任。")
                } else {
                    Text("首次连接 \(alert.host)。\n\n主机密钥指纹: \(alert.fingerprint.prefix(32))...\n\n确认信任此服务器?")
                }
            }
        }
        .onAppear {
            setupHostKeyHandler()
        }
        .onChange(of: state.errorToast?.id) { _, _ in
            scheduleToastDismiss()
        }
    }

    private func setupHostKeyHandler() {
        state.hostKeyConfirmationHandler = { host, fingerprint, isMismatch in
            await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                DispatchQueue.main.async {
                    hostKeyAlert = HostKeyAlertState(
                        host: host, fingerprint: fingerprint,
                        isMismatch: isMismatch, continuation: cont
                    )
                }
            }
        }
    }

    /// 自动消失 toast,取消旧的 dismiss task 防竞态。
    private func scheduleToastDismiss() {
        dismissTask?.cancel()
        guard state.errorToast != nil else { return }
        dismissTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(Animations.spring) {
                    state.errorToast = nil
                }
            }
        }
    }
}

private struct HostKeyAlertState {
    let host: String
    let fingerprint: String
    let isMismatch: Bool
    let continuation: CheckedContinuation<Bool, Never>?
}

private struct ErrorToastView: View {
    let message: String
    var onDismiss: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
                .symbolEffect(.bounce)
            Text(message)
                .lineLimit(2)
            Spacer()
            Button("关闭", action: onDismiss)
                .buttonStyle(.borderless)
        }
        .padding(Theme.Spacing.comfortable)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.CornerRadius.large))
        .shadow(radius: 4)
    }
}
