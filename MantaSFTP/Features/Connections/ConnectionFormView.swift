//
//  ConnectionFormView.swift
//  MantaSFTP
//
//  新建/编辑连接的表单弹窗(sheet)。
//
//  填写:名称/host/port/user/密码/认证方式/私钥路径。
//  点"连接"保存配置 + 密码/passphrase 存 Keychain + 回调。
//

import SwiftUI

struct ConnectionFormView: View {
    @Environment(\.dismiss) private var dismiss

    /// 回调:(profile, password, passphrase)
    var onSave: (ConnectionProfile, String?, String?) -> Void

    @State private var name = ""
    @State private var host = ""
    @State private var port = 22
    @State private var user = ""
    @State private var password = ""
    @State private var passphrase = ""
    @State private var authMethod: ConnectionProfile.AuthMethod = .password
    @State private var privateKeyPath = ""
    @State private var defaultRemotePath = "/"

    private var isValid: Bool {
        !name.isEmpty && !host.isEmpty && !user.isEmpty &&
        (authMethod == .password ? !password.isEmpty : !privateKeyPath.isEmpty)
    }

    var body: some View {
        VStack(spacing: 20) {
            Text("新建连接")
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
                        TextField("私钥路径(如 ~/.ssh/id_rsa)", text: $privateKeyPath)
                            .textFieldStyle(.roundedBorder)
                        SecureField("私钥口令(可选)", text: $passphrase)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
            .formStyle(.grouped)
            .animation(Animations.spring, value: authMethod)

            HStack {
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("连接") {
                    let expandedKeyPath = expandTilde(privateKeyPath)
                    let profile = ConnectionProfile(
                        id: ConnectionProfileStore.generateID(),
                        name: name, host: host, port: port,
                        user: user, authMethod: authMethod,
                        privateKeyPath: authMethod == .publicKey ? expandedKeyPath : nil,
                        defaultRemotePath: defaultRemotePath.isEmpty ? nil : defaultRemotePath
                    )
                    let pw = authMethod == .password ? password : nil
                    let pp = authMethod == .publicKey && !passphrase.isEmpty ? passphrase : nil
                    onSave(profile, pw, pp)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
        }
        .padding()
        .frame(width: 480, height: 460)
    }

    /// 展开 ~ 为完整路径。
    private func expandTilde(_ path: String) -> String {
        if path.hasPrefix("~") {
            return NSString(string: path).expandingTildeInPath
        }
        return path
    }
}

#Preview {
    ConnectionFormView { _, _, _ in }
}
