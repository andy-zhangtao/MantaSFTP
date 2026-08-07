//
//  HostKeyVerifier.swift
//  MantaSFTP
//
//  known_hosts 校验。host key 变更时弹窗告警,绝不静默接受。
//
//  分层:
//  - HostKeyPolicy:纯逻辑决策函数,可单测(是否连接/是否风险)。
//  - HostKeyVerifier:I/O 层,调 libssh2 known_hosts API,靠手动验证。
//
//  libssh2 流程(修正 M1 骨架错误,没有 libssh2_session_known_hosts):
//  1. libssh2_session_handshake 后,libssh2_hostkey_hash(session, HASH_SHA256) 拿服务器 key。
//  2. libssh2_knownhost_init(session) 建集合。
//  3. libssh2_knownhost_readfile(hosts, "~/.ssh/known_hosts", OPENSSH) 加载。
//  4. libssh2_knownhost_check(host, key, ...) 返回 MATCH/MISMATCH/NOTFOUND/FAILURE。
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
    case rejected             // 用户拒绝
}

/// 主机密钥校验器(I/O 层,调 libssh2)。
public final class HostKeyVerifier {

    /// known_hosts 文件路径,默认 ~/.ssh/known_hosts。
    private let knownHostsPath: String

    public init(knownHostsPath: String? = nil) {
        if let path = knownHostsPath {
            self.knownHostsPath = path
        } else {
            let home = NSHomeDirectory()
            self.knownHostsPath = "\(home)/.ssh/known_hosts"
        }
    }

    /// 校验 session 的 host key。
    /// - Parameters:
    ///   - session: 已完成 handshake 的 libssh2 session。
    ///   - host: 主机名(用于 known_hosts 匹配)。
    /// - Returns: 校验决策。
    public func verify(session: OpaquePointer, host: String) -> HostKeyDecision {
        // 拿服务器 host key 的 SHA256 哈希
        guard let hashPtr = libssh2_hostkey_hash(session, LIBSSH2_HOSTKEY_HASH_SHA256) else {
            return .rejected
        }
        let fingerprint = fingerprintString(from: hashPtr, length: 32) // SHA256 = 32 bytes

        // 加载 known_hosts
        guard let hosts = libssh2_knownhost_init(session) else {
            return .trustFirstTime  // 无法加载,按首次处理(保守)
        }
        defer { libssh2_knownhost_free(hosts) }

        // 尝试读文件(不存在则首次)
        let readFileResult = libssh2_knownhost_readfile(hosts, knownHostsPath, LIBSSH2_KNOWNHOST_FILE_OPENSSH)
        let hasKnownHosts = readFileResult >= 0

        // 校验
        var store: UnsafeMutablePointer<libssh2_knownhost>? = nil
        let typemask = Int32(LIBSSH2_KNOWNHOST_TYPE_PLAIN | LIBSSH2_KNOWNHOST_KEYENC_RAW | LIBSSH2_KNOWNHOST_KEY_SSHRSA)
        let checkResult = libssh2_knownhost_check(hosts, host, hashPtr, 32, typemask, &store)

        switch checkResult {
        case LIBSSH2_KNOWNHOST_CHECK_MATCH:
            return .trusted
        case LIBSSH2_KNOWNHOST_CHECK_NOTFOUND:
            return hasKnownHosts ? .trustFirstTime : .trustFirstTime
        case LIBSSH2_KNOWNHOST_CHECK_MISMATCH:
            return .mismatch(previousFingerprint: fingerprint)
        default:
            return hasKnownHosts ? .rejected : .trustFirstTime
        }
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
