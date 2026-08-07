//
//  MainView.swift
//  MantaSFTP
//
//  主视图:三栏布局。
//  - 左:连接列表(ConnectionsView)
//  - 右:文件浏览(BrowserView)
//  - 底:传输面板(TransferPanelView,通过 safeAreaInset 常驻)
//  - Host key 确认弹窗(首次连接/密钥不匹配时)
//

import SwiftUI

struct MainView: View {
    @Environment(AppState.self) private var state
    @State private var hostKeyAlert: HostKeyAlertState?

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
}

private struct HostKeyAlertState {
    let host: String
    let fingerprint: String
    let isMismatch: Bool
    var accept: Bool = false
    let continuation: CheckedContinuation<Bool, Never>?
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
            Task {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                onDismiss()
            }
        }
    }
}
