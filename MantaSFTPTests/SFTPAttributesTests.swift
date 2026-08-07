//
//  SFTPAttributesTests.swift
//  MantaSFTPTests
//
//  SFTP 属性解析逻辑测试。
//

import XCTest
@testable import MantaSFTP

final class SFTPAttributesTests: XCTestCase {

    // MARK: - 目录判断

    func testIsDirectory() {
        var values = SFTPAttributeValues()
        values.flags = SFTPAttrFlags.permissions
        values.permissions = SFTPFileType.dir | 0o755
        XCTAssertTrue(SFTPAttributesParser.isDirectory(values), "目录权限位应为目录")
    }

    func testIsRegularFile() {
        var values = SFTPAttributeValues()
        values.flags = SFTPAttrFlags.permissions
        values.permissions = SFTPFileType.regular | 0o644
        XCTAssertTrue(SFTPAttributesParser.isRegularFile(values), "普通文件权限位应为文件")
    }

    func testIsSymbolicLink() {
        var values = SFTPAttributeValues()
        values.flags = SFTPAttrFlags.permissions
        values.permissions = SFTPFileType.link | 0o777
        XCTAssertTrue(SFTPAttributesParser.isSymbolicLink(values), "链接权限位应为链接")
    }

    func testIsDirectoryFalseWithoutPermissionsFlag() {
        var values = SFTPAttributeValues()
        values.flags = 0
        values.permissions = SFTPFileType.dir
        XCTAssertFalse(SFTPAttributesParser.isDirectory(values),
                       "无 permissions 标志位时不能判断文件类型")
    }

    // MARK: - 文件大小

    func testFileSizeWhenPresent() {
        var values = SFTPAttributeValues()
        values.flags = SFTPAttrFlags.size
        values.filesize = 4096
        XCTAssertEqual(SFTPAttributesParser.fileSize(values), 4096)
    }

    func testFileSizeNilWhenAbsent() {
        var values = SFTPAttributeValues()
        values.flags = 0
        values.filesize = 4096
        XCTAssertNil(SFTPAttributesParser.fileSize(values),
                     "无 size 标志位时应返回 nil")
    }

    func testFileSizeLargeValue() {
        var values = SFTPAttributeValues()
        values.flags = SFTPAttrFlags.size
        values.filesize = UInt64(Int64.max)
        XCTAssertEqual(SFTPAttributesParser.fileSize(values), Int64.max)
    }

    // MARK: - 时间

    func testModificationDate() {
        var values = SFTPAttributeValues()
        values.flags = SFTPAttrFlags.acmodtime
        values.mtime = 1_700_000_000
        let date = SFTPAttributesParser.modificationDate(values)
        XCTAssertEqual(date?.timeIntervalSince1970, 1_700_000_000)
    }

    func testAccessDate() {
        var values = SFTPAttributeValues()
        values.flags = SFTPAttrFlags.acmodtime
        values.atime = 1_700_000_100
        let date = SFTPAttributesParser.accessDate(values)
        XCTAssertEqual(date?.timeIntervalSince1970, 1_700_000_100)
    }

    func testModificationDateNilWhenAbsent() {
        var values = SFTPAttributeValues()
        values.flags = 0
        values.mtime = 999
        XCTAssertNil(SFTPAttributesParser.modificationDate(values))
    }

    // MARK: - 权限字符串

    func testPermissionString755() {
        let perms: UInt32 = SFTPFileType.regular | 0o755
        let str = SFTPAttributesParser.permissionString(from: perms)
        XCTAssertEqual(str, "rwxr-xr-x", "755 应为 rwxr-xr-x")
    }

    func testPermissionString644() {
        let perms: UInt32 = SFTPFileType.regular | 0o644
        let str = SFTPAttributesParser.permissionString(from: perms)
        XCTAssertEqual(str, "rw-r--r--", "644 应为 rw-r--r--")
    }

    func testPermissionString600() {
        let perms: UInt32 = 0o600
        let str = SFTPAttributesParser.permissionString(from: perms)
        XCTAssertEqual(str, "rw-------", "600 应为 rw-------")
    }

    func testPermissionString777() {
        let perms: UInt32 = 0o777
        let str = SFTPAttributesParser.permissionString(from: perms)
        XCTAssertEqual(str, "rwxrwxrwx", "777 应为 rwxrwxrwx")
    }

    func testPermissionString000() {
        let perms: UInt32 = 0o000
        let str = SFTPAttributesParser.permissionString(from: perms)
        XCTAssertEqual(str, "---------", "000 应为 ---------")
    }

    func testPermissionStringNoFlag() {
        var values = SFTPAttributeValues()
        values.flags = 0
        values.permissions = 0o755
        // 无 permissions 标志位,应返回全不可用
        XCTAssertEqual(SFTPAttributesParser.permissionString(values), "---------")
    }

    // MARK: - 模型构造

    func testMakeRemoteEntryDirectory() {
        var values = SFTPAttributeValues()
        values.flags = SFTPAttrFlags.size | SFTPAttrFlags.permissions | SFTPAttrFlags.acmodtime
        values.permissions = SFTPFileType.dir | 0o755
        values.filesize = 0
        values.mtime = 1_700_000_000

        let entry = SFTPAttributesParser.makeRemoteEntry(name: "sites", parentPath: "/home/user", values: values)
        XCTAssertEqual(entry.id, "/home/user/sites", "id 应为完整路径")
        XCTAssertEqual(entry.name, "sites")
        XCTAssertEqual(entry.path, "/home/user/sites")
        XCTAssertTrue(entry.isDirectory)
        XCTAssertEqual(entry.size, 0)
        XCTAssertEqual(entry.mtime.timeIntervalSince1970, 1_700_000_000)
        XCTAssertEqual(entry.permissions, "rwxr-xr-x")
    }

    func testMakeRemoteEntryFile() {
        var values = SFTPAttributeValues()
        values.flags = SFTPAttrFlags.size | SFTPAttrFlags.permissions | SFTPAttrFlags.acmodtime
        values.permissions = SFTPFileType.regular | 0o644
        values.filesize = 2048
        values.mtime = 1_700_000_000

        let entry = SFTPAttributesParser.makeRemoteEntry(name: "config.txt", parentPath: "/etc", values: values)
        XCTAssertFalse(entry.isDirectory)
        XCTAssertEqual(entry.size, 2048)
        XCTAssertEqual(entry.permissions, "rw-r--r--")
    }

    func testMakeFileStat() {
        var values = SFTPAttributeValues()
        values.flags = SFTPAttrFlags.size | SFTPAttrFlags.permissions | SFTPAttrFlags.acmodtime
        values.permissions = SFTPFileType.regular | 0o644
        values.filesize = 8192
        values.mtime = 1_700_000_000

        let stat = SFTPAttributesParser.makeFileStat(values)
        XCTAssertEqual(stat.size, 8192)
        XCTAssertEqual(stat.mtime, 1_700_000_000)
    }

    func testMakeFileStatAbsentFields() {
        var values = SFTPAttributeValues()
        values.flags = 0
        let stat = SFTPAttributesParser.makeFileStat(values)
        XCTAssertEqual(stat.size, 0, "无 size 标志位时为 0")
        XCTAssertEqual(stat.mtime, 0)
    }
}
