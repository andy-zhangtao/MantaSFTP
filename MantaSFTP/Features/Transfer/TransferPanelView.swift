//
//  TransferPanelView.swift
//  MantaSFTP
//
//  传输面板:常驻窗口底部,展示所有传输任务及进度。
//
//  动效(M5 落地):进度条绑 @Observable 采样值,增删 withAnimation。
//  M3:基础进度条 + 暂停/取消按钮,先可用。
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
                }
                Button {
                    withAnimation { isCollapsed.toggle() }
                } label: {
                    Image(systemName: isCollapsed ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.borderless)

                if !state.transferQueue.jobs.isEmpty {
                    Button("清除已完成") {
                        state.transferQueue.clearFinished()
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
                } else {
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(state.transferQueue.jobs) { job in
                                TransferRowView(job: job)
                            }
                        }
                        .padding(4)
                    }
                    .frame(maxHeight: 150)
                }
            }
        }
    }
}

private struct TransferRowView: View {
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

                HStack(spacing: 4) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .frame(maxWidth: .infinity)

                    Text("\(Int(progress * 100))%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
            }

            // 状态/操作
            statusView
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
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
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "minus.circle")
                .foregroundStyle(.secondary)
        case .running:
            Button {
                job.requestPause()
            } label: {
                Image(systemName: "pause.circle")
            }
            .buttonStyle(.borderless)
        case .paused:
            Button {
                job.resume()
            } label: {
                Image(systemName: "play.circle")
            }
            .buttonStyle(.borderless)
        case .queued:
            Text("等待")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
