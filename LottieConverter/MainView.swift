//
//  MainView.swift
//  LottieConverter
//
//  Created by Codex on 2026/04/23.
//

import SwiftUI

struct MainView: View {
    @ObservedObject var viewModel: AuthorizedFoldersViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                englishSection
                Divider()
                    .padding(.vertical, 4)
                chineseSection
            }
            .padding(24)
        }
        .frame(minWidth: 640, minHeight: 460)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert("Action Failed\n操作失败", isPresented: errorBinding) {
            Button("OK / 好", role: .cancel) {
                viewModel.dismissError()
            }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private var englishSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("LottieConverter is a Finder Extension")
                .font(.system(size: 28, weight: .semibold))

            Text("Use this app only to authorize folders and enable the Finder extension.")
                .font(.headline)

            Text("The actual conversion commands are available from the Finder context menu.")
                .foregroundStyle(.secondary)

            englishActionSection
                .padding(.top, 4)

            englishFoldersSection
                .padding(.top, 6)

            englishStepsSection
                .padding(.top, 2)
        }
    }

    private var englishActionSection: some View {
        HStack(spacing: 12) {
            Button {
                viewModel.chooseFolders()
            } label: {
                Label("Choose Folders", systemImage: "plus")
            }
            .controlSize(.large)

            Button {
                viewModel.openExtensionsSettings()
            } label: {
                Label("Open Extension Settings", systemImage: "slider.horizontal.3")
            }
            .controlSize(.large)
        }
    }

    private var englishFoldersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Authorized Folders")
                .font(.headline)

            Text("The Finder extension only appears inside these folders and their subfolders.")
                .foregroundStyle(.secondary)

            if viewModel.folders.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No folders have been authorized yet.")
                        .font(.headline)

                    Text("Choose a folder above, then enable the Finder extension in System Settings.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
            } else {
                List {
                    ForEach(viewModel.folders) { folder in
                        FolderRow(
                            folder: folder,
                            revealAction: { viewModel.revealFolder(folder) },
                            removeAction: { viewModel.removeFolder(folder) }
                        )
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.plain)
                .frame(minHeight: 180)
            }
        }
    }

    private var englishStepsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How to Use")
                .font(.headline)

            Text("1. Launch LottieConverter.")
            Text("2. Choose a folder for Finder integration.")
            Text("3. Enable the Finder extension in System Settings.")
            Text("4. Right-click supported items inside the authorized folder.")
        }
        .foregroundStyle(.secondary)
    }

    private var chineseSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("LottieConverter 是一个 Finder 扩展")
                .font(.system(size: 24, weight: .semibold))

            Text("这个窗口仅用于授权文件夹并启用 Finder 扩展。")
                .font(.headline)

            Text("真正的转换功能请在 Finder 右键菜单中使用。")
                .foregroundStyle(.secondary)

            chineseActionSection
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 12) {
                Text("已授权文件夹")
                    .font(.headline)

                if viewModel.folders.isEmpty {
                    Text("当前还没有授权目录，请先点击上方的“Choose Folders”。")
                        .foregroundStyle(.secondary)
                } else {
                    Text("上方列表展示当前已授权的目录，可在 Finder 中显示或移除。")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 6)

            VStack(alignment: .leading, spacing: 12) {
                Text("使用步骤")
                    .font(.headline)

                Text("1. 打开 LottieConverter。")
                Text("2. 选择要启用 Finder 扩展的文件夹。")
                Text("3. 在系统设置中启用 Finder 扩展。")
                Text("4. 在已授权目录中右键使用转换功能。")
            }
            .foregroundStyle(.secondary)
            .padding(.top, 2)
        }
    }

    private var chineseActionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("操作入口")
                .font(.headline)

            HStack(spacing: 12) {
                Button {
                    viewModel.chooseFolders()
                } label: {
                    Label("选择要启用的文件夹", systemImage: "plus")
                }
                .controlSize(.large)

                Button {
                    viewModel.openExtensionsSettings()
                } label: {
                    Label("打开扩展设置", systemImage: "slider.horizontal.3")
                }
                .controlSize(.large)
            }

            Text("请先选择文件夹，再到系统设置中启用 Finder 扩展。")
                .foregroundStyle(.secondary)
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissError()
                }
            }
        )
    }
}

private struct FolderRow: View {
    let folder: AuthorizedFolder
    let revealAction: () -> Void
    let removeAction: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "folder.fill")
                .font(.title2)
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 6) {
                Text(folder.url.lastPathComponent)
                    .font(.headline)

                Text(folder.url.path)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 16)

            HStack(spacing: 8) {
                Button("Reveal in Finder", action: revealAction)
                Button("Remove", role: .destructive, action: removeAction)
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
}
