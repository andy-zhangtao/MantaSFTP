//
//  TransferPanelView.swift
//  MantaSFTP
//
//  传输面板:常驻窗口底部,展示所有传输任务及进度。
//
//  动效(M5 落地):
//  - 进度条:Animations.progress 平滑填充(经 ProgressSampler 15Hz 采样)
//  - 任务增删:.transition + Animations.listAnimation 滑动
//  - 折叠:Animations.spring
//  - 状态图标:symbolEffect(.bounce) 完成,contentTransition(.symbolEffect(.replace)) 暂停/恢复
//
//  M6:
//  - 失败任务高亮(红色背景) + 错误信息 + 重试按钮(断点续传)
//

import SwiftUI

struct TransferPanelView: View {
    @Environment(AppState.self) private var state
    @State private var isCollapsed = false

    /// 速率格式化(行内与聚合共用,同 BrowserView 的 sizeFormatter 风格)。
    fileprivate static let rateFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.countStyle = .file
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            // 面板标题栏
            HStack {
                Label("传输", systemImage: "arrow.up.arrow.down")
                    .font(.headline)
                Spacer()
                let activeCount = state.transferQueue.jobs.filter {
                    $0.phase == .running || $0.phase == .queued
                }.count
                if activeCount > 0 {
                    Text("\(activeCount) 个进行中")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                        .transition(.opacity)
                }
                // 聚合速率(进度可见性:传输中的总吞吐一目了然)
                let runningJobs = state.transferQueue.jobs.filter { $0.phase == .running }
                let upSpeed = runningJobs.filter { $0.direction == .upload }.reduce(0.0) { $0 + $1.speed }
                let downSpeed = runningJobs.filter { $0.direction == .download }.reduce(0.0) { $0 + $1.speed }
                if upSpeed > 0 || downSpeed > 0 {
                    Text(aggregateSpeedText(up: upSpeed, down: downSpeed))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .transition(.opacity)
                }
                // 全部完成反馈(纯派生状态,无定时器;新任务入队或清除后自然消失)
                if !state.transferQueue.jobs.isEmpty,
                   state.transferQueue.jobs.allSatisfy({ $0.phase == .done || $0.phase == .cancelled }) {
                    Label("全部完成", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .symbolEffect(.bounce)
                        .transition(.opacity)
                }
                Button {
                    withAnimation(Animations.spring) { isCollapsed.toggle() }
                } label: {
                    Image(systemName: isCollapsed ? "chevron.up" : "chevron.down")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderless)

                if !state.transferQueue.jobs.isEmpty {
                    Button("清除已完成") {
                        withAnimation(Animations.listAnimation) {
                            state.transferQueue.clearFinished()
                        }
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, Theme.Spacing.comfortable)
            .padding(.vertical, Theme.Spacing.tight)
            .background(.bar)

            if !isCollapsed {
                Divider()

                // 任务列表
                if state.transferQueue.jobs.isEmpty {
                    Text("没有传输任务")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                        .padding(.vertical, Theme.Spacing.comfortable)
                        .transition(.opacity)
                } else {
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(state.transferQueue.jobs) { job in
                                TransferRowView(job: job)
                                    .transition(
                                        .opacity.combined(with: .move(edge: .trailing))
                                    )
                            }
                        }
                        .padding(Theme.Spacing.tight)
                    }
                    .frame(maxHeight: 180)
                    .transition(.opacity)
                }
            }
        }
        .animation(Animations.spring, value: isCollapsed)
        .animation(Animations.listAnimation, value: state.transferQueue.jobs.count)
    }

    // MARK: - 聚合速率

    /// 聚合速率文本:"↑ 3.2 MB/s · ↓ 5.1 MB/s",无流量的一侧省略。
    private func aggregateSpeedText(up: Double, down: Double) -> String {
        var parts: [String] = []
        if up > 0 { parts.append("↑ \(rateString(up))") }
        if down > 0 { parts.append("↓ \(rateString(down))") }
        return parts.joined(separator: " · ")
    }

    private func rateString(_ bytesPerSecond: Double) -> String {
        Self.rateFormatter.string(fromByteCount: Int64(bytesPerSecond)) + "/s"
    }
}

private struct TransferRowView: View {
    @Environment(AppState.self) private var state
    let job: TransferJob

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: job.direction == .upload ? "arrow.up" : "arrow.down")
                .foregroundStyle(.secondary)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(job.localURL.lastPathComponent)
                    .lineLimit(1)
                    .font(.caption)

                // 失败时显示错误信息
                if job.phase == .failed, let error = job.error {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 4) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .frame(maxWidth: .infinity)
                        .animation(Animations.progress, value: job.transferredBytes)

                    Text("\(Int(progress * 100))%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                        .monospacedDigit()
                        .animation(nil, value: job.transferredBytes)
                }

                // 速率 + 剩余时间(进度可见性:等待可预期,心流关键)
                if job.phase == .running, job.speed > 0 {
                    Text(speedText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            statusView
        }
        .padding(.horizontal, Theme.Spacing.standard)
        .padding(.vertical, Theme.Spacing.tight)
        // 失败高亮:红色背景 + 边框,醒目提示
        .background(
            RoundedRectangle(cornerRadius: Theme.CornerRadius.small)
                .fill(job.phase == .failed ? Color.red.opacity(0.12) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.CornerRadius.small)
                .stroke(job.phase == .failed ? Color.red.opacity(0.5) : Color.clear, lineWidth: 1)
        )
        .animation(Animations.spring, value: job.phase)
    }

    private var progress: Double {
        guard job.totalBytes > 0 else { return 0 }
        return Double(job.transferredBytes) / Double(job.totalBytes)
    }

    /// 速率与剩余时间文本:"12.3 MB/s · 剩余 2 分 15 秒"。
    private var speedText: String {
        var text = TransferPanelView.rateFormatter.string(fromByteCount: Int64(job.speed)) + "/s"
        if job.eta > 0 {
            text += " · 剩余 \(Self.etaString(job.eta))"
        }
        return text
    }

    /// 剩余时间文本(时分秒)。
    private static func etaString(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) 秒" }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes) 分 \(total % 60) 秒" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分"
    }

    @ViewBuilder
    private var statusView: some View {
        switch job.phase {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .symbolEffect(.bounce)
        case .failed:
            HStack(spacing: 6) {
                // 重试按钮(断点续传)
                Button {
                    withAnimation(Animations.listAnimation) {
                        state.transferQueue.retry(job.id)
                    }
                } label: {
                    Label("重试", systemImage: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.red)

                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
                    .symbolEffect(.bounce)
            }
        case .cancelled:
            Image(systemName: "minus.circle")
                .foregroundStyle(.secondary)
        case .running:
            Button {
                job.requestPause()
            } label: {
                Image(systemName: "pause.circle")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
        case .paused:
            Button {
                job.resume()
            } label: {
                Image(systemName: "play.circle")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
        case .queued:
            Text("等待")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
