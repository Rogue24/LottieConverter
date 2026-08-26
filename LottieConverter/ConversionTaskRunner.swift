//
//  ConversionTaskRunner.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import AppKit
import Foundation
import OSLog

/// 执行扩展投递过来的转换任务。
/// 宿主 App 是唯一能解析自己那份 app-scoped bookmark 的进程，
/// 所以读源文件、往父目录写输出都只能在这里做。
@MainActor
final class ConversionTaskRunner {
    private let queue = ConversionTaskQueue.shared
    private let store = AuthorizedFolderStore.shared
    private let converter = LottieConverterService()
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieConverter",
        category: "ConversionTaskRunner"
    )

    private var isRunning = false

    var hasPendingTasks: Bool {
        queue.hasPendingTasks
    }

    /// 宿主 App 常驻时也能接到新任务，不必每次都重新启动进程。
    func startObserving(_ onFinish: @escaping () -> Void) {
        queue.startObservingChanges { [weak self] in
            Task { @MainActor in
                guard let self, self.queue.hasPendingTasks else { return }
                self.run(completion: onFinish)
            }
        }
    }

    func run(completion: @escaping () -> Void) {
        guard !isRunning else {
            return
        }

        let tasks = queue.dequeueAll()
        guard !tasks.isEmpty else {
            completion()
            return
        }

        isRunning = true

        let items = tasks.flatMap(\.urls)
        let folders = store.folders(repairingStaleBookmarks: false)
        // 整个转换过程都要持住授权目录的访问权，Task 结束前不能释放。
        let access = SecurityScopedFolderAccess(urls: folders.map(\.url))
        let converter = self.converter
        let logger = self.logger

        Task.detached(priority: .userInitiated) { [access] in
            let report = converter.convertBatch(items: items)
            _ = access

            for failure in report.failures {
                logger.error("转换失败: \(failure.sourceURL.path, privacy: .public) - \(failure.error.localizedDescription, privacy: .public)")
            }

            let outputURLs = report.successes.map(\.outputURL)
            let skippedCount = items.count - report.successes.count - report.failures.count

            await MainActor.run { [weak self] in
                self?.finish(
                    outputURLs: outputURLs,
                    failures: report.failures,
                    skippedCount: skippedCount,
                    completion: completion
                )
            }
        }
    }

    private func finish(
        outputURLs: [URL],
        failures: [LottieConversionFailure],
        skippedCount: Int,
        completion: @escaping () -> Void
    ) {
        isRunning = false

        if !outputURLs.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(outputURLs)
        }

        // 全部成功就不打扰用户，让 Finder 里选中的结果自己说明一切。
        guard !failures.isEmpty || (outputURLs.isEmpty && skippedCount > 0) else {
            completion()
            return
        }

        presentFailureAlert(failures: failures, skippedCount: skippedCount)
        completion()
    }

    private func presentFailureAlert(failures: [LottieConversionFailure], skippedCount: Int) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Conversion Failed")

        var lines: [String] = []
        for failure in failures.prefix(5) {
            lines.append("• \(failure.sourceURL.lastPathComponent) — \(failure.error.localizedDescription)")
        }
        if failures.count > 5 {
            lines.append(String(localized: "…and \(failures.count - 5) more"))
        }
        if skippedCount > 0 {
            lines.append(String(localized: "\(skippedCount) item(s) were skipped because they are not convertible."))
        }

        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: String(localized: "OK"))

        // 静默模式下 App 不在 Dock 里，弹窗前先激活，否则用户看不到它。
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
