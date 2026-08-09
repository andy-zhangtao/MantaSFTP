//
//  TransferJobTests.swift
//  MantaSFTPTests
//
//  传输任务状态机测试。
//

import XCTest
@testable import MantaSFTP

final class TransferJobTests: XCTestCase {

    private func makeJob() -> TransferJob {
        TransferJob(direction: .upload, localURL: URL(fileURLWithPath: "/tmp/test"),
                    remotePath: "/remote/test", totalBytes: 1000)
    }

    func testInitialPhaseIsQueued() {
        let job = makeJob()
        XCTAssertEqual(job.phase, .queued, "新建任务初始状态为 queued")
        XCTAssertEqual(job.transferredBytes, 0)
        XCTAssertNil(job.error)
    }

    func testRequestPauseOnlyFromRunning() {
        let job = makeJob()
        // queued 状态请求暂停无效
        job.requestPause()
        XCTAssertEqual(job.phase, .queued, "queued 状态不能暂停")

        // 模拟进入 running
        job.phase = .running
        job.requestPause()
        XCTAssertEqual(job.phase, .paused, "running 状态请求暂停后应为 paused")
    }

    func testResumeFromPaused() {
        let job = makeJob()
        job.phase = .running
        job.requestPause()
        XCTAssertEqual(job.phase, .paused)

        job.resume()
        XCTAssertEqual(job.phase, .running, "恢复后应回到 running")
    }

    func testResumeOnlyFromPaused() {
        let job = makeJob()
        // queued 状态恢复无效
        job.resume()
        XCTAssertEqual(job.phase, .queued, "非 paused 状态恢复无效")

        job.phase = .done
        job.resume()
        XCTAssertEqual(job.phase, .done, "done 状态不能恢复")
    }

    func testCancelFromRunning() {
        let job = makeJob()
        job.phase = .running
        job.cancel()
        XCTAssertEqual(job.phase, .cancelled, "取消后应为 cancelled")
    }

    func testCancelFromPaused() {
        let job = makeJob()
        job.phase = .running
        job.requestPause()
        job.cancel()
        XCTAssertEqual(job.phase, .cancelled, "暂停态也能取消")
    }

    func testAwaitIfPausedDoesNotBlockWhenRunning() async {
        let job = makeJob()
        job.phase = .running
        // running 状态不应挂起
        await job.awaitIfPaused()
        XCTAssertEqual(job.phase, .running, "running 状态不应被挂起")
    }

    func testAwaitIfPausedDoesNotBlockWhenQueued() async {
        let job = makeJob()
        await job.awaitIfPaused()
        XCTAssertEqual(job.phase, .queued, "queued 状态不应被挂起")
    }

    func testAwaitIfPausedResumesAfterCancel() async {
        // 暂停后取消,挂起的 continuation 应被释放,不死锁
        let job = makeJob()
        job.phase = .running
        job.requestPause()

        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await job.awaitIfPaused()
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 50_000_000)
                job.cancel()
            }
            await group.waitForAll()
        }
        XCTAssertEqual(job.phase, .cancelled, "取消应释放挂起,不死锁")
    }

    func testJobIdentityIsUnique() {
        let job1 = makeJob()
        let job2 = makeJob()
        XCTAssertNotEqual(job1.id, job2.id, "每个任务 id 唯一")
    }

    func testDirectionStored() {
        let upload = makeJob()
        XCTAssertEqual(upload.direction, .upload)

        let download = TransferJob(direction: .download,
                                   localURL: URL(fileURLWithPath: "/tmp/x"),
                                   remotePath: "/r/x", totalBytes: 500)
        XCTAssertEqual(download.direction, .download)
    }

    // MARK: - 速率与 ETA(P0-3)

    func testSmoothedRateFirstSampleUsesInstant() {
        XCTAssertEqual(TransferJob.smoothedRate(0, instant: 1024), 1024,
                       "首次采样直接用瞬时值")
    }

    func testSmoothedRateBlendsOldAndNew() {
        // 0.7 * 1000 + 0.3 * 2000 = 1300
        XCTAssertEqual(TransferJob.smoothedRate(1000, instant: 2000), 1300, accuracy: 0.001,
                       "EMA 平滑:70% 旧值 + 30% 新值")
    }

    func testRemainingTime() {
        XCTAssertEqual(TransferJob.remainingTime(transferred: 500, total: 1000, speed: 100),
                       5, accuracy: 0.001)
        XCTAssertEqual(TransferJob.remainingTime(transferred: 0, total: 1000, speed: 200),
                       5, accuracy: 0.001)
    }

    func testRemainingTimeZeroWhenSpeedInvalidOrComplete() {
        XCTAssertEqual(TransferJob.remainingTime(transferred: 500, total: 1000, speed: 0), 0,
                       "速率未知不估算")
        XCTAssertEqual(TransferJob.remainingTime(transferred: 1000, total: 1000, speed: 100), 0,
                       "已传完不估算")
        XCTAssertEqual(TransferJob.remainingTime(transferred: 500, total: 500, speed: 100), 0)
    }
}
