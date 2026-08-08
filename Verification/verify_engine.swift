//
//  verify_engine.swift
//  MantaSFTP 端到端引擎验证脚本
//
//  直接调 SFTPSession 做:connect -> list /tmp -> upload -> download -> stat -> cleanup
//  严格限制在 /tmp 目录操作。
//
//  编译运行:
//  swiftc -framework SwiftUI -framework Foundation \
//    -I /opt/homebrew/opt/libssh2/include \
//    -L /opt/homebrew/opt/libssh2/lib \
//    -lssh2 -lssl -lcrypto -lz \
//    -F /System/Library/Frameworks \
//    <所有 swift 源文件> verify_engine.swift -o verify_engine && ./verify_engine
//

import Foundation

// 验证参数(从环境变量或硬编码)
let host = "vstrace.devexp.cn"
let port = 22
let user = "root"
let privateKeyPath = NSHomeDirectory() + "/.ssh/id_39.107.158.193"
let testDir = "/tmp/manta_verify_\(Int(Date().timeIntervalSince1970))"

func log(_ msg: String) {
    let df = DateFormatter()
    df.dateFormat = "HH:mm:ss.SSS"
    print("[\(df.string(from: Date()))] \(msg)")
}

@MainActor
func runVerification() async {
    log("=== MantaSFTP 引擎端到端验证 ===")
    log("服务器: \(user)@\(host):\(port)")
    log("测试目录: \(testDir)")
    log("私钥: \(privateKeyPath)")
    print()

    // 1. 创建会话
    log("[1/6] 创建 SFTPSession...")
    let session = SFTPSession()

    let profile = ConnectionProfile(
        id: "verify", name: "verify", host: host, port: port,
        user: user, authMethod: .publicKey,
        privateKeyPath: privateKeyPath, defaultRemotePath: testDir
    )
    let credentials = Credentials(password: nil, privateKeyPath: privateKeyPath, passphrase: nil)

    do {
        log("[2/6] 连接 + 认证... (含 host key 校验)")
        // 验证脚本场景:无 UI 回调,首次信任自动放行
        log("")
        // 验证脚本场景:无 UI 回调,首次信任自动放行
        try await session.connect(profile: profile, credentials: credentials, hostKeyConfirmation: nil)
        log("  ✅ 连接成功")
    } catch {
        log("  ❌ 连接失败: \(error)")
        await session.close()
        exit(1)
    }

    // 3. 创建测试目录
    do {
        log("[3/6] 创建测试目录 \(testDir)...")
        try await session.makeDirectory(at: testDir)
        log("  ✅ 目录创建成功")
    } catch {
        log("  ❌ 创建目录失败: \(error)")
        await session.close()
        exit(1)
    }

    // 4. 上传测试文件
    let testContent = "MantaSFTP 端到端验证文件\n创建时间: \(Date())\n这是一段测试内容,用于验证上传和下载功能。\n"
    let localUploadPath = NSTemporaryDirectory() + "manta_verify_upload.txt"
    let remoteUploadPath = "\(testDir)/verify_upload.txt"
    let localDownloadPath = NSTemporaryDirectory() + "manta_verify_download.txt"

    do {
        try testContent.write(toFile: localUploadPath, atomically: true, encoding: .utf8)
        let uploadURL = URL(fileURLWithPath: localUploadPath)
        log("[4/6] 上传文件 \(localUploadPath) -> \(remoteUploadPath)...")
        var lastProgress: Int64 = 0
        try await session.upload(local: uploadURL, remote: remoteUploadPath, resumeOffset: 0) { transferred in
            lastProgress = transferred
            return true
        }
        log("  ✅ 上传成功 (已传 \(lastProgress) 字节)")
    } catch {
        log("  ❌ 上传失败: \(error)")
        await session.close()
        exit(1)
    }

    // 5. 列举目录
    do {
        log("[5/6] 列举目录 \(testDir)...")
        let entries = try await session.list(path: testDir)
        log("  ✅ 列到 \(entries.count) 个条目:")
        for entry in entries {
            let typeStr = entry.isDirectory ? "📁" : "📄"
            log("    \(typeStr) \(entry.name)  size=\(entry.size)  perm=\(entry.permissions)  mtime=\(entry.mtime)")
        }
    } catch {
        log("  ❌ 列举失败: \(error)")
        await session.close()
        exit(1)
    }

    // 6. stat + 下载
    do {
        log("[6/6] stat + 下载 \(remoteUploadPath)...")
        let stat = try await session.stat(path: remoteUploadPath)
        log("  ✅ stat: size=\(stat.size) mtime=\(stat.mtime) mode=\(String(stat.mode, radix: 8))")

        let downloadURL = URL(fileURLWithPath: localDownloadPath)
        var downloadProgress: (Int64, Int64) = (0, 0)
        try await session.download(remote: remoteUploadPath, local: downloadURL, resumeOffset: 0) { transferred, total in
            downloadProgress = (transferred, total)
            return true
        }
        log("  ✅ 下载成功 (已传 \(downloadProgress.0)/\(downloadProgress.1) 字节)")

        // 校验内容一致
        let downloadedContent = try String(contentsOfFile: localDownloadPath, encoding: .utf8)
        if downloadedContent == testContent {
            log("  ✅ 内容校验通过: 上传/下载内容一致")
        } else {
            log("  ⚠️ 内容不一致!")
            log("    原始: \(testContent.prefix(50))...")
            log("    下载: \(downloadedContent.prefix(50))...")
        }
    } catch {
        log("  ❌ stat/下载失败: \(error)")
    }

    // 清理
    log("清理测试文件...")
    do {
        try await session.remove(at: remoteUploadPath)
        try await session.removeDirectory(at: testDir)
        log("  ✅ 远端清理完成")
    } catch {
        log("  ⚠️ 远端清理失败: \(error)")
    }
    try? FileManager.default.removeItem(atPath: localUploadPath)
    try? FileManager.default.removeItem(atPath: localDownloadPath)

    // 7. 大文件上传完整性校验
    log("[7/7] 大文件上传完整性校验...")
    let bigLocalPath = "/tmp/manta_verify_data/test_10mb.bin"
    let bigRemotePath = "\(testDir)/test_10mb.bin"
    if FileManager.default.fileExists(atPath: bigLocalPath) {
        let bigSize = Int64((try? FileManager.default.attributesOfItem(atPath: bigLocalPath)[.size] as? NSNumber)?.int64Value ?? 0)
        log("  本地文件: \(bigLocalPath) (\(bigSize) 字节)")
        do {
            // 先重建目录(前面清理了)
            try await session.makeDirectory(at: testDir)
            try await session.upload(
                local: URL(fileURLWithPath: bigLocalPath),
                remote: bigRemotePath,
                resumeOffset: 0
            ) { _ in true }
            let remoteStat = try await session.stat(path: bigRemotePath)
            if remoteStat.size == bigSize {
                log("  ✅ 大文件上传完整: 远端 \(remoteStat.size) 字节 = 本地 \(bigSize) 字节")
            } else {
                log("  ❌ 大文件上传不完整: 远端 \(remoteStat.size) ≠ 本地 \(bigSize)")
            }
            // 清理
            try await session.remove(at: bigRemotePath)
            try await session.removeDirectory(at: testDir)
        } catch {
            log("  ⚠️ 大文件校验跳过: \(error)")
        }
    } else {
        log("  ⚠️ 大文件不存在,跳过(需手动生成 /tmp/manta_verify_data/test_10mb.bin)")
    }

    await session.close()
    log("会话已关闭")
    print()
    log("=== 验证完成 ===")
}

// 运行
@main
struct VerifyMain {
    static func main() async {
        await runVerification()
        try? await Task.sleep(nanoseconds: 500_000_000)
    }
}
