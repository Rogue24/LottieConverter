//
//  SetupView.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import AppKit
import Combine
import FinderSync
import SwiftUI

@MainActor
final class SetupViewModel: ObservableObject {
    @Published private(set) var isExtensionEnabled = false
    @Published private(set) var folders: [AuthorizedFolder] = []
    @Published var errorMessage: String?

    private let store = AuthorizedFolderStore.shared

    /// 扩展开关由系统设置控制，没有变更回调，App 只能轮询读取。
    func refreshExtensionState() {
        isExtensionEnabled = FIFinderSyncController.isExtensionEnabled
    }

    func refreshFolders() {
        folders = store.folders(repairingStaleBookmarks: true)
    }

    func openExtensionSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    func addFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        // NSOpenPanel 属于 AppKit，文案不会自动本地化，需要显式取值。
        panel.prompt = String(localized: "Grant Access")
        panel.message = String(localized: "Choose the folders where your Lottie assets live. You can then right-click inside them to convert.")
        panel.directoryURL = URL.realUserHome

        guard panel.runModal() == .OK, !panel.urls.isEmpty else {
            return
        }

        do {
            try store.authorize(panel.urls)
            refreshFolders()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func remove(_ folder: AuthorizedFolder) {
        store.remove(id: folder.id)
        refreshFolders()
    }

    /// 在第一个已授权目录里放一份示例素材，并在 Finder 中选中它。
    func createSampleFolder() {
        guard let targetFolder = folders.first else {
            return
        }

        // 宿主 App 写入已授权目录同样要先取得访问权，只有 bookmark 记录是不够的。
        let access = SecurityScopedFolderAccess(urls: [targetFolder.url])

        do {
            let sampleURL = try withExtendedLifetime(access) {
                try SampleAssetBuilder.createSampleFolder(in: targetFolder.url)
            }
            NSWorkspace.shared.activateFileViewerSelecting([sampleURL])
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct SetupView: View {
    @StateObject private var model = SetupViewModel()

    private let statusTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    model.errorMessage = nil
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    extensionStep
                    folderStep
                    sampleStep
                }
                .padding(20)
            }

            Divider()

            footer
        }
        .frame(width: 470, height: 600)
        .onAppear {
            model.refreshExtensionState()
            model.refreshFolders()
        }
        .onReceive(statusTimer) { _ in
            model.refreshExtensionState()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshExtensionState()
            model.refreshFolders()
        }
        .alert("Operation Failed", isPresented: errorAlertBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    // MARK: - 头部

    private var header: some View {
        HStack(spacing: 14) {
            if let appIcon = NSApp.applicationIconImage {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: 52, height: 52)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: "LottieConverter")
                    .font(.system(size: 17, weight: .semibold))
                Text("Convert Lottie assets from the Finder context menu")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(20)
    }

    // MARK: - 第一步：启用扩展

    private var extensionStep: some View {
        StepSection(
            number: 1,
            title: "Enable the Finder extension",
            subtitle: "The context menu is controlled by the system extension switch. You only need to turn it on once.",
            accessory: {
                StatusBadge(isOn: model.isExtensionEnabled, onText: "Enabled", offText: "Not enabled")
            },
            content: {
                Button(model.isExtensionEnabled ? "View in System Settings" : "Open System Settings to Enable") {
                    model.openExtensionSettings()
                }
                .controlSize(.large)
                .prominentIf(!model.isExtensionEnabled)
            }
        )
    }

    // MARK: - 第二步：授权文件夹

    private var folderStep: some View {
        StepSection(
            number: 2,
            title: "Add the folders you want to use",
            subtitle: "The conversion menu only appears inside these folders and their subfolders.",
            accessory: {
                StatusBadge(
                    isOn: !model.folders.isEmpty,
                    onText: "\(model.folders.count) added",
                    offText: "None"
                )
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    folderList

                    Button {
                        model.addFolders()
                    } label: {
                        Label("Add Folder…", systemImage: "plus")
                    }
                    .controlSize(.large)
                    .prominentIf(model.folders.isEmpty)
                }
            }
        )
    }

    private var folderList: some View {
        VStack(spacing: 0) {
            if model.folders.isEmpty {
                HStack {
                    Text("No folders added yet")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 18)
            } else {
                ForEach(Array(model.folders.enumerated()), id: \.element.id) { index, folder in
                    if index > 0 {
                        Divider().padding(.leading, 12)
                    }

                    folderRow(folder)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color(nsColor: .separatorColor))
        )
    }

    private func folderRow(_ folder: AuthorizedFolder) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "folder.fill")
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: folder.url.lastPathComponent)
                    .font(.system(size: 12, weight: .medium))
                Text(verbatim: folder.url.abbreviatedDisplayPath)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            Spacer()

            Button {
                model.remove(folder)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove access")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    // MARK: - 第三步：示例素材

    private var sampleStep: some View {
        StepSection(
            number: 3,
            title: "Try it out",
            subtitle: "Creates a sample Lottie folder inside the first folder above and reveals it in Finder. Right-click that folder to see “Convert to .lottie”.",
            accessory: {
                EmptyView()
            },
            content: {
                Button {
                    model.createSampleFolder()
                } label: {
                    Label("Create Sample Folder", systemImage: "wand.and.stars")
                }
                .controlSize(.large)
                .buttonStyle(.bordered)
                .disabled(model.folders.isEmpty)
            }
        )
    }

    // MARK: - 底部

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .foregroundStyle(.secondary)
            Text("Once set up you can close this window. The context menu keeps working without this app running.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}

// MARK: - 复用组件

private struct StepSection<Accessory: View, Content: View>: View {
    let number: Int
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    @ViewBuilder let accessory: () -> Accessory
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Text(verbatim: "\(number)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color.accentColor))

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                accessory()
            }

            content()
                .padding(.leading, 28)
        }
    }
}

private struct StatusBadge: View {
    let isOn: Bool
    let onText: LocalizedStringKey
    let offText: LocalizedStringKey

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isOn ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text(isOn ? onText : offText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color(nsColor: .quaternaryLabelColor).opacity(0.4)))
    }
}

private extension View {
    /// 让"还没做的那一步"的按钮更显眼，做完了就退回普通样式。
    @ViewBuilder
    func prominentIf(_ isProminent: Bool) -> some View {
        if isProminent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered)
        }
    }
}

// MARK: - 路径展示

private extension URL {
    /// NSOpenPanel 需要定位到用户真实的主目录，而不是沙盒容器。
    static var realUserHome: URL {
        FileHelper.realUserHomeURL
    }

    var abbreviatedDisplayPath: String {
        let homePath = URL.realUserHome.standardizedFileURL.path
        let selfPath = standardizedFileURL.path

        guard selfPath == homePath || selfPath.hasPrefix(homePath + "/") else {
            return selfPath
        }

        return "~" + selfPath.dropFirst(homePath.count)
    }
}
