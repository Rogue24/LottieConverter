//
//  SetupView.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import AppKit
import Combine
import FinderSync
import OSLog
import SwiftUI

/// 第一步的检测结果。
///
/// 刻意不提供 "disabled"：宿主进程没有任何办法断定扩展一定没启用
/// （见 `ExtensionHeartbeat` 的说明），能确定的只是自己有没有探测到它。
/// 把探测不到说成「未启用」，在系统开关明明已经打开时就是一条假报错。
enum ExtensionStatus {
    case checking
    case enabled
    case notDetected
}

@MainActor
final class SetupViewModel: ObservableObject {
    @Published private(set) var extensionStatus: ExtensionStatus = .checking
    @Published private(set) var folders: [AuthorizedFolder] = []
    @Published var errorMessage: String?

    /// 回应探测的扩展是否来自另一份副本，也就是系统开关作用在了别的 App 上。
    ///
    /// 只认这个信号，不去查 LaunchServices 里注册了几份同 bundle id 的 App：
    /// 那种查询会把 DerivedData、xcarchive 里的构建产物一并算进来，在开发机上必然误报，
    /// 而且「存在其他副本」并不等于「开关作用在别处」。握手回应的来路才是确凿证据。
    @Published private(set) var respondingExtensionIsForeign = false

    private let store = AuthorizedFolderStore.shared
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieConverter",
        category: "SetupViewModel"
    )

    /// 一轮探测最多等多久。扩展进程冷启动可能要一两秒，给足余量。
    private static let probeTimeout: TimeInterval = 4
    /// 得出结论后隔多久静默复查一次，用户中途改了系统开关也能跟上。
    private static let recheckInterval: TimeInterval = 5

    private var pingSentAt: Date?
    private var probeDeadline: Date?
    private var nextProbeAt: Date?

    // MARK: - 扩展状态

    /// 主动发起一轮探测：写下 Ping，等扩展回 Pong。
    func probeExtension() {
        pingSentAt = ExtensionHeartbeat.sendPing()
        probeDeadline = Date().addingTimeInterval(Self.probeTimeout)
        nextProbeAt = nil
        pollExtensionStatus()
    }

    /// 由界面上的定时器驱动。
    ///
    /// 状态只在拿到明确结论时才更新，探测期间维持原样：
    /// 否则每轮静默复查都会先闪一下 checking 再回到 enabled。
    func pollExtensionStatus() {
        // 官方 API 说启用就直接采信,它只会漏报不会误报。
        if FIFinderSyncController.isExtensionEnabled {
            // 系统认的是本副本自带的扩展，之前那次「回应来自别处」的结论就该作废，
            // 否则用户删掉多余副本后警告还会一直挂着。
            respondingExtensionIsForeign = false
            finishProbe(with: .enabled, reason: "系统开关已确认")
            return
        }

        if let pingSentAt, let pong = ExtensionHeartbeat.readPong(newerThan: pingSentAt) {
            respondingExtensionIsForeign = !isBundledExtension(atPath: pong.extensionBundlePath)
            let reason = respondingExtensionIsForeign
                ? "扩展回应了探测，但它属于另一份副本：\(pong.extensionBundlePath)"
                : "扩展回应了探测"
            finishProbe(with: .enabled, reason: reason)
            return
        }

        if let probeDeadline, Date() >= probeDeadline {
            finishProbe(with: .notDetected, reason: "探测超时，扩展没有回应")
            return
        }

        // 上一轮已经结束,到点就再探一次。
        if pingSentAt == nil, let nextProbeAt, Date() >= nextProbeAt {
            probeExtension()
        }
    }

    func refreshFolders() {
        folders = store.folders(repairingStaleBookmarks: true)
    }

    func openExtensionSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    private func finishProbe(with status: ExtensionStatus, reason: String) {
        // 这类问题（开关明明开着、App 却说没启用）只能靠现场日志复盘，把判定依据留下来。
        if extensionStatus != status {
            logger.info("扩展状态 -> \(String(describing: status), privacy: .public)：\(reason, privacy: .public)")
        }

        extensionStatus = status
        pingSentAt = nil
        probeDeadline = nil
        nextProbeAt = Date().addingTimeInterval(Self.recheckInterval)
    }

    /// 回应是不是来自当前这份 App 自带的那个 .appex。
    ///
    /// 两边都解一次符号链接再比：误判成「来自别的副本」会挂出一条并不存在的警告。
    private func isBundledExtension(atPath path: String) -> Bool {
        guard let plugInsURL = Bundle.main.builtInPlugInsURL else {
            return true
        }

        let expectedPrefix = plugInsURL.resolvingSymlinksInPath().path + "/"
        return URL(fileURLWithPath: path).resolvingSymlinksInPath().path.hasPrefix(expectedPrefix)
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

    /// 探测窗口内要及时读到扩展的回应，节流交给 view model 判断。
    private let statusTimer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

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
        .frame(width: 470, height: 640)
        .onAppear {
            model.probeExtension()
            model.refreshFolders()
        }
        .onReceive(statusTimer) { _ in
            model.pollExtensionStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // 用户刚从系统设置切回来是最该重新探测的时刻。
            model.probeExtension()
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
                Text(verbatim: "Lottie Converter")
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
        let isEnabled = model.extensionStatus == .enabled

        return StepSection(
            number: 1,
            title: "Enable the Finder extension",
            subtitle: "The context menu is controlled by the system extension switch. You only need to turn it on once.",
            accessory: {
                StatusBadge(tone: model.extensionStatus.badgeTone, text: model.extensionStatus.badgeText)
            },
            content: {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        Button(isEnabled ? "View in System Settings" : "Open System Settings to Enable") {
                            model.openExtensionSettings()
                        }
                        .controlSize(.large)
                        .prominentIf(!isEnabled)

                        Button("Check Again") {
                            model.probeExtension()
                        }
                        .controlSize(.large)
                        .buttonStyle(.bordered)
                    }

                    // showExtensionManagementInterface() 只能打开设置页面,定位不到具体哪一栏,
                    // 而这一栏的名字还随系统版本变过,所以把两种叫法都写出来。
                    hintRow(
                        "System Settings › General › Login Items & Extensions, then turn on Lottie Converter under “File Providers” (older versions of macOS call it “Finder Extensions”).",
                        icon: "gearshape"
                    )

                    if model.extensionStatus == .notDetected {
                        // 探测不到时把多副本也一并提一句：这时没有握手回应可供判断，
                        // 只能给建议，措辞是「如果有」而不是断言。
                        hintRow(
                            "If you already turned the switch on, click Check Again — the extension can take a few seconds to start. If this Mac has more than one copy of Lottie Converter, keep only the one in your Applications folder.",
                            icon: "clock"
                        )
                    }

                    if model.respondingExtensionIsForeign {
                        hintRow(
                            "The Finder extension that responded belongs to a different copy of Lottie Converter on this Mac. Keep only the copy in your Applications folder and delete the others, so the system switch applies to this one.",
                            icon: "exclamationmark.triangle"
                        )
                    }
                }
            }
        )
    }

    private func hintRow(_ text: LocalizedStringKey, icon: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: 12)
            Text(text)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 第二步：授权文件夹

    private var folderStep: some View {
        StepSection(
            number: 2,
            title: "Add the folders you want to use",
            subtitle: "The conversion menu only appears inside these folders and their subfolders.",
            accessory: {
                // 这一步的判断出自 App 自己的记录，可以直接下结论。
                StatusBadge(
                    tone: model.folders.isEmpty ? .warning : .positive,
                    text: model.folders.isEmpty ? "None" : "\(model.folders.count) added"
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
    /// 橙色留给「确定还没做」的步骤。探测不到扩展只能用灰色：
    /// 那是「没能确认」，用警示色会把它讲成一条错误。
    enum Tone {
        case positive
        case warning
        case neutral
    }

    let tone: Tone
    let text: LocalizedStringKey

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color(nsColor: .quaternaryLabelColor).opacity(0.4)))
    }

    private var dotColor: Color {
        switch tone {
        case .positive:
            Color.green
        case .warning:
            Color.orange
        case .neutral:
            Color(nsColor: .tertiaryLabelColor)
        }
    }
}

private extension ExtensionStatus {
    var badgeTone: StatusBadge.Tone {
        switch self {
        case .enabled:
            .positive
        case .checking, .notDetected:
            .neutral
        }
    }

    var badgeText: LocalizedStringKey {
        switch self {
        case .checking:
            "Checking…"
        case .enabled:
            "Enabled"
        case .notDetected:
            "Not detected"
        }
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
