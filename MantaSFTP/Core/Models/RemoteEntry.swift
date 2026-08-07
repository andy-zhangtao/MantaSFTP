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
public struct RemoteEntry: Identifiable, Hashable {
    /// 稳定唯一标识:完整路径。List/Table 的 ForEach 必须用此 id。
    public let id: String
    public let name: String
    public let path: String
    public let isDirectory: Bool
    public let size: Int64
    public let mtime: Date
    public let permissions: String

    public init(id: String, name: String, path: String, isDirectory: Bool,
                size: Int64, mtime: Date, permissions: String) {
        self.id = id
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.size = size
        self.mtime = mtime
        self.permissions = permissions
    }
}
