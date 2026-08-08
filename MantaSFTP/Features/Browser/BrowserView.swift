//
//  BrowserView.swift
//  MantaSFTP
//
//  远程文件浏览:Table 列表 + 工具栏(后退/路径/刷新) + 双击进目录 + 上传/下载按钮 + 拖拽上传。
//
//  动效(M5):
//  - 目录切换:Animations.transition 淡入淡出
//  - 拖拽高亮:Animations.spring 柔和过渡
//  - 加载/错误态:.transition(.opacity) 切换
//  - formatSize:ByteCountFormatter 缓存为 static(性能修复)
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers
import os

private let browserLogger = Logger(subsystem: "io.manta.sftp", category: "BrowserView")

struct BrowserView: View {
    @Environment(AppState.self) private var state
    @State private var viewModel = BrowserViewModel()
    @State private var selectedEntryID: String?
    @State private var showingUploadPicker = false
    @State private var isDropTargeted = false

    let connection: ConnectionProfile

    /// 缓存的 ByteCountFormatter(避免每行实例化)。
    private static let sizeFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.countStyle = .file
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            browserToolbar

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
                    Text(entry.isDirectory ? "--" : Self.sizeFormatter.string(fromByteCount: entry.size))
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
                if let id = newID,
                   let entry = viewModel.entries.first(where: { $0.id == id }),
                   entry.isDirectory {
                    withAnimation(Animations.spring) {
                        viewModel.enterDirectory(entry)
                    }
                    selectedEntryID = nil
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers)
                return true
            }
            .background(isDropTargeted ? Color.accentColor.opacity(0.1) : Color.clear)
        }
        .overlay {
            if viewModel.isLoading {
                ProgressView("加载中...")
                    .transition(.opacity)
            } else if let error = viewModel.errorMessage {
                ContentUnavailableView(
                    "加载失败",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
                .transition(.opacity)
            } else if viewModel.entries.isEmpty {
                ContentUnavailableView(
                    "空目录",
                    systemImage: "folder",
                    description: Text("此目录没有文件,拖入文件可上传")
                )
                .transition(.opacity)
            }
        }
        .animation(Animations.spring, value: viewModel.currentPath)
        .animation(Animations.spring, value: isDropTargeted)
        .animation(Animations.spring, value: viewModel.isLoading)
        // id 组合 connection.id + connectionAttempt:
        // 点击"连接"按钮时 connectionAttempt 变化,强制重新 setupSession
        .task(id: "\(connection.id)#\(state.connectionAttempt)") {
            await setupSession()
        }
        .fileImporter(isPresented: $showingUploadPicker, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                for url in urls {
                    handleUploadFile(url)
                }
            case .failure(let error):
                state.errorToast = AppState.ErrorToast(message: "选择文件失败: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - 工具栏

    private var browserToolbar: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(Animations.spring) {
                    viewModel.goBack()
                }
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(viewModel.currentPath == "/")

            Text(viewModel.currentPath)
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                withAnimation(Animations.spring) {
                    viewModel.refresh()
                }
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
        browserLogger.info("setupSession: connecting to \(connection.name) (\(connection.host):\(connection.port)) defaultPath=\(connection.defaultRemotePath ?? "nil")")
        state.transferQueue.activeConnectionID = connection.id
        state.transferQueue.sessionProvider = { [weak state] connID in
            try await state!.session(for: connID)
        }

        do {
            let session = try await state.session(for: connection.id)
            browserLogger.info("setupSession: connected, loading default path")
            viewModel.configure(session: session, initialPath: connection.defaultRemotePath)
            await viewModel.loadCurrent()
        } catch {
            browserLogger.error("setupSession: FAILED \(error.localizedDescription)")
            // 失败反馈显示在右侧(持久),而非只 toast(3 秒消失)
            viewModel.setConnectionError(error.localizedDescription)
            state.errorToast = AppState.ErrorToast(message: error.localizedDescription)

            // 会话可能已失效(如断开重连),清理连接池让下次重新连接
            let identity = SSHSessionPool.Identity(
                host: connection.host, port: connection.port, user: connection.user
            )
            state.sessionPool.invalidate(identity)
        }
    }

    private func handleUploadFile(_ url: URL) {
        browserLogger.info("handleUploadFile: url=\(url.path)")

        // 沙盒下需要安全作用域访问用户选择的文件。
        // 关键:不能在这里 defer stopAccessing,因为上传是异步的,
        // 作用域在函数返回后释放,异步读文件会失败。
        // 解决:把文件复制到 App 容器的临时目录,然后上传副本。
        let didStartAccess = url.startAccessingSecurityScopedResource()
        defer { if didStartAccess { url.stopAccessingSecurityScopedResource() } }

        let size = TransferExecutor.localFileSize(at: url)
        browserLogger.info("handleUploadFile: size=\(size) didStartAccess=\(didStartAccess)")

        if size == 0 {
            browserLogger.error("handleUploadFile: file is empty or inaccessible: \(url.path)")
            state.errorToast = AppState.ErrorToast(message: "文件为空或无法访问: \(url.lastPathComponent)")
            return
        }

        // 复制到临时目录(沙盒可访问),解决异步上传时安全作用域已释放的问题
        let tempDir = FileManager.default.temporaryDirectory
        let tempURL = tempDir.appendingPathComponent("manta_upload_\(UUID().uuidString)_\(url.lastPathComponent)")
        do {
            try FileManager.default.copyItem(at: url, to: tempURL)
            browserLogger.info("handleUploadFile: copied to temp: \(tempURL.path)")
        } catch {
            browserLogger.error("handleUploadFile: failed to copy to temp: \(error.localizedDescription)")
            state.errorToast = AppState.ErrorToast(message: "无法访问文件: \(error.localizedDescription)")
            return
        }

        let remotePath = SFTPPath.join(parent: viewModel.currentPath, component: url.lastPathComponent)
        let job = TransferExecutor.createUploadJob(localURL: tempURL, remotePath: remotePath, fileSize: size)
        browserLogger.info("handleUploadFile: enqueued job remote=\(remotePath) tempLocal=\(tempURL.path)")

        withAnimation(Animations.listAnimation) {
            state.transferQueue.enqueue(job)
        }

        // 上传完成后清理临时文件
        Task {
            await TransferExecutor.waitForCompletion(job)
            try? FileManager.default.removeItem(at: tempURL)
            browserLogger.info("handleUploadFile: cleaned up temp file: \(tempURL.path)")
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) {
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                DispatchQueue.main.async {
                    handleUploadFile(url)
                }
            }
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
            withAnimation(Animations.listAnimation) {
                state.transferQueue.enqueue(job)
            }
        }
    }
}
