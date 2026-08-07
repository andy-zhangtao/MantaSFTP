//
//  SFTPPath.swift
//  MantaSFTP
//
//  SFTP 远程路径工具。纯逻辑,无 I/O,可单测。
//
//  约定:路径以 / 分隔,根目录为 /,绝对路径。
//  不处理 ~ 或相对路径(SFTP 协议本身基于绝对路径)。
//

import Foundation

public enum SFTPPath {

    /// 拼接父路径与组件,自动处理斜杠。
    /// - Parameters:
    ///   - parent: 父目录,如 "/home/user"
    ///   - component: 子项名,如 "sites"
    /// - Returns: "/home/user/sites"
    public static func join(parent: String, component: String) -> String {
        guard !component.isEmpty else { return parent }
        if parent.isEmpty || parent == "/" {
            return "/" + component
        }
        if parent.hasSuffix("/") {
            return parent + component
        }
        return parent + "/" + component
    }

    /// 取父目录。
    /// "/" -> nil(根无父目录)
    /// "/home" -> "/"
    /// "/home/user/sites" -> "/home/user"
    public static func parent(of path: String) -> String? {
        let trimmed = trimTrailingSlash(path)
        guard trimmed != "/" else { return nil }
        guard let lastSlash = trimmed.lastIndex(of: "/") else { return nil }
        if lastSlash == trimmed.startIndex {
            return "/"
        }
        return String(trimmed[..<lastSlash])
    }

    /// 取最后一级名字。
    /// "/" -> nil
    /// "/home/user" -> "user"
    public static func basename(of path: String) -> String? {
        let trimmed = trimTrailingSlash(path)
        guard trimmed != "/" else { return nil }
        guard let lastSlash = trimmed.lastIndex(of: "/") else { return trimmed }
        return String(trimmed[trimmed.index(after: lastSlash)...])
    }

    /// 规范化路径:合并多余斜杠、去除尾部斜杠。
    /// "//home//user/" -> "/home/user"
    /// "/" -> "/"(根保留)
    public static func normalize(_ path: String) -> String {
        guard !path.isEmpty else { return "/" }
        let isAbsolute = path.hasPrefix("/")
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        let joined = components.joined(separator: "/")
        if isAbsolute {
            return "/" + joined
        }
        return joined.isEmpty ? "/" : joined
    }

    /// 去除尾部斜杠(根目录 "/" 保留)。
    public static func trimTrailingSlash(_ path: String) -> String {
        if path == "/" { return "/" }
        if path.hasSuffix("/") {
            return String(path.dropLast())
        }
        return path
    }
}
