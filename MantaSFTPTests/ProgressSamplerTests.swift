//
//  ProgressSamplerTests.swift
//  MantaSFTPTests
//
//  进度采样器节流逻辑测试。
//

import XCTest
@testable import MantaSFTP

final class ProgressSamplerTests: XCTestCase {

    func testStartEmitsCurrentLatestValue() async throws {
        let sampler = ProgressSampler(interval: 0.02)
        sampler.update(500)
        let expectation = expectation(description: "采样回调被调用")
        var received: Int64 = -1
        sampler.start { value in
            guard received == -1 else { return }  // 只处理第一次
            received = value
            expectation.fulfill()
        }
        await fulfillment(of: [expectation], timeout: 1.0)
        sampler.stop()
        XCTAssertEqual(received, 500, "采样回调应返回最新值")
    }

    func testStopHaltsCallbacks() async throws {
        let sampler = ProgressSampler(interval: 0.01)
        var callCount = 0
        sampler.start { _ in callCount += 1 }
        try await Task.sleep(nanoseconds: 50_000_000) // 50ms,约 5 次回调
        sampler.stop()
        let countAfterStop = callCount
        // 等 200ms 确认不再增长(留足余量消除竞态)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(callCount, countAfterStop, "stop 后不应再有回调增长")
    }

    func testHighFrequencyUpdatesProduceSingleLatestValue() async throws {
        let sampler = ProgressSampler(interval: 0.05)
        // 高频写入多个值
        for v in stride(from: Int64(0), to: 1000, by: 10) {
            sampler.update(v)
        }
        let expectation = expectation(description: "采样")
        var received: Int64 = -1
        sampler.start { value in
            guard received == -1 else { return }
            received = value
            expectation.fulfill()
        }
        await fulfillment(of: [expectation], timeout: 1.0)
        sampler.stop()
        XCTAssertEqual(received, 990, "采样应只拿到最新值 990,而非中间值")
    }

    func testUpdateDoesNotBlock() {
        // 高频 update 不应阻塞调用线程
        let sampler = ProgressSampler(interval: 0.01)
        let start = Date()
        for _ in 0..<10_000 {
            sampler.update(Int64.random(in: 0...1_000_000))
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 0.5, "1 万次 update 应在 0.5s 内完成,不阻塞")
    }
}
