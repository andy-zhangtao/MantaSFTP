//
//  BrowserViewModel.swift
//  MantaSFTP
//
//  文件浏览的 view model。持有当前路径、文件列表、加载状态。
//  调 SFTPSession.list(I/O),不单测。
//
//  竞态修复(M5):loadCurrent 加 Task 取消,快速连续进目录时取消旧的 list 请求。
//

import SwiftUI

@Observable
final class BrowserViewModel {
    var entries: [RemoteEntry] = []
    var currentPath = "/"
    var isLoading = false
    var errorMessage: String?

    /// 当前选中条目(macOS 惯例:单击选中;双击或 Enter 进入)。
    /// 用 Set 支持 ⌘/⇧ 多选;放在 VM 里便于"前往"命令菜单直接访问。
    var selectedEntryIDs: Set<RemoteEntry.ID> = []

    /// 当前选中的文件(非目录),用于下载按钮与批量下载。
    var selectedFiles: [RemoteEntry] {
        entries.filter { selectedEntryIDs.contains($0.id) && !$0.isDirectory }
    }

    private var session: SFTPSession?
    private var navigationStack: [String] = []
    /// 当前加载任务(取消旧的防竞态)。
    private var loadTask: Task<Void, Never>?

    /// 绑定到指定连接的 SFTP 会话。
    func configure(session: SFTPSession, initialPath: String?) {
        self.session = session
        self.currentPath = initialPath ?? "/"
        self.navigationStack = []
        self.errorMessage = nil
    }

    /// 连接失败时设置错误(显示在右侧,持久)。
    func setConnectionError(_ message: String) {
        isLoading = false
        errorMessage = message
        entries = []
        session = nil
    }

    /// 加载当前目录的文件列表。取消之前的加载任务防竞态。
    func loadCurrent() async {
        loadTask?.cancel()
        loadTask = Task {
            guard let session = session else { return }
            isLoading = true
            errorMessage = nil
            do {
                let result = try await session.list(path: currentPath)
                guard !Task.isCancelled else { return }
                entries = result
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
                entries = []
            }
            isLoading = false
        }
    }

    /// 进入子目录。
    func enterDirectory(_ entry: RemoteEntry) {
        navigationStack.append(currentPath)
        currentPath = entry.path
        Task { await loadCurrent() }
    }

    /// 后退到上级目录。
    func goBack() {
        guard let previous = navigationStack.popLast() else {
            if let parent = SFTPPath.parent(of: currentPath) {
                currentPath = parent
                Task { await loadCurrent() }
            }
            return
        }
        currentPath = previous
        Task { await loadCurrent() }
    }

    /// 前往上级目录(⌘↑):始终走路径父级,不依赖历史栈。
    func goToParent() {
        guard let parent = SFTPPath.parent(of: currentPath) else { return }
        navigationStack.append(currentPath)
        currentPath = parent
        Task { await loadCurrent() }
    }

    /// 进入当前选中的目录(Enter/命令菜单)。多选时按列表顺序取第一个选中的目录。
    func enterSelectedDirectory() {
        guard let entry = entries.first(where: { selectedEntryIDs.contains($0.id) && $0.isDirectory }) else { return }
        enterDirectory(entry)
        selectedEntryIDs = []
    }

    /// 直接跳转到指定路径(面包屑/⌘L 路径栏)。清空历史栈,从新路径开始。
    func navigate(to path: String) {
        navigationStack = []
        currentPath = SFTPPath.normalize(path)
        Task { await loadCurrent() }
    }

    /// 刷新当前目录。
    func refresh() {
        Task { await loadCurrent() }
    }

    /// 当前路径的面包屑组件。
    var breadcrumbs: [String] {
        let trimmed = SFTPPath.trimTrailingSlash(currentPath)
        return trimmed.split(separator: "/").map(String.init)
    }
}
