//
//  SSHSessionPoolTests.swift
//  MantaSFTPTests
//
//  连接池复用逻辑测试。
//
//  注意:不测真实 SFTPSession.connect(那是 I/O,靠手动验证)。
//  测 Identity 的哈希复用语义和 invalidate 移除逻辑。
//

import XCTest
@testable import MantaSFTP

final class SSHSessionPoolTests: XCTestCase {

    func testIdentityEquality() {
        let id1 = SSHSessionPool.Identity(host: "example.com", port: 22, user: "root")
        let id2 = SSHSessionPool.Identity(host: "example.com", port: 22, user: "root")
        XCTAssertEqual(id1, id2, "相同 host+port+user 的 Identity 应相等")
        XCTAssertEqual(id1.hashValue, id2.hashValue, "相等对象 hashValue 应相等")
    }

    func testIdentityInequalityByHost() {
        let id1 = SSHSessionPool.Identity(host: "a.com", port: 22, user: "root")
        let id2 = SSHSessionPool.Identity(host: "b.com", port: 22, user: "root")
        XCTAssertNotEqual(id1, id2)
    }

    func testIdentityInequalityByPort() {
        let id1 = SSHSessionPool.Identity(host: "a.com", port: 22, user: "root")
        let id2 = SSHSessionPool.Identity(host: "a.com", port: 2222, user: "root")
        XCTAssertNotEqual(id1, id2, "端口不同应不同")
    }

    func testIdentityInequalityByUser() {
        let id1 = SSHSessionPool.Identity(host: "a.com", port: 22, user: "root")
        let id2 = SSHSessionPool.Identity(host: "a.com", port: 22, user: "admin")
        XCTAssertNotEqual(id1, id2, "用户不同应不同")
    }

    func testIdentityAsDictionaryKey() {
        let id = SSHSessionPool.Identity(host: "example.com", port: 22, user: "root")
        var dict: [SSHSessionPool.Identity: String] = [:]
        dict[id] = "session"
        XCTAssertEqual(dict[id], "session", "Identity 应可作为字典 key")
    }

    func testIdentityFromConnectionProfile() {
        let profile = ConnectionProfile(id: "x", name: "test", host: "h.com", port: 2222,
                                        user: "u", authMethod: .password, defaultRemotePath: nil)
        let id = SSHSessionPool.Identity(host: profile.host, port: profile.port, user: profile.user)
        XCTAssertEqual(id.host, "h.com")
        XCTAssertEqual(id.port, 2222)
        XCTAssertEqual(id.user, "u")
    }

    func testPoolCanBeInstantiated() {
        let pool = SSHSessionPool()
        XCTAssertNotNil(pool, "连接池可实例化")
    }

    func testInvalidateDoesNotCrashOnNonexistentIdentity() {
        let pool = SSHSessionPool()
        let id = SSHSessionPool.Identity(host: "none", port: 22, user: "x")
        // 移除不存在的 identity 不应崩溃
        pool.invalidate(id)
    }
}
