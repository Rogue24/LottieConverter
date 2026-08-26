//
//  ConversionTaskQueue.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import Foundation
import OSLog

struct ConversionTask: Codable, Identifiable {
    let id: UUID
    let paths: [String]

    var urls: [URL] {
        paths.map { URL(fileURLWithPath: $0) }
    }
}

/// 扩展进程与宿主 App 之间的转换任务队列，落在 App Group 容器里。
///
/// 为什么需要它：沙盒不给 Finder 扩展进程任何用户文件的读写权
/// （user-selected 不覆盖 Finder 的右键选择，宿主的 app-scoped bookmark 也无法跨进程解析），
/// 所以扩展只能负责显示菜单，真正的读写必须由持有 bookmark 的宿主 App 执行。
final class ConversionTaskQueue {
    static let shared = ConversionTaskQueue()

    private static let fileName = "PendingConversions.plist"

    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieConverter",
        category: "ConversionTaskQueue"
    )
    private let lock = NSLock()
    private let observer = AppGroupDirectoryObserver(label: "ConversionTaskQueue")

    private var storeURL: URL? {
        AppGroup.containerURL?.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    // MARK: - 扩展侧

    /// 把一批待转换的项目排进队列。
    func enqueue(paths: [String]) {
        guard !paths.isEmpty else {
            return
        }

        lock.lock()
        defer { lock.unlock() }

        var tasks = loadTasksUnlocked()
        tasks.append(ConversionTask(id: UUID(), paths: paths))
        saveTasksUnlocked(tasks)
    }

    // MARK: - 宿主侧

    var hasPendingTasks: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !loadTasksUnlocked().isEmpty
    }

    /// 取出全部任务并清空队列。取走即消费，失败的任务不会自动重排。
    func dequeueAll() -> [ConversionTask] {
        lock.lock()
        defer { lock.unlock() }

        let tasks = loadTasksUnlocked()
        guard !tasks.isEmpty else {
            return []
        }

        saveTasksUnlocked([])
        return tasks
    }

    func startObservingChanges(_ handler: @escaping () -> Void) {
        observer.start(handler)
    }

    // MARK: - 私有

    private func loadTasksUnlocked() -> [ConversionTask] {
        guard let storeURL, let data = try? Data(contentsOf: storeURL) else {
            return []
        }

        do {
            return try PropertyListDecoder().decode([ConversionTask].self, from: data)
        } catch {
            logger.error("任务队列解码失败: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    private func saveTasksUnlocked(_ tasks: [ConversionTask]) {
        guard let storeURL, let containerURL = AppGroup.containerURL else {
            logger.error("App Group 容器不可用，任务队列无法保存")
            return
        }

        do {
            try FileManager.default.createDirectory(at: containerURL, withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .xml
            try encoder.encode(tasks).write(to: storeURL, options: .atomic)
        } catch {
            logger.error("任务队列保存失败: \(error.localizedDescription, privacy: .public)")
        }
    }
}
