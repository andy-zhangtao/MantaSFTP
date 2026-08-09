//
//  EmptyStateView.swift
//  MantaSFTP
//
//  统一空状态组件:图标脉冲微动 + 标题 + 描述 + 可选操作按钮。
//  替代系统默认 ContentUnavailableView,让"第一眼"有品牌温度。
//  克制:仅原生 symbolEffect,不引入 Lottie 等动画库。
//

import SwiftUI

/// 空状态视图:连接未选中、无连接、空目录、加载失败等。
struct EmptyStateView: View {
    let systemImage: String
    let title: String
    var description: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: Theme.Spacing.comfortable) {
            Image(systemName: systemImage)
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(.tertiary)
                .symbolEffect(.pulse)

            Text(title)
                .font(.headline)

            if let description {
                Text(description)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(Theme.Spacing.loose)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    EmptyStateView(
        systemImage: "server.rack",
        title: "选择一个连接",
        description: "从左侧选择或新建一个 SFTP 连接"
    )
}
