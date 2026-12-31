import AppKit
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private let settings = Settings()
    private lazy var store = Store(settings: settings)
    private lazy var statusItem = StatusItemController(store: store, settings: settings) { [weak self] in
        self?.showSettings()
    }
    private lazy var settingsWindow = makeSettingsWindow()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        UNUserNotificationCenter.current().delegate = self
        _ = statusItem
        store.start()

        if CommandLine.arguments.contains("--open-at-login") {
            do { try LoginItem.set(true) } catch {
                NSLog("AI Quota Meter: cannot open at login: \(error.localizedDescription)")
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        statusItem.openMenu()
        return false
    }

    private func showSettings() {
        if !settingsWindow.isVisible { settingsWindow.center() }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow.makeKeyAndOrderFront(nil)
    }

    private func makeSettingsWindow() -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(tab("Accounts", "person.2", AccountsPane(settings: settings, store: store)))
        tabs.addTabViewItem(tab("Display", "menubar.rectangle", DisplayPane(settings: settings)))
        tabs.addTabViewItem(tab("General", "gearshape", GeneralPane(settings: settings)))

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        return window
    }

    private func tab(_ title: String, _ symbol: String, _ pane: some View) -> NSTabViewItem {
        let controller = NSHostingController(rootView: pane.frame(width: 520, height: 520))
        controller.title = title
        let item = NSTabViewItem(viewController: controller)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        .banner
    }

    private func makeMainMenu() -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: "Quit AI Quota Meter", action: #selector(NSApplication.terminate), keyEquivalent: "q")

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")

        let main = NSMenu()
        for submenu in [app, edit, window] {
            let item = NSMenuItem()
            item.submenu = submenu
            main.addItem(item)
        }
        return main
    }
}
