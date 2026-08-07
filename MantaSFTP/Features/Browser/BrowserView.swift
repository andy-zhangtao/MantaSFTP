//
//  BrowserView.swift
//  MantaSFTP
//
//  远程文件浏览:Table 列表 + 双栏(本地/远程)。
//
//  性能要点(WWDC23):
//  - 用 Table(of: RemoteEntry.self),自动虚拟化与滚动优化。
//  - ForEach 用 entry.id(完整路径),绝不用 index 或 UUID() 计算属性。
//  - 过滤/排序移到 model 层并缓存,不在 body 内 filter。
//
//  动效:
//  - 目录切换:内容 .opacity + .move 过渡。
//  - 拖入高亮:onDrop 状态驱动 scaleEffect + shadow(M5)。
//  - 拖出到 Finder:NSFilePromiseProvider(AppKit,远端未下载按需 promise)。
//

import SwiftUI

struct BrowserView: View {
    let connection: ConnectionProfile

    var body: some View {
        // M3: Table(of: RemoteEntry.self) + 工具栏(路径/刷新/上传)
        Text("Browser (M3)")
    }
}
