//
//  TransferSchedulerTests.swift
//  MantaSFTPTests
//
//  并发传输调度逻辑测试。
//

import XCTest
@testable import MantaSFTP

final class TransferSchedulerTests: XCTestCase {

    private func makeJob(phase: TransferJob.Phase = .queued, total: Int64 = 1000, transferred: Int64 = 0) -> TransferJob {
        let job = TransferJob(direction: .upload,
                              localURL: URL(fileURLWithPath: "/tmp/t"),
                              remotePath: "/r/t", totalBytes: total)
        job.phase = phase
        job.transferredBytes = transferred
        return job
    }

    // MARK: - runnableJobs

    func testNoRunningJobsReturnsUpToMaxConcurrency() {
        let jobs = (0..<3).map { _ in makeJob() }
        let runnable = TransferScheduler.runnableJobs(from: jobs, maxConcurrency: 4)
        XCTAssertEqual(runnable.count, 3, "3 个 queued + 4 并发上限 -> 全部可运行")
    }

    func testRespectsMaxConcurrency() {
        let jobs = (0..<10).map { _ in makeJob() }
        let runnable = TransferScheduler.runnableJobs(from: jobs, maxConcurrency: 4)
        XCTAssertEqual(runnable.count, 4, "10 个 queued + 4 并发上限 -> 只 4 个可运行")
    }

    func testRunningJobsCountAgainstConcurrency() {
        let jobs = [
            makeJob(phase: .running),
            makeJob(phase: .running),
            makeJob(),
            makeJob(),
            makeJob()
        ]
        let runnable = TransferScheduler.runnableJobs(from: jobs, maxConcurrency: 4)
        XCTAssertEqual(runnable.count, 2, "2 个 running + 4 上限 -> 还能跑 2 个")
    }

    func testPausedJobsCountAgainstConcurrency() {
        let jobs = [
            makeJob(phase: .paused),
            makeJob(phase: .paused),
            makeJob(),
            makeJob(),
        ]
        let runnable = TransferScheduler.runnableJobs(from: jobs, maxConcurrency: 4)
        XCTAssertEqual(runnable.count, 2, "2 个 paused 占名额 + 4 上限 -> 还能跑 2 个(恰好 2 个 queued)")
    }

    func testZeroAvailableSlots() {
        let jobs = [
            makeJob(phase: .running),
            makeJob(phase: .running),
            makeJob(),
        ]
        let runnable = TransferScheduler.runnableJobs(from: jobs, maxConcurrency: 2)
        XCTAssertTrue(runnable.isEmpty, "已满并发,无可运行")
    }

    func testNoQueuedJobs() {
        let jobs = [
            makeJob(phase: .running),
            makeJob(phase: .done),
        ]
        let runnable = TransferScheduler.runnableJobs(from: jobs, maxConcurrency: 4)
        XCTAssertTrue(runnable.isEmpty, "无 queued 任务时返回空")
    }

    func testDoneJobsDoNotCountAgainstConcurrency() {
        let jobs = [
            makeJob(phase: .done),
            makeJob(phase: .done),
            makeJob(),
        ]
        let runnable = TransferScheduler.runnableJobs(from: jobs, maxConcurrency: 2)
        XCTAssertEqual(runnable.count, 1, "done 不占名额,1 个 queued 可运行")
    }

    // MARK: - hasPending

    func testHasPendingWithQueued() {
        XCTAssertTrue(TransferScheduler.hasPending([makeJob(phase: .queued)]))
    }

    func testHasPendingWithRunning() {
        XCTAssertTrue(TransferScheduler.hasPending([makeJob(phase: .running)]))
    }

    func testHasPendingWithPaused() {
        XCTAssertTrue(TransferScheduler.hasPending([makeJob(phase: .paused)]))
    }

    func testNoPendingWhenAllDone() {
        XCTAssertFalse(TransferScheduler.hasPending([makeJob(phase: .done)]))
    }

    func testNoPendingWhenAllCancelled() {
        XCTAssertFalse(TransferScheduler.hasPending([makeJob(phase: .cancelled)]))
    }

    func testNoPendingWhenEmpty() {
        XCTAssertFalse(TransferScheduler.hasPending([]))
    }

    // MARK: - phaseCounts

    func testPhaseCounts() {
        let jobs = [
            makeJob(phase: .queued),
            makeJob(phase: .running),
            makeJob(phase: .done),
            makeJob(phase: .done),
        ]
        let counts = TransferScheduler.phaseCounts(jobs)
        XCTAssertEqual(counts[.queued], 1)
        XCTAssertEqual(counts[.running], 1)
        XCTAssertEqual(counts[.done], 2)
        XCTAssertNil(counts[.paused])
    }

    // MARK: - overallProgress

    func testOverallProgress() {
        let jobs = [
            makeJob(total: 1000, transferred: 500),
            makeJob(total: 2000, transferred: 1000),
        ]
        let progress = TransferScheduler.overallProgress(jobs)
        XCTAssertEqual(progress.transferred, 1500)
        XCTAssertEqual(progress.total, 3000)
    }

    func testOverallProgressEmpty() {
        let progress = TransferScheduler.overallProgress([])
        XCTAssertEqual(progress.transferred, 0)
        XCTAssertEqual(progress.total, 0)
    }
}
