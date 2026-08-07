//
//  SFTPPathTests.swift
//  MantaSFTPTests
//
//  SFTP 路径工具测试。
//

import XCTest
@testable import MantaSFTP

final class SFTPPathTests: XCTestCase {

    // MARK: - join

    func testJoinWithParentPath() {
        XCTAssertEqual(SFTPPath.join(parent: "/home/user", component: "sites"),
                       "/home/user/sites")
    }

    func testJoinWithRootParent() {
        XCTAssertEqual(SFTPPath.join(parent: "/", component: "home"),
                       "/home")
    }

    func testJoinWithTrailingSlash() {
        XCTAssertEqual(SFTPPath.join(parent: "/home/user/", component: "sites"),
                       "/home/user/sites")
    }

    func testJoinWithEmptyComponent() {
        XCTAssertEqual(SFTPPath.join(parent: "/home/user", component: ""),
                       "/home/user")
    }

    func testJoinWithEmptyParent() {
        XCTAssertEqual(SFTPPath.join(parent: "", component: "home"),
                       "/home")
    }

    // MARK: - parent

    func testParentOfDeepPath() {
        XCTAssertEqual(SFTPPath.parent(of: "/home/user/sites"), "/home/user")
    }

    func testParentOfShallowPath() {
        XCTAssertEqual(SFTPPath.parent(of: "/home"), "/")
    }

    func testParentOfRootIsNil() {
        XCTAssertNil(SFTPPath.parent(of: "/"), "根目录无父目录")
    }

    func testParentWithTrailingSlash() {
        XCTAssertEqual(SFTPPath.parent(of: "/home/user/sites/"), "/home/user",
                       "尾部斜杠应被处理")
    }

    // MARK: - basename

    func testBasenameOfDeepPath() {
        XCTAssertEqual(SFTPPath.basename(of: "/home/user/sites"), "sites")
    }

    func testBasenameOfRootIsNil() {
        XCTAssertNil(SFTPPath.basename(of: "/"), "根目录无 basename")
    }

    func testBasenameWithTrailingSlash() {
        XCTAssertEqual(SFTPPath.basename(of: "/home/user/sites/"), "sites")
    }

    // MARK: - normalize

    func testNormalizeDoubleSlashes() {
        XCTAssertEqual(SFTPPath.normalize("//home//user"), "/home/user")
    }

    func testNormalizeTrailingSlash() {
        XCTAssertEqual(SFTPPath.normalize("/home/user/"), "/home/user")
    }

    func testNormalizeRootStaysRoot() {
        XCTAssertEqual(SFTPPath.normalize("/"), "/")
    }

    func testNormalizeEmptyString() {
        XCTAssertEqual(SFTPPath.normalize(""), "/")
    }

    func testNormalizeOnlySlashes() {
        XCTAssertEqual(SFTPPath.normalize("///"), "/")
    }

    // MARK: - trimTrailingSlash

    func testTrimTrailingSlash() {
        XCTAssertEqual(SFTPPath.trimTrailingSlash("/home/user/"), "/home/user")
    }

    func testTrimTrailingSlashRoot() {
        XCTAssertEqual(SFTPPath.trimTrailingSlash("/"), "/")
    }

    func testTrimNoTrailingSlash() {
        XCTAssertEqual(SFTPPath.trimTrailingSlash("/home/user"), "/home/user")
    }
}
