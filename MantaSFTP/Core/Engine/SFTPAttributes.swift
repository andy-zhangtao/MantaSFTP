//
//  SFTPAttributes.swift
//  MantaSFTP
//
//  SFTP 文件属性的纯逻辑解析层。
//
//  设计:不直接依赖 libssh2 的 C 结构(那样测试就要 import libssh2)。
//  定义纯 Swift 的 SFTPAttributeValues,SFTPSession 负责 C struct -> 中间结构,
//  解析逻辑(目录判断/权限字符串/时间)全部在纯 Swift 侧,可单测。
//

import Foundation

/// libssh2 属性位的 Swift 镜像(值与 libssh2_sftp.h 一致,纯 Swift,测试不需 import C 库)。
public enum SFTPAttrFlags {
    public static let size: UInt32        = 0x00000001
    public static let uidGid: UInt32      = 0x00000002
    public static let permissions: UInt32 = 0x00000004
    public static let acmodtime: UInt32   = 0x00000008
}

/// 文件类型位掩码(与 libssh2 一致,八进制)。
public enum SFTPFileType {
    public static let mask: UInt32   = 0o170000
    public static let dir: UInt32    = 0o040000
    public static let regular: UInt32 = 0o100000
    public static let link: UInt32   = 0o120000
    public static let fifo: UInt32   = 0o010000
    public static let char: UInt32   = 0o020000
    public static let block: UInt32  = 0o060000
    public static let socket: UInt32 = 0o140000
}

/// 权限位(owner/group/other 各 rwx)。
public enum SFTPPermissionBits {
    public static let ownerRead: UInt32  = 0o400
    public static let ownerWrite: UInt32 = 0o200
    public static let ownerExec: UInt32  = 0o100
    public static let groupRead: UInt32  = 0o040
    public static let groupWrite: UInt32 = 0o020
    public static let groupExec: UInt32  = 0o010
    public static let otherRead: UInt32  = 0o004
    public static let otherWrite: UInt32 = 0o002
    public static let otherExec: UInt32  = 0o001
}

/// 从 libssh2 读取的原始属性值(已转成 Swift 类型,无 C 依赖)。
public struct SFTPAttributeValues: Equatable {
    public var flags: UInt32
    public var filesize: UInt64
    public var uid: UInt32
    public var gid: UInt32
    public var permissions: UInt32
    public var atime: UInt32
    public var mtime: UInt32

    public init(flags: UInt32 = 0, filesize: UInt64 = 0, uid: UInt32 = 0,
                gid: UInt32 = 0, permissions: UInt32 = 0,
                atime: UInt32 = 0, mtime: UInt32 = 0) {
        self.flags = flags
        self.filesize = filesize
        self.uid = uid
        self.gid = gid
        self.permissions = permissions
        self.atime = atime
        self.mtime = mtime
    }
}

/// 纯逻辑解析器:把 SFTPAttributeValues 转成业务模型。无副作用、无 I/O,可单测。
public enum SFTPAttributesParser {

    /// 是否目录。
    public static func isDirectory(_ values: SFTPAttributeValues) -> Bool {
        guard hasPermissions(values) else { return false }
        return (values.permissions & SFTPFileType.mask) == SFTPFileType.dir
    }

    /// 是否普通文件。
    public static func isRegularFile(_ values: SFTPAttributeValues) -> Bool {
        guard hasPermissions(values) else { return false }
        return (values.permissions & SFTPFileType.mask) == SFTPFileType.regular
    }

    /// 是否符号链接。
    public static func isSymbolicLink(_ values: SFTPAttributeValues) -> Bool {
        guard hasPermissions(values) else { return false }
        return (values.permissions & SFTPFileType.mask) == SFTPFileType.link
    }

    /// 文件大小(仅当 size 标志位有效)。
    public static func fileSize(_ values: SFTPAttributeValues) -> Int64? {
        guard values.flags & SFTPAttrFlags.size != 0 else { return nil }
        return Int64(bitPattern: values.filesize)
    }

    /// 修改时间(仅当 acmodtime 标志位有效)。
    public static func modificationDate(_ values: SFTPAttributeValues) -> Date? {
        guard values.flags & SFTPAttrFlags.acmodtime != 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(values.mtime))
    }

    /// 访问时间(仅当 acmodtime 标志位有效)。
    public static func accessDate(_ values: SFTPAttributeValues) -> Date? {
        guard values.flags & SFTPAttrFlags.acmodtime != 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(values.atime))
    }

    /// 格式化权限为 `rwxr-xr-x` 风格字符串(9 位,不含类型位)。
    public static func permissionString(_ values: SFTPAttributeValues) -> String {
        guard hasPermissions(values) else { return "---------" }
        return permissionString(from: values.permissions)
    }

    /// 把权限位格式化为 9 位 rwx 字符串。纯函数,可独立测试。
    public static func permissionString(from permissions: UInt32) -> String {
        var result = ""
        result += bit(permissions, SFTPPermissionBits.ownerRead,  "r")
        result += bit(permissions, SFTPPermissionBits.ownerWrite, "w")
        result += bit(permissions, SFTPPermissionBits.ownerExec,  "x")
        result += bit(permissions, SFTPPermissionBits.groupRead,  "r")
        result += bit(permissions, SFTPPermissionBits.groupWrite, "w")
        result += bit(permissions, SFTPPermissionBits.groupExec,  "x")
        result += bit(permissions, SFTPPermissionBits.otherRead,  "r")
        result += bit(permissions, SFTPPermissionBits.otherWrite, "w")
        result += bit(permissions, SFTPPermissionBits.otherExec,  "x")
        return result
    }

    /// 把属性值转成 RemoteEntry(给定 name 和 parentPath)。
    public static func makeRemoteEntry(name: String, parentPath: String, values: SFTPAttributeValues) -> RemoteEntry {
        let path = SFTPPath.join(parent: parentPath, component: name)
        return RemoteEntry(
            id: path,
            name: name,
            path: path,
            isDirectory: isDirectory(values),
            size: fileSize(values) ?? 0,
            mtime: modificationDate(values) ?? Date(timeIntervalSince1970: 0),
            permissions: permissionString(values)
        )
    }

    /// 把属性值转成 RemoteFileStat(断点续传用)。
    public static func makeFileStat(_ values: SFTPAttributeValues) -> RemoteFileStat {
        RemoteFileStat(
            size: fileSize(values) ?? 0,
            mtime: Int64(values.mtime),
            mode: Int32(bitPattern: values.permissions)
        )
    }

    // MARK: - Private

    private static func hasPermissions(_ values: SFTPAttributeValues) -> Bool {
        values.flags & SFTPAttrFlags.permissions != 0
    }

    private static func bit(_ permissions: UInt32, _ mask: UInt32, _ char: String) -> String {
        (permissions & mask != 0) ? char : "-"
    }
}
