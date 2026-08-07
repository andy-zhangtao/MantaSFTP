//
//  BrowserView.swift
//  MantaSFTP
//
//  远程文件浏览:Table 列表 + 工具栏(后退/路径/刷新) + 双击进目录 + 上传/下载按钮。
//
//  性能要点(WWDC23):
//  - Table(of: RemoteEntry.self),ForEach 用 entry.id(完整路径)。
//  - BrowserViewModel 用 @Observable,只让读 entries 的视图重算。
//  - SFTP 操作全 async,不卡主线程。
//

import SwiftUI
import AppKit

struct BrowserView: View {
    @Environment(AppState.self) private var state
    @State private var viewModel = BrowserViewModel()
    @State private var selectedEntryID: String?
    @State private var showingUploadPicker = false

    let connection: ConnectionProfile

    var body: some View {
        VStack(spacing: 0) {
            // 工具栏
            browserToolbar

            // 文件列表
            Table(viewModel.entries, selection: $selectedEntryID) {
                TableColumn("") { entry in
                    Image(systemName: entry.isDirectory ? "folder" : "doc")
                        .foregroundStyle(entry.isDirectory ? Color.accentColor : Color.secondary)
                }
                .width(30)

                TableColumn("名称") { entry in
                    Text(entry.name)
                        .fontWeight(entry.isDirectory ? .medium : .regular)
                }

                TableColumn("大小") { entry in
                    Text(entry.isDirectory ? "--" : formatSize(entry.size))
                        .foregroundStyle(.secondary)
                        .font(.system(.body, design: .monospaced))
                }
                .width(100)

                TableColumn("修改时间") { entry in
                    Text(entry.mtime, style: .date)
                        .foregroundStyle(.secondary)
                }
                .width(150)
            }
            .onChange(of: selectedEntryID) { _, newID in
                // 双击目录进入
                if let id = newID,
                   let entry = viewModel.entries.first(where: { $0.id == id }),
                   entry.isDirectory {
                    viewModel.enterDirectory(entry)
                    selectedEntryID = nil
                }
            }
        }
        .overlay {
            if viewModel.isLoading {
                ProgressView("加载中...")
            } else if let error = viewModel.errorMessage {
                ContentUnavailableView(
                    "加载失败",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
            } else if viewModel.entries.isEmpty {
                ContentUnavailableView(
                    "空目录",
                    systemImage: "folder",
                    description: Text("此目录没有文件")
                )
            }
        }
        .task(id: connection.id) {
            await setupSession()
        }
        .fileImporter(isPresented: $showingUploadPicker, allowedContentTypes: [.data]) { result in
            handleUploadPick(result)
        }
    }

    // MARK: - 工具栏

    private var browserToolbar: some View {
        HStack(spacing: 8) {
            Button {
                viewModel.goBack()
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(viewModel.currentPath == "/" )

            // 路径面包屑
            Text(viewModel.currentPath)
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                viewModel.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
            }

            Divider().frame(height: 16)

            Button {
                showingUploadPicker = true
            } label: {
                Label("上传", systemImage: "arrow.up.circle")
            }

            if let id = selectedEntryID,
               let entry = viewModel.entries.first(where: { $0.id == id }),
               !entry.isDirectory {
                Button {
                    showDownloadPanel(for: entry)
                } label: {
                    Label("下载", systemImage: "arrow.down.circle")
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - 操作

    private func setupSession() async {
        do {
            let session = try await state.session(for: connection.id)
            viewModel.configure(session: session, initialPath: connection.defaultRemotePath)
            await viewModel.loadCurrent()
        } catch {
            state.errorToast = AppState.ErrorToast(message: error.localizedDescription)
        }
    }

    private func handleUploadPick(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let size = TransferExecutor.localFileSize(at: url)
            let remotePath = SFTPPath.join(parent: viewModel.currentPath, component: url.lastPathComponent)
            let job = TransferExecutor.createUploadJob(localURL: url, remotePath: remotePath, fileSize: size)
            state.transferQueue.enqueue(job)
            Task {
                let session = try? await state.session(for: connection.id)
                if let session = session {
                    await TransferExecutor.executeUpload(job: job, session: session)
                }
            }
        case .failure(let error):
            state.errorToast = AppState.ErrorToast(message: "选择文件失败: \(error.localizedDescription)")
        }
    }

    private func showDownloadPanel(for entry: RemoteEntry) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = entry.name
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            let job = TransferExecutor.createDownloadJob(
                remotePath: entry.path, localURL: url, fileSize: entry.size
            )
            state.transferQueue.enqueue(job)
            Task {
                let session = try? await state.session(for: connection.id)
                if let session = session {
                    await TransferExecutor.executeDownload(job: job, session: session)
                }
            }
        }
    }

    // MARK: - 工具

    private func formatSize(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
