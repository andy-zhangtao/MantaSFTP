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
            .padding(.horizontal)
            .padding(.vertical, 6)
            .background(.bar)

            if !isCollapsed {
                Divider()

                // 任务列表
                if state.transferQueue.jobs.isEmpty {
                    Text("没有传输任务")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                        .padding(.vertical, 12)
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
                        .padding(4)
                    }
                    .frame(maxHeight: 180)
                    .transition(.opacity)
                }
            }
        }
        .animation(Animations.spring, value: isCollapsed)
        .animation(Animations.listAnimation, value: state.transferQueue.jobs.count)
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
            }

            statusView
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        // 失败高亮:红色背景 + 边框,醒目提示
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(job.phase == .failed ? Color.red.opacity(0.12) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(job.phase == .failed ? Color.red.opacity(0.5) : Color.clear, lineWidth: 1)
        )
        .animation(Animations.spring, value: job.phase)
    }

    private var progress: Double {
        guard job.totalBytes > 0 else { return 0 }
        return Double(job.transferredBytes) / Double(job.totalBytes)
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
