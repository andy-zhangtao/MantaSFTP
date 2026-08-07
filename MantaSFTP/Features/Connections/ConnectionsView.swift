//
//  ConnectionsView.swift
//  MantaSFTP
//
//  连接管理:侧边栏连接列表 + 新建/编辑连接表单。
//
//  M3 实现:NavigationSplitView 左栏,展示已保存连接,点击进入浏览。
//

import SwiftUI

struct ConnectionsView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        // M3: List(state.connections) + 新建按钮 + 编辑表单
        Text("Connections (M3)")
    }
}

#Preview {
    ConnectionsView()
        .environment(AppState())
}
