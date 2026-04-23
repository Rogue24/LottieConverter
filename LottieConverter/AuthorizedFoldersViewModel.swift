//
//  AuthorizedFoldersViewModel.swift
//  LottieConverter
//
//  Created by Codex on 2026/04/23.
//

import AppKit
import Combine
import Foundation
import OSLog

@MainActor
final class AuthorizedFoldersViewModel: ObservableObject {
    @Published private(set) var folders: [AuthorizedFolder] = []
    @Published var errorMessage: String?

    private let store: AuthorizedFolderStore
    private let logger = Logger(subsystem: "com.zhoujianping.LottieConverter", category: "AuthorizedFoldersViewModel")

    init(store: AuthorizedFolderStore = AuthorizedFolderStore()) {
        self.store = store
        refresh()
    }

    func refresh() {
        folders = store.loadFolders()
    }

    func chooseFolders() {
        let panel = NSOpenPanel()
        panel.title = "Choose Folders"
        panel.message = """
        LottieConverter only shows Finder actions inside authorized folders and their subfolders.
        LottieConverter 只会在这些已授权文件夹及其子目录中显示 Finder 右键菜单。
        """
        panel.prompt = "Authorize / 授权"
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.resolvesAliases = true

        guard panel.runModal() == .OK else {
            return
        }

        do {
            folders = try store.addFolders(panel.urls)
        } catch {
            logger.error("写入授权目录失败: \(error.localizedDescription, privacy: .public)")
            errorMessage = """
            Unable to save the authorized folders.
            无法保存授权目录，请重试。
            """
        }
    }

    func removeFolder(_ folder: AuthorizedFolder) {
        folders = store.removeFolder(folder)
    }

    func revealFolder(_ folder: AuthorizedFolder) {
        NSWorkspace.shared.activateFileViewerSelecting([folder.url])
    }

    func openExtensionsSettings() {
        if let extensionsURL = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences"),
           NSWorkspace.shared.open(extensionsURL) {
            return
        }

        let fallbackURL = URL(fileURLWithPath: "/System/Applications/System Settings.app")
        guard NSWorkspace.shared.open(fallbackURL) else {
            errorMessage = """
            Unable to open System Settings. Please enable the Finder extension manually in System Settings > General > Login Items & Extensions > Finder Extensions.
            无法打开系统设置，请手动前往“系统设置 > 通用 > 登录项与扩展 > Finder 扩展”启用扩展。
            """
            return
        }
    }

    func dismissError() {
        errorMessage = nil
    }
}
