//
//  MainView.swift
//  LottieConverter
//
//  Created by Codex on 2026/04/23.
//

import AppKit
import SwiftUI

struct MainView: View {
    @State private var authorizedFolderURLs: [URL] = []
    @State private var errorMessage = ""
    @State private var isShowingError = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                configurationSection
                chineseUsageSection
                Divider()
                englishUsageSection
            }
            .padding(24)
        }
        .frame(minWidth: 680, minHeight: 560)
        .onAppear {
            reloadAuthorizedFolders()
        }
        .alert("无法更新授权文件夹", isPresented: $isShowingError) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
    }

    private var configurationSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("操作配置")
                    .font(.system(size: 26, weight: .semibold))

                Text("LottieConverter 只需要打开一次，用来授权 Finder 扩展可访问的文件夹。授权完成后，你可以关闭这个窗口，后续直接在 Finder 右键菜单中转换。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .center, spacing: 12) {
                Label(authorizationStatusText, systemImage: authorizedFolderURLs.isEmpty ? "folder.badge.questionmark" : "checkmark.circle")
                    .foregroundStyle(authorizationStatusColor)

                Spacer()

                Button {
                    chooseAuthorizedFolders()
                } label: {
                    Label("选择授权文件夹", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    openFinderExtensionSettings()
                } label: {
                    Label("打开 Finder 扩展设置", systemImage: "gearshape")
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("已授权文件夹")
                    .font(.headline)

                if authorizedFolderURLs.isEmpty {
                    Text("选择包含 .lottie 文件或 Lottie JSON 资源文件夹的目录。扩展只会在这些目录中显示右键菜单。")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(authorizedFolderURLs, id: \.standardizedFileURL.path) { folderURL in
                            authorizedFolderRow(for: folderURL)
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var authorizationStatusText: String {
        if authorizedFolderURLs.isEmpty {
            return "尚未选择授权文件夹"
        }

        return "已授权 \(authorizedFolderURLs.count) 个文件夹"
    }

    private var authorizationStatusColor: Color {
        authorizedFolderURLs.isEmpty ? .secondary : .green
    }

    private func authorizedFolderRow(for folderURL: URL) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "folder")
                .foregroundStyle(.secondary)
                .frame(width: 18)

            Text(folderURL.path)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(folderURL.path)

            Spacer(minLength: 12)

            Button("在 Finder 中显示") {
                FileHelper.withSecurityScopedAccess(to: [folderURL]) {
                    NSWorkspace.shared.activateFileViewerSelecting([folderURL])
                }
            }

            Button("移除") {
                removeAuthorizedFolder(folderURL)
            }
        }
        .font(.callout)
    }

    private var chineseUsageSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("怎么使用")
                .font(.title3.weight(.semibold))

            VStack(alignment: .leading, spacing: 8) {
                Text("1. 打开 LottieConverter，选择你想使用右键转换功能的文件夹。")
                Text("2. 在系统设置中启用 Lottie Finder Extension。")
                Text("3. 关闭 LottieConverter；之后不需要保持 App 打开。")
                Text("4. 在已授权目录中右键 .lottie 文件，选择 Extract to lottie folder。")
                Text("5. 在已授权目录中右键包含顶层 .json 文件的文件夹，选择 Convert to .lottie。")
                Text("6. 转换结果会生成在原文件或原文件夹旁边，并自动在 Finder 中显示。")
            }
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Text("权限说明")
                .font(.headline)
                .padding(.top, 4)

            Text("为了符合 macOS 沙盒规则，扩展只能访问你明确授权的文件夹。如果你想在新的目录中使用右键转换，请重新打开 App 并添加该目录。")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var englishUsageSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How to Use")
                .font(.title3.weight(.semibold))

            VStack(alignment: .leading, spacing: 8) {
                Text("1. Open LottieConverter and choose the folders where you want Finder conversion commands to appear.")
                Text("2. Enable Lottie Finder Extension in System Settings.")
                Text("3. Close LottieConverter; the app does not need to stay open.")
                Text("4. In an authorized folder, right-click a .lottie file and choose Extract to lottie folder.")
                Text("5. In an authorized folder, right-click a folder containing top-level .json files and choose Convert to .lottie.")
                Text("6. The converted item is created next to the original item and revealed in Finder.")
            }
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Text("The Finder extension can only access folders you explicitly authorize. To use conversion in another folder, open LottieConverter again and add that folder.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chooseAuthorizedFolders() {
        let panel = NSOpenPanel()
        panel.title = "选择授权文件夹"
        panel.prompt = "授权"
        panel.message = "选择包含 .lottie 文件或 Lottie JSON 资源文件夹的目录。"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true

        guard panel.runModal() == .OK else {
            return
        }

        do {
            authorizedFolderURLs = try AuthorizedFolderStore.addFolderURLs(panel.urls)
            AuthorizedFolderStore.postFoldersDidChange()
        } catch {
            presentError(error)
        }
    }

    private func openFinderExtensionSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Extensions-Settings.extension") else {
            return
        }

        NSWorkspace.shared.open(url)
    }

    private func removeAuthorizedFolder(_ folderURL: URL) {
        do {
            authorizedFolderURLs = try AuthorizedFolderStore.removeFolderURL(folderURL)
            AuthorizedFolderStore.postFoldersDidChange()
        } catch {
            presentError(error)
        }
    }

    private func reloadAuthorizedFolders() {
        do {
            authorizedFolderURLs = try AuthorizedFolderStore.loadFolderURLs()
        } catch {
            presentError(error)
        }
    }

    private func presentError(_ error: Error) {
        errorMessage = error.localizedDescription
        isShowingError = true
    }
}
