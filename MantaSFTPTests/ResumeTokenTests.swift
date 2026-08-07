//
//  ResumeTokenTests.swift
//  MantaSFTPTests
//
//  断点续传 token 逻辑测试。
//

import XCTest
@testable import MantaSFTP

final class ResumeTokenTests: XCTestCase {

    func testEqualTokensAreEqual() {
        let stat1 = RemoteFileStat(size: 1024, mtime: 1700000000, mode: 0o644)
        let stat2 = RemoteFileStat(size: 1024, mtime: 1700000000, mode: 0o644)
        let token1 = ResumeToken(stat: stat1)
        let token2 = ResumeToken(stat: stat2)
        XCTAssertEqual(token1, token2, "相同 size+mtime 的 token 必须相等")
    }

    func testDifferentSizeNotEqual() {
        let stat1 = RemoteFileStat(size: 1024, mtime: 1700000000, mode: 0o644)
        let stat2 = RemoteFileStat(size: 2048, mtime: 1700000000, mode: 0o644)
        XCTAssertNotEqual(ResumeToken(stat: stat1), ResumeToken(stat: stat2),
                          "size 不同则 token 不等(远端文件已变,不能续传)")
    }

    func testDifferentMtimeNotEqual() {
        let stat1 = RemoteFileStat(size: 1024, mtime: 1700000000, mode: 0o644)
        let stat2 = RemoteFileStat(size: 1024, mtime: 1700000099, mode: 0o644)
        XCTAssertNotEqual(ResumeToken(stat: stat1), ResumeToken(stat: stat2),
                          "mtime 不同则 token 不等(远端文件已修改,不能续传)")
    }

    func testModeDoesNotAffectEquality() {
        // mode 不参与乐观锁判断,只有 size+mtime 决定续传安全性
        let stat1 = RemoteFileStat(size: 1024, mtime: 1700000000, mode: 0o644)
        let stat2 = RemoteFileStat(size: 1024, mtime: 1700000000, mode: 0o600)
        XCTAssertEqual(ResumeToken(stat: stat1), ResumeToken(stat: stat2),
                       "mode 不影响续传 token 判断")
    }

    func testZeroSizeToken() {
        let stat = RemoteFileStat(size: 0, mtime: 0, mode: 0)
        let token = ResumeToken(stat: stat)
        XCTAssertEqual(token.size, 0)
        XCTAssertEqual(token.mtime, 0)
    }
}
