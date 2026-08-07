//
//  HostKeyVerifier.swift
//  MantaSFTP
//
//  known_hosts 校验。host key 变更时弹窗告警,绝不静默接受。
//
//  策略:
//  - 首次连接:记录 fingerprint,询问用户是否信任(写入本地 known_hosts)。
//  - 后续连接:fingerprint 匹配则放行;不匹配则阻塞并告警(可能中间人)。
//  - 持久化到 Application Support,格式兼容 OpenSSH known_hosts。
//

import Foundation

/// 主机密钥校验器。
final class HostKeyVerifier {
    /// 校验 host key。返回是否允许连接。
    func verify(host: String, port: Int, fingerprint: String) async -> HostKeyDecision {
        // M2: 读取本地 known_hosts -> 比对 -> 返回决策
        .trustFirstTime
    }
}

enum HostKeyDecision {
    case trusted
    case trustFirstTime
    case mismatch(previousFingerprint: String)
    case rejected
}
