//
//  HostKeyVerifierTests.swift
//  MantaSFTPTests
//
//  主机密钥校验决策逻辑测试。
//

import XCTest
@testable import MantaSFTP

final class HostKeyVerifierTests: XCTestCase {

    func testMismatchDecisionCarriesPreviousFingerprint() {
        let decision = HostKeyDecision.mismatch(previousFingerprint: "aa:bb:cc")
        switch decision {
        case .mismatch(let prev):
            XCTAssertEqual(prev, "aa:bb:cc", "不匹配决策应携带旧指纹")
        default:
            XCTFail("应为 mismatch")
        }
    }

    func testAllDecisionsAreDistinct() {
        let decisions: [HostKeyDecision] = [
            .trusted,
            .trustFirstTime,
            .mismatch(previousFingerprint: "x"),
            .rejected
        ]
        // 四种决策应可区分
        XCTAssertEqual(Set(decisions.map { String(describing: $0) }).count, 4,
                       "四种决策描述应不同")
    }

    func testKnownHostDecisionPolicy() {
        // 决策策略纯函数:给定校验结果,返回是否应连接
        XCTAssertTrue(HostKeyPolicy.shouldConnect(for: .trusted),
                      "trusted 应允许连接")
        XCTAssertTrue(HostKeyPolicy.shouldConnect(for: .trustFirstTime),
                      "首次信任应允许连接(用户已确认)")
        XCTAssertFalse(HostKeyPolicy.shouldConnect(for: .mismatch(previousFingerprint: "")),
                       "不匹配应拒绝连接")
        XCTAssertFalse(HostKeyPolicy.shouldConnect(for: .rejected),
                       "rejected 应拒绝连接")
    }

    func testMismatchIsSecurityRisk() {
        XCTAssertTrue(HostKeyPolicy.isSecurityRisk(.mismatch(previousFingerprint: "old")),
                      "不匹配是安全风险(可能中间人)")
        XCTAssertFalse(HostKeyPolicy.isSecurityRisk(.trusted),
                       "trusted 不是风险")
        XCTAssertFalse(HostKeyPolicy.isSecurityRisk(.trustFirstTime),
                       "首次信任不是风险(用户已确认)")
    }
}
