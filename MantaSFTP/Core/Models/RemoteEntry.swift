//
//  RemoteEntry.swift
//  MantaSFTP
//
//  远程目录条目。
//
//  SwiftUI 性能铁律(WWDC23):
//  - id 必须稳定且廉价。用 path 作 id(目录内唯一),绝不用 UUID() 计算属性或数组 index。
//  - ForEach 元素视图数量恒定,避免 lopsided 分支。
//

import Foundation

/// 远程目录的一个条目(文件或目录)。
struct RemoteEntry: Identifiable, Hashable {
    /// 稳定唯一标识:完整路径。List/Table 的 ForEach 必须用此 id。
    let id: String
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64
    let mtime: Date
    let permissions: String
}
