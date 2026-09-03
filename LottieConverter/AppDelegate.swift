//
//  AppDelegate.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import Cocoa
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let appName = "Lottie Converter"

    /// NSApplication.delegate 是 weak 引用，这里用静态属性持有实例，避免被提前释放。
    private static let sharedDelegate = AppDelegate()

    private var setupWindow: NSWindow?
    private let taskRunner = ConversionTaskRunner()

    /// 被扩展唤起来跑转换时不显示任何界面，跑完就退出。
    private var isRunningHeadless = false

    /// 自己接管启动流程，不走 NSApplicationDelegate 提供的默认 main()。
    /// 那个默认实现最终调用 NSApplicationMain，而它依赖 MainMenu.xib 来连接 delegate；
    /// 本工程是纯代码、没有 xib，delegate 会一直是 nil，
    /// applicationDidFinishLaunching 之类的回调根本不会触发。
    static func main() {
        let application = NSApplication.shared
        application.delegate = sharedDelegate
        application.setActivationPolicy(.regular)
        application.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()

        // 常驻期间也要能接到扩展新投递的任务。
        taskRunner.startObserving { [weak self] in
            self?.terminateIfHeadless()
        }

        // 有待处理任务说明这次是被 Finder 扩展唤起的，
        // 此时不该弹设置窗口打扰用户，转换完就安静退出。
        if taskRunner.hasPendingTasks {
            isRunningHeadless = true
            NSApp.setActivationPolicy(.accessory)
            taskRunner.run { [weak self] in
                self?.terminateIfHeadless()
            }
            return
        }

        // 用户自己打开：宿主 App 只负责引导启用扩展、管理授权目录。
        // 设置完就可以关掉，右键菜单不依赖它继续运行。
        showSetupWindow()
    }

    private func terminateIfHeadless() {
        guard isRunningHeadless, setupWindow == nil else {
            return
        }

        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSetupWindow()
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    private func showSetupWindow() {
        // 用户主动要看界面，就不再是静默任务进程了，跑完任务也别退出。
        isRunningHeadless = false
        NSApp.setActivationPolicy(.regular)

        if let setupWindow {
            setupWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        // 用 contentViewController 承载，窗口会直接采用 SwiftUI 声明的尺寸。
        // 换成先建空窗口再赋 contentView 的写法，窗口会停在 0x0 而完全看不见。
        let window = NSWindow(contentViewController: NSHostingController(rootView: SetupView()))
        // 内容是固定尺寸布局，不提供缩放，避免放大后大片留白。
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = Self.appName
        window.isReleasedWhenClosed = false
        window.center()

        setupWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 纯代码启动的 App 不会自带菜单栏，这里补一个最小可用的，
    /// 至少让「关于」和 Cmd+Q / Cmd+W / Cmd+M 正常工作。
    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: String(localized: "About \(Self.appName)"),
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: String(localized: "Hide \(Self.appName)"),
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: String(localized: "Quit \(Self.appName)"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let windowMenu = NSMenu(title: String(localized: "Window"))
        windowMenu.addItem(
            withTitle: String(localized: "Close"),
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        windowMenu.addItem(
            withTitle: String(localized: "Minimize"),
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m"
        )

        let windowMenuItem = NSMenuItem()
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }
}
