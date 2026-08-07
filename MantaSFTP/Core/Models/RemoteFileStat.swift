//
//  RemoteFileStat.swift
//  MantaSFTP
//
//  远端文件属性快照(断点续传用)。
//

import Foundation

/// 远端文件属性快照。
public struct RemoteFileStat: Equatable {
    public var size: Int64
    public var mtime: Int64   // 修改时间,作断点续传乐观锁 version token
    public var mode: Int32

    public init(size: Int64, mtime: Int64, mode: Int32) {
        self.size = size
        self.mtime = mtime
        self.mode = mode
    }
}
