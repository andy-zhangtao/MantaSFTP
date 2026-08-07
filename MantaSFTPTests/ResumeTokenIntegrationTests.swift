//
//  ResumeTokenIntegrationTests.swift
//  MantaSFTPTests
//
//  ResumeToken 端到端集成测试:在 TransferJob 上的存取、
//  TransferExecutor.calculateResumeOffset 续传偏移量计算逻辑。
//

import XCTest
@testable import MantaSFTP

final class ResumeTokenIntegrationTests: XCTestCase {

    // MARK: - TransferJob + ResumeToken 集成

    func testJobCanHoldResumeToken() {
        let job = TransferJob(direction: .upload,
                              localURL: URL(fileURLWithPath: "/tmp/a"),
                              remotePath: "/r/a", totalBytes: 1000)
        XCTAssertNil(job.resumeToken, "新任务无 resumeToken")

        let stat = RemoteFileStat(size: 500, mtime: 1700000000, mode: 0o644)
        job.resumeToken = ResumeToken(stat: stat)
        XCTAssertNotNil(job.resumeToken)
        XCTAssertEqual(job.resumeToken?.size, 500)
        XCTAssertEqual(job.resumeToken?.mtime, 1700000000)
    }

    // MARK: - calculateResumeOffset

    func testCalculateResumeOffset_NoRemoteFile() {
        let offset = TransferExecutor.calculateResumeOffset(
            remoteStat: nil, localSize: 1000, previousToken: nil
        )
        XCTAssertEqual(offset, 0, "远端无文件应全新上传")
    }

    func testCalculateResumeOffset_RemoteComplete() {
        // 远端文件已完整(size >= localSize),应全新上传(覆盖)
        let stat = RemoteFileStat(size: 1000, mtime: 1700000000, mode: 0o644)
        let offset = TransferExecutor.calculateResumeOffset(
            remoteStat: stat, localSize: 1000, previousToken: nil
        )
        XCTAssertEqual(offset, 0, "远端已完整不应续传")
    }

    func testCalculateResumeOffset_RemoteLargerThanLocal() {
        let stat = RemoteFileStat(size: 2000, mtime: 1700000000, mode: 0o644)
        let offset = TransferExecutor.calculateResumeOffset(
            remoteStat: stat, localSize: 1000, previousToken: nil
        )
        XCTAssertEqual(offset, 0, "远端比本地大不应续传")
    }

    func testCalculateResumeOffset_PartialUpload_NoToken() {
        // 远端有部分文件(500/1000),无之前 token,应续传
        let stat = RemoteFileStat(size: 500, mtime: 1700000000, mode: 0o644)
        let offset = TransferExecutor.calculateResumeOffset(
            remoteStat: stat, localSize: 1000, previousToken: nil
        )
        XCTAssertEqual(offset, 500, "远端有 500 字节,应从 500 续传")
    }

    func testCalculateResumeOffset_PartialUpload_TokenMatch() {
        // 远端有部分文件,之前 token 与当前 stat 一致,应续传
        let stat = RemoteFileStat(size: 500, mtime: 1700000000, mode: 0o644)
        let token = ResumeToken(stat: stat)
        let offset = TransferExecutor.calculateResumeOffset(
            remoteStat: stat, localSize: 1000, previousToken: token
        )
        XCTAssertEqual(offset, 500, "token 匹配应续传")
    }

    func testCalculateResumeOffset_PartialUpload_TokenMismatch() {
        // 远端文件被修改(mtime 变了),token 不匹配,应全新上传
        let oldStat = RemoteFileStat(size: 500, mtime: 1700000000, mode: 0o644)
        let token = ResumeToken(stat: oldStat)

        let newStat = RemoteFileStat(size: 500, mtime: 1700000099, mode: 0o644)  // mtime 变了
        let offset = TransferExecutor.calculateResumeOffset(
            remoteStat: newStat, localSize: 1000, previousToken: token
        )
        XCTAssertEqual(offset, 0, "token 不匹配(远端已修改)应全新上传")
    }

    func testCalculateResumeOffset_PartialUpload_SizeChanged() {
        // 远端文件 size 变了但 mtime 没变,token 不匹配
        let oldStat = RemoteFileStat(size: 500, mtime: 1700000000, mode: 0o644)
        let token = ResumeToken(stat: oldStat)

        let newStat = RemoteFileStat(size: 600, mtime: 1700000000, mode: 0o644)
        let offset = TransferExecutor.calculateResumeOffset(
            remoteStat: newStat, localSize: 1000, previousToken: token
        )
        XCTAssertEqual(offset, 0, "size 变了 token 不匹配,应全新上传")
    }

    func testCalculateResumeOffset_ZeroRemoteSize() {
        let stat = RemoteFileStat(size: 0, mtime: 1700000000, mode: 0o644)
        let offset = TransferExecutor.calculateResumeOffset(
            remoteStat: stat, localSize: 1000, previousToken: nil
        )
        XCTAssertEqual(offset, 0, "远端 0 字节应全新上传")
    }
}
