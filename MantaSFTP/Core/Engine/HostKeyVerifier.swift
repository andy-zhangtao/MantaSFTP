//
//  HostKeyVerifier.swift
//  MantaSFTP
//
//  known_hosts 校验。host key 变更时弹窗告警,绝不静默接受。
//
//  分层:
//  - HostKeyPolicy:纯逻辑决策函数,可单测(是否连接/是否风险)。
//  - HostKeyVerifier:I/O 层,用指纹手动比对(不用 libssh2 known_hosts API,
//    因为 knownhost_check 期望 base64 key 而非 hash,容易出错)。
//
//  策略:
//  1. handshake 后用 libssh2_hostkey_hash(SHA256) 拿服务器指纹。
//  2. 从 Application Support/MantaSFTP/known_hosts 读已存指纹。
//  3. 比对:匹配放行;不匹配告警;首次记录。
//

import Foundation
import Libssh2

/// 校验决策的纯逻辑策略。无 I/O,可单测。
public enum HostKeyPolicy {

    /// 给定决策,是否应继续连接。
    public static func shouldConnect(for decision: HostKeyDecision) -> Bool {
        switch decision {
        case .trusted, .trustFirstTime:
            return true
        case .mismatch, .rejected:
            return false
        }
    }

    /// 是否构成安全风险(可能中间人攻击)。
    public static func isSecurityRisk(_ decision: HostKeyDecision) -> Bool {
        switch decision {
        case .mismatch:
            return true
        case .trusted, .trustFirstTime, .rejected:
            return false
        }
    }
}

/// 主机密钥校验结果。
public enum HostKeyDecision: Equatable {
    case trusted              // 已知且匹配
    case trustFirstTime       // 首次连接(用户需确认)
    case mismatch(previousFingerprint: String)  // 不匹配(危险)
    case rejected             // 校验失败
}

/// 主机密钥校验器。
/// 用指纹手动比对,存储在 Application Support/MantaSFTP/known_hosts.txt。
public final class HostKeyVerifier {

    /// known_hosts 文件路径。
    private let knownHostsPath: String

    /// 当前服务器指纹(verify 后可用)。
    public private(set) var currentFingerprint: String = ""

    public init(knownHostsPath: String? = nil) {
        if let path = knownHostsPath {
            self.knownHostsPath = path
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let dir = appSupport.appendingPathComponent("MantaSFTP", isDirectory: true)
            self.knownHostsPath = dir.appendingPathComponent("known_hosts.txt").path
        }
    }

    /// 校验 session 的 host key。
    public func verify(session: OpaquePointer, host: String) -> HostKeyDecision {
        // 拿服务器 host key 的 SHA256 哈希(32 字节)
        guard let hashPtr = libssh2_hostkey_hash(session, LIBSSH2_HOSTKEY_HASH_SHA256) else {
            return .rejected
        }
        currentFingerprint = fingerprintString(from: hashPtr, length: 32)

        // 加载已存指纹
        let knownHosts = loadKnownHosts()

        if let storedFingerprint = knownHosts[host] {
            if storedFingerprint == currentFingerprint {
                return .trusted
            } else {
                return .mismatch(previousFingerprint: storedFingerprint)
            }
        } else {
            return .trustFirstTime
        }
    }

    /// 用户确认信任后,把当前 host key 指纹持久化。
    public func trustAndPersist(session: OpaquePointer, host: String) {
        var knownHosts = loadKnownHosts()
        knownHosts[host] = currentFingerprint
        saveKnownHosts(knownHosts)
    }

    // MARK: - Private: 指纹文件读写

    /// 加载 known_hosts 文件(host:fingerprint 键值对)。
    private func loadKnownHosts() -> [String: String] {
        guard let content = try? String(contentsOfFile: knownHostsPath, encoding: .utf8) else {
            return [:]
        }
        var result: [String: String] = [:]
        for line in content.split(separator: "\n") {
            let parts = line.split(separator: "|", maxSplits: 1)
            if parts.count == 2 {
                result[String(parts[0])] = String(parts[1])
            }
        }
        return result
    }

    /// 保存 known_hosts 文件。
    private func saveKnownHosts(_ hosts: [String: String]) {
        let dir = (knownHostsPath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let content = hosts.sorted { $0.key < $1.key }
            .map { "\($0.key)|\($0.value)" }
            .joined(separator: "\n")
        try? content.write(toFile: knownHostsPath, atomically: true, encoding: .utf8)
    }

    /// 把字节数组转成指纹字符串(aa:bb:cc 格式)。
    private func fingerprintString(from bytes: UnsafePointer<CChar>, length: Int) -> String {
        var parts: [String] = []
        for i in 0..<length {
            let byte = UInt8(bitPattern: bytes[i])
            parts.append(String(format: "%02x", byte))
        }
        return parts.joined(separator: ":")
    }
}
