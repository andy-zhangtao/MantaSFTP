//
//  TransferExecutorTests.swift
//  MantaSFTPTests
//
//  传输执行器的任务创建逻辑测试(不测真实 I/O)。
//

import XCTest
@testable import MantaSFTP

final class TransferExecutorTests: XCTestCase {

    // MARK: - createUploadJob

    func testCreateUploadJobHasCorrectDirection() {
        let job = TransferExecutor.createUploadJob(
            localURL: URL(fileURLWithPath: "/tmp/a.txt"),
            remotePath: "/remote/a.txt",
            fileSize: 1024
        )
        XCTAssertEqual(job.direction, .upload)
    }

    func testCreateUploadJobHasCorrectPaths() {
        let local = URL(fileURLWithPath: "/tmp/a.txt")
        let job = TransferExecutor.createUploadJob(localURL: local, remotePath: "/remote/a.txt", fileSize: 1024)
        XCTAssertEqual(job.localURL, local)
        XCTAssertEqual(job.remotePath, "/remote/a.txt")
    }

    func testCreateUploadJobHasCorrectSize() {
        let job = TransferExecutor.createUploadJob(
            localURL: URL(fileURLWithPath: "/tmp/a"),
            remotePath: "/r/a", fileSize: 4096
        )
        XCTAssertEqual(job.totalBytes, 4096)
    }

    func testCreateUploadJobStartsQueued() {
        let job = TransferExecutor.createUploadJob(
            localURL: URL(fileURLWithPath: "/tmp/a"),
            remotePath: "/r/a", fileSize: 100
        )
        XCTAssertEqual(job.phase, .queued, "新创建的任务应为 queued")
    }

    // MARK: - createDownloadJob

    func testCreateDownloadJobHasCorrectDirection() {
        let job = TransferExecutor.createDownloadJob(
            remotePath: "/remote/b.txt",
            localURL: URL(fileURLWithPath: "/tmp/b.txt"),
            fileSize: 2048
        )
        XCTAssertEqual(job.direction, .download)
    }

    func testCreateDownloadJobHasCorrectPaths() {
        let local = URL(fileURLWithPath: "/tmp/b.txt")
        let job = TransferExecutor.createDownloadJob(remotePath: "/remote/b.txt", localURL: local, fileSize: 2048)
        XCTAssertEqual(job.localURL, local)
        XCTAssertEqual(job.remotePath, "/remote/b.txt")
    }

    // MARK: - localFileSize

    func testLocalFileSizeForNonexistentFile() {
        let url = URL(fileURLWithPath: "/tmp/nonexistent_\(UUID().uuidString)")
        let size = TransferExecutor.localFileSize(at: url)
        XCTAssertEqual(size, 0, "不存在的文件大小应为 0")
    }

    func testLocalFileSizeForRealFile() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("manta_test_\(UUID().uuidString).txt")
        let content = "hello manta"
        try content.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let size = TransferExecutor.localFileSize(at: url)
        XCTAssertEqual(size, Int64(content.utf8.count), "文件大小应匹配内容字节数")
    }

    // MARK: - 任务唯一性

    func testCreatedJobsHaveUniqueIDs() {
        let job1 = TransferExecutor.createUploadJob(localURL: URL(fileURLWithPath: "/a"), remotePath: "/r", fileSize: 1)
        let job2 = TransferExecutor.createUploadJob(localURL: URL(fileURLWithPath: "/b"), remotePath: "/r2", fileSize: 2)
        XCTAssertNotEqual(job1.id, job2.id, "每个任务 ID 应唯一")
    }
}
