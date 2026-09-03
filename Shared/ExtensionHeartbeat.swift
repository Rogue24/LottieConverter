//
//  ExtensionHeartbeat.swift
//  LottieConverter
//
//  Created by aa on 2026/09/03.
//

import Foundation
import OSLog

/// 宿主 App 与 Finder 扩展之间的活性探测：宿主写 Ping，扩展回写 Pong。
///
/// 为什么不能只信 `FIFinderSyncController.isExtensionEnabled`：
/// pluginkit 按「.appex 路径 + UUID」逐条记录启用状态。同一个 App 在系统里存在多份副本时
/// （旧版本没删干净是最常见的情况），系统开关可能作用在另一条记录上，
/// 而当前进程只查得到自己那条，于是开关明明已经打开，这个 API 仍然返回 false。
/// App 不在 /Applications、刚装完 LaunchServices 还没刷新，同样会得到 false。
///
/// App Group 容器按 group identifier 共享，和 .app 装在哪无关，
/// 所以直接问扩展进程「你在吗」比问系统「开关开了吗」可靠得多，
/// 而且它检测的正是「右键菜单能不能用」这个真实条件。
enum ExtensionHeartbeat {
    /// 扩展对 Ping 的回应。
    struct Pong: Codable {
        /// 回应的时间。宿主靠它判断读到的是本轮回应还是上一轮的残留。
        let respondedAt: Date
        /// 回应者所在的 .appex 路径，用来识别系统启用的是不是当前这份副本。
        let extensionBundlePath: String
        let extensionVersion: String
    }

    private struct Ping: Codable {
        let sentAt: Date
    }

    private static let pingFileName = "ExtensionPing.plist"
    private static let pongFileName = "ExtensionPong.plist"

    /// 两个进程各自取的 Date 可能有毫秒级偏差，比对时留一点余量。
    private static let clockTolerance: TimeInterval = 1

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieConverter",
        category: "ExtensionHeartbeat"
    )

    // MARK: - 宿主侧

    /// 发起一轮探测，返回本轮 Ping 的时间，用来比对随后读到的 Pong 是否够新。
    static func sendPing() -> Date {
        let sentAt = Date()
        write(Ping(sentAt: sentAt), to: pingFileName)
        return sentAt
    }

    /// 读取扩展的回应，只认写在 `pingSentAt` 之后的那一份。
    /// 扩展进程在启用期间常驻，所以晚于本轮 Ping 的回应一定来自活着的扩展。
    static func readPong(newerThan pingSentAt: Date) -> Pong? {
        guard let pong: Pong = read(from: pongFileName) else {
            return nil
        }

        return pong.respondedAt >= pingSentAt.addingTimeInterval(-clockTolerance) ? pong : nil
    }

    // MARK: - 私有

    private static func fileURL(for fileName: String) -> URL? {
        AppGroup.containerURL?.appendingPathComponent(fileName, isDirectory: false)
    }

    private static func read<Value: Decodable>(from fileName: String) -> Value? {
        guard let fileURL = fileURL(for: fileName), let data = try? Data(contentsOf: fileURL) else {
            return nil
        }

        do {
            return try PropertyListDecoder().decode(Value.self, from: data)
        } catch {
            logger.error("\(fileName, privacy: .public) 解码失败: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func write<Value: Encodable>(_ value: Value, to fileName: String) {
        guard let fileURL = fileURL(for: fileName), let containerURL = AppGroup.containerURL else {
            logger.error("App Group 容器不可用，\(fileName, privacy: .public) 无法写入")
            return
        }

        do {
            try FileManager.default.createDirectory(at: containerURL, withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .xml
            try encoder.encode(value).write(to: fileURL, options: .atomic)
        } catch {
            logger.error("\(fileName, privacy: .public) 写入失败: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - 扩展侧

    /// 扩展侧的应答器。
    ///
    /// 记住「上次回应过哪一次 Ping」是必须的：回写 Pong 本身也会触发容器目录监听，
    /// 不做这层过滤就会自己触发自己，陷入死循环。
    final class Responder {
        private var lastRespondedPingDate: Date?

        /// 有比上次更新的 Ping 就回一份 Pong，否则什么都不做。
        func respondIfPinged() {
            guard let ping: Ping = ExtensionHeartbeat.read(from: pingFileName) else {
                return
            }

            if let lastRespondedPingDate, ping.sentAt <= lastRespondedPingDate {
                return
            }

            lastRespondedPingDate = ping.sentAt

            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            let pong = Pong(
                respondedAt: Date(),
                extensionBundlePath: Bundle.main.bundleURL.standardizedFileURL.path,
                extensionVersion: version ?? ""
            )
            ExtensionHeartbeat.write(pong, to: pongFileName)
        }
    }
}
