//
//  AppGroupDirectoryObserver.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import Foundation
import OSLog

/// 监听 App Group 容器目录的写入事件，让宿主 App 与扩展能感知对方的改动。
///
/// 监听目录而不是具体文件：容器里的 plist 都用原子写入（先写临时文件再 rename），
/// 直接监听文件的 vnode 会在第一次替换后就失效。
final class AppGroupDirectoryObserver {
    private let logger: Logger
    private let queue: DispatchQueue

    private var source: DispatchSourceFileSystemObject?
    private var debounceItem: DispatchWorkItem?

    init(label: String) {
        logger = Logger(
            subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieConverter",
            category: label
        )
        queue = DispatchQueue(label: "com.zhoujianping.LottieConverter.\(label)")
    }

    func start(_ handler: @escaping () -> Void) {
        guard source == nil, let containerURL = AppGroup.containerURL else {
            return
        }

        // 容器目录首次访问时才会被系统创建,这里兜一下,否则 open 会失败。
        try? FileManager.default.createDirectory(at: containerURL, withIntermediateDirectories: true)

        let descriptor = open(containerURL.path, O_EVTONLY)
        guard descriptor >= 0 else {
            logger.error("无法监听 App Group 容器目录: \(containerURL.path, privacy: .public)")
            return
        }

        let newSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename, .delete],
            queue: queue
        )

        newSource.setEventHandler { [weak self] in
            // 原子写入会连续触发多次事件,做一次短去抖,避免重复处理。
            guard let self else { return }
            self.debounceItem?.cancel()
            let item = DispatchWorkItem(block: handler)
            self.debounceItem = item
            self.queue.asyncAfter(deadline: .now() + 0.2, execute: item)
        }

        newSource.setCancelHandler {
            close(descriptor)
        }

        newSource.resume()
        source = newSource
    }
}
