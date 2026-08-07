//
//  ResumeToken.swift
//  MantaSFTP
//
//  断点续传的乐观锁 version token。
//
//  策略(参考 termo 已验证模式):
//  - 上传前 stat 远端文件,记录 (mtime, size) 作为 version token。
//  - 续传前再次 stat,若 token 不变则 offset seek 续传;若变了说明远端被改,
//    触发 overwrite/skip 策略询问,绝不盲目覆盖。
//

import Foundation

/// 断点续传的乐观锁 token。
public struct ResumeToken: Equatable {
    public let mtime: Int64
    public let size: Int64

    public init(stat: RemoteFileStat) {
        self.mtime = stat.mtime
        self.size = stat.size
    }

    public init(mtime: Int64, size: Int64) {
        self.mtime = mtime
        self.size = size
    }
}

/// 续传冲突时的用户决策。
public enum OverwritePolicy {
    case overwrite
    case skip
    case overwriteAll
    case skipAll
    case cancel
}
