//
//  AppDelegate.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import Cocoa
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var viewModel: AuthorizedFoldersViewModel?
    private var window: NSWindow?

    @MainActor
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        configureMainMenu()
        showMainWindow()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    @MainActor
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }

        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    @objc
    @MainActor
    private func showMainWindowAction(_ sender: Any?) {
        showMainWindow()
    }

    @MainActor
    private func showMainWindow() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let viewModel = viewModel ?? AuthorizedFoldersViewModel()
        self.viewModel = viewModel

        let hostingController = NSHostingController(rootView: MainView(viewModel: viewModel))
        let window = NSWindow(contentViewController: hostingController)
        window.title = "LottieConverter"
        window.setContentSize(NSSize(width: 780, height: 560))
        window.minSize = NSSize(width: 720, height: 520)
        window.center()
        window.setFrameAutosaveName("MainWindow")
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)

        self.window = window
    }

    @MainActor
    private func configureMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu(title: "LottieConverter")
        appMenuItem.submenu = appMenu

        let aboutItem = NSMenuItem(
            title: "关于 LottieConverter",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        aboutItem.target = NSApp
        appMenu.addItem(aboutItem)

        appMenu.addItem(.separator())

        let showWindowItem = NSMenuItem(
            title: "显示主窗口",
            action: #selector(showMainWindowAction(_:)),
            keyEquivalent: "0"
        )
        showWindowItem.target = self
        appMenu.addItem(showWindowItem)

        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出 LottieConverter",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = NSApp
        appMenu.addItem(quitItem)

        NSApp.mainMenu = mainMenu
    }
}
