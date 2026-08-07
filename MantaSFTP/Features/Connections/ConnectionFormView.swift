//
//  ConnectionFormView.swift
//  MantaSFTP
//
//  新建/编辑连接的表单弹窗(sheet)。
//
//  填写:名称/host/port/user/密码/认证方式。
//  点"连接"保存配置 + 回调(由父视图触发连接)。
//

import SwiftUI

struct ConnectionFormView: View {
    @Environment(\.dismiss) private var dismiss

    var onSave: (ConnectionProfile, String?) -> Void

    @State private var name = ""
    @State private var host = ""
    @State private var port = 22
    @State private var user = ""
    @State private var password = ""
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
                    } else {
                        TextField("私钥路径", text: $privateKeyPath)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("连接") {
                    let profile = ConnectionProfile(
                        id: ConnectionProfileStore.generateID(),
                        name: name, host: host, port: port,
                        user: user, authMethod: authMethod,
                        defaultRemotePath: defaultRemotePath.isEmpty ? nil : defaultRemotePath
                    )
                    let pw = authMethod == .password ? password : nil
                    onSave(profile, pw)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
        }
        .padding()
        .frame(width: 480, height: 420)
    }
}

#Preview {
    ConnectionFormView { _, _ in }
}
