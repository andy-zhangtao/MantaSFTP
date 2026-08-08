//
//  ConnectionFormView.swift
//  MantaSFTP
//
//  新建/编辑连接的表单弹窗(sheet)。
//
//  功能:
//  - 名称/host/port/user/密码/认证方式/私钥路径
//  - 公钥认证:文件选择器(NSOpenPanel)替代手填路径,解决沙盒问题
//  - 测试按钮:保存前测试连接,不通过也可保存
//  - 编辑模式:传入已有 profile 时填充表单,保存时更新而非新建
//

import SwiftUI
import AppKit

struct ConnectionFormView: View {
    @Environment(\.dismiss) private var dismiss

    /// 回调:(profile, password, passphrase, privateKeyBookmark) -> 保存
    var onSave: (ConnectionProfile, String?, String?, Data?) -> Void

    /// 测试回调:(profile, password, passphrase) -> async
    var onTest: (ConnectionProfile, String?, String?) async -> ConnectionTestStatus

    /// 编辑模式:传入已有 profile(新建时为 nil)
    var existingProfile: ConnectionProfile?

    @State private var name = ""
    @State private var host = ""
    @State private var port = 22
    @State private var user = ""
    @State private var password = ""
    @State private var passphrase = ""
    @State private var authMethod: ConnectionProfile.AuthMethod = .password
    @State private var privateKeyPath = ""
    @State private var privateKeyBookmark: Data?
    @State private var defaultRemotePath = "/"

    @State private var testStatus: ConnectionTestStatus = .untested
    @State private var isTesting = false

    private var isValid: Bool {
        !name.isEmpty && !host.isEmpty && !user.isEmpty &&
        (authMethod == .password ? !password.isEmpty : !privateKeyPath.isEmpty)
    }

    /// 构造当前 profile(不保存,用于测试和保存)。
    private var currentProfile: ConnectionProfile {
        ConnectionProfile(
            id: existingProfile?.id ?? ConnectionProfileStore.generateID(),
            name: name, host: host, port: port,
            user: user, authMethod: authMethod,
            privateKeyPath: authMethod == .publicKey ? privateKeyPath : nil,
            defaultRemotePath: defaultRemotePath.isEmpty ? nil : defaultRemotePath
        )
    }

    var body: some View {
        VStack(spacing: 20) {
            Text(existingProfile == nil ? "新建连接" : "编辑连接")
                .font(.headline)

            Form {
                Section("基本") {
                    TextField("名称", text: $name)
                    TextField("主机", text: $host)
                    Stepper("端口: \(port)", value: $port, in: 1...65535)
                    TextField("用户名", text: $user)
                    TextField("默认路径", text: $defaultRemotePath)
                }

                Section("认证") {
                    Picker("方式", selection: $authMethod) {
                        Text("密码").tag(ConnectionProfile.AuthMethod.password)
                        Text("公钥").tag(ConnectionProfile.AuthMethod.publicKey)
                    }
                    .pickerStyle(.segmented)

                    if authMethod == .password {
                        SecureField("密码", text: $password)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    } else {
                        // 私钥文件选择器(解决沙盒下手填路径找不到文件的问题)
                        HStack {
                            TextField("私钥路径", text: $privateKeyPath)
                                .textFieldStyle(.roundedBorder)
                                .disabled(true)
                            Button("选择...") {
                                pickPrivateKeyFile()
                            }
                        }
                        SecureField("私钥口令(可选)", text: $passphrase)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }

                // 测试状态
                Section {
                    testStatusRow
                }
            }
            .formStyle(.grouped)
            .animation(Animations.spring, value: authMethod)
            .animation(Animations.spring, value: testStatus)

            HStack {
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Spacer()

                // 测试按钮
                Button {
                    runTest()
                } label: {
                    if isTesting {
                        HStack(spacing: 4) {
                            ProgressView()
                                .controlSize(.small)
                            Text("测试中...")
                        }
                    } else {
                        Text("测试连接")
                    }
                }
                .disabled(!isValid || isTesting)

                // 保存按钮
                Button(existingProfile == nil ? "保存" : "更新") {
                    let pw = authMethod == .password ? password : nil
                    let pp = authMethod == .publicKey && !passphrase.isEmpty ? passphrase : nil
                    // 编辑模式未重新选私钥时,保留已有 bookmark
                    let bookmark = privateKeyBookmark
                    onSave(currentProfile, pw, pp, bookmark)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
        }
        .padding()
        .frame(width: 520, height: 520)
        .onAppear {
            // 编辑模式:填充已有配置
            if let profile = existingProfile {
                name = profile.name
                host = profile.host
                port = profile.port
                user = profile.user
                authMethod = profile.authMethod
                privateKeyPath = profile.privateKeyPath ?? ""
                defaultRemotePath = profile.defaultRemotePath ?? "/"

                // 从 Keychain 读已存密码/passphrase 填入
                if let pw = Credentials.loadPassword(for: profile.id) {
                    password = pw
                }
                if let pp = Credentials.loadPassphrase(for: profile.id) {
                    passphrase = pp
                }
                // 编辑模式:预载已有私钥 bookmark(未重新选择时保留)
                if let existing = Credentials.loadPrivateKeyBookmark(for: profile.id) {
                    privateKeyBookmark = existing
                }
            }
        }
    }

    // MARK: - 测试状态行

    @ViewBuilder
    private var testStatusRow: some View {
        HStack(spacing: 8) {
            switch testStatus {
            case .untested:
                Image(systemName: "circle.dashed")
                    .foregroundStyle(.secondary)
                Text("尚未测试")
                    .foregroundStyle(.secondary)
            case .testing:
                ProgressView()
                    .controlSize(.small)
                Text("正在测试连接...")
                    .foregroundStyle(.secondary)
            case .passed:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("连接成功")
                    .foregroundStyle(.green)
            case .failed(let message):
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
                Text(message)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
    }

    // MARK: - 操作

    /// 选择私钥文件(NSOpenPanel,解决沙盒问题)。
    private func pickPrivateKeyFile() {
        let panel = NSOpenPanel()
        panel.title = "选择私钥文件"
        panel.allowedContentTypes = [.data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = false

        // 默认打开 ~/.ssh 目录
        let sshDir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".ssh")
        if FileManager.default.fileExists(atPath: sshDir.path) {
            panel.directoryURL = sshDir
        }

        if panel.runModal() == .OK, let url = panel.url {
            // 生成 security-scoped bookmark。
            // 沙盒下 App 重启后 NSOpenPanel 选择的文件会失去访问权,
            // bookmark 允许跨会话还原访问权限。
            privateKeyPath = url.path
            let bookmark = try? url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            privateKeyBookmark = bookmark
            testStatus = .untested  // 换了私钥,之前的测试结果作废
        }
    }

    /// 运行连接测试。
    private func runTest() {
        guard isValid else { return }
        isTesting = true
        testStatus = .testing

        let profile = currentProfile
        let pw = authMethod == .password ? password : nil
        let pp = authMethod == .publicKey && !passphrase.isEmpty ? passphrase : nil

        Task {
            let result = await onTest(profile, pw, pp)
            await MainActor.run {
                testStatus = result
                isTesting = false
            }
        }
    }
}

#Preview {
    ConnectionFormView(
        onSave: { _, _, _, _ in },
        onTest: { _, _, _ in .passed }
    )
}
