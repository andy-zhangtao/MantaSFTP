//
//  ConnectionProfilePersistenceTests.swift
//  MantaSFTPTests
//
//  连接配置序列化/反序列化测试。
//

import XCTest
@testable import MantaSFTP

final class ConnectionProfilePersistenceTests: XCTestCase {

    private func sampleProfiles() -> [ConnectionProfile] {
        [
            ConnectionProfile(id: "abc12345", name: "web-server", host: "192.168.1.10",
                              port: 22, user: "root", authMethod: .password, defaultRemotePath: "/var/www"),
            ConnectionProfile(id: "def67890", name: "db", host: "db.example.com",
                              port: 2222, user: "admin", authMethod: .publicKey, defaultRemotePath: nil),
        ]
    }

    // MARK: - 编解码往返

    func testEncodeDecodeRoundTrip() throws {
        let original = sampleProfiles()
        let data = try ConnectionProfileStore.encode(original)
        let decoded = try ConnectionProfileStore.decode(data)
        XCTAssertEqual(decoded, original, "编解码往返应保持数据一致")
    }

    func testEncodeProducesValidJSON() throws {
        let profiles = sampleProfiles()
        let data = try ConnectionProfileStore.encode(profiles)
        let json = try JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        XCTAssertNotNil(json, "应产生合法 JSON")
        XCTAssertEqual(json?.count, 2)
    }

    func testDecodeEmptyArray() throws {
        let data = try ConnectionProfileStore.encode([])
        let decoded = try ConnectionProfileStore.decode(data)
        XCTAssertTrue(decoded.isEmpty, "空数组编解码应保持空")
    }

    func testDecodeSingleProfile() throws {
        let profile = ConnectionProfile(id: "x1", name: "test", host: "h",
                                        port: 22, user: "u", authMethod: .agent)
        let data = try ConnectionProfileStore.encode([profile])
        let decoded = try ConnectionProfileStore.decode(data)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].name, "test")
        XCTAssertEqual(decoded[0].authMethod, .agent)
    }

    // MARK: - 字段保持

    func testAllAuthMethodsPersist() throws {
        let methods: [ConnectionProfile.AuthMethod] = [.password, .publicKey, .agent]
        let profiles = methods.enumerated().map { i, method in
            ConnectionProfile(id: "id\(i)", name: "n\(i)", host: "h", port: 22,
                              user: "u", authMethod: method)
        }
        let data = try ConnectionProfileStore.encode(profiles)
        let decoded = try ConnectionProfileStore.decode(data)
        XCTAssertEqual(decoded.map { $0.authMethod }, methods, "所有认证方式都应正确持久化")
    }

    func testCustomPortPersists() throws {
        let profile = ConnectionProfile(id: "x", name: "n", host: "h",
                                        port: 2222, user: "u", authMethod: .password)
        let data = try ConnectionProfileStore.encode([profile])
        let decoded = try ConnectionProfileStore.decode(data)
        XCTAssertEqual(decoded[0].port, 2222, "自定义端口应保持")
    }

    func testNilDefaultPathPersists() throws {
        let profile = ConnectionProfile(id: "x", name: "n", host: "h",
                                        port: 22, user: "u", authMethod: .password,
                                        defaultRemotePath: nil)
        let data = try ConnectionProfileStore.encode([profile])
        let decoded = try ConnectionProfileStore.decode(data)
        XCTAssertNil(decoded[0].defaultRemotePath, "nil 默认路径应保持")
    }

    func testNonNilDefaultPathPersists() throws {
        let profile = ConnectionProfile(id: "x", name: "n", host: "h",
                                        port: 22, user: "u", authMethod: .password,
                                        defaultRemotePath: "/var/www")
        let data = try ConnectionProfileStore.encode([profile])
        let decoded = try ConnectionProfileStore.decode(data)
        XCTAssertEqual(decoded[0].defaultRemotePath, "/var/www")
    }

    // MARK: - ID 生成

    func testGenerateIDIsUnique() {
        let id1 = ConnectionProfileStore.generateID()
        let id2 = ConnectionProfileStore.generateID()
        XCTAssertNotEqual(id1, id2, "每次生成的 ID 应唯一")
    }

    func testGenerateIDLength() {
        let id = ConnectionProfileStore.generateID()
        XCTAssertEqual(id.count, 8, "ID 应为 8 字符(UUID 前 8 位)")
    }

    // MARK: - 存储路径

    func testStorageURLIsJSONFile() {
        let url = ConnectionProfileStore.storageURL
        XCTAssertTrue(url.pathExtension == "json", "存储文件应为 .json")
        XCTAssertTrue(url.lastPathComponent == "connections.json")
    }
}
