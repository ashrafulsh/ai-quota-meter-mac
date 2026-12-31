import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let store: Store
    private let settings: Settings
    private let openSettings: () -> Void
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let accountsEnd = NSMenuItem.separator()
    private var isOpen = false
    private var subscription: AnyCancellable?

    init(store: Store, settings: Settings, openSettings: @escaping () -> Void) {
        self.store = store
        self.settings = settings
        self.openSettings = openSettings
        super.init()

        item.autosaveName = "AIQuotaMeter"
        item.menu = menu
        menu.delegate = self
        menu.autoenablesItems = false
        menu.addItem(accountsEnd)
        addAction("Refresh Now", #selector(refreshNow), key: "r")
        addAction("Settings…", #selector(showSettings), key: ",")
        menu.addItem(.separator())
        addAction("Quit AI Quota Meter", #selector(quit), key: "q")

        updateButton()
        subscription = Publishers.Merge(store.objectWillChange, settings.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.update() } }
    }

    func openMenu() {
        item.button?.performClick(nil)
    }

    func menuWillOpen(_ menu: NSMenu) {
        isOpen = true
        updateMenu()
    }

    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
    }

    private func addAction(_ title: String, _ action: Selector, key: String) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    private func update() {
        updateButton()
        if isOpen { updateMenu() }
    }

    private func updateButton() {
        let status = StatusImage(entries: store.entries, settings: settings)
        item.button?.image = status.image
        item.button?.setAccessibilityLabel(status.summary)
    }

    private func updateMenu() {
        while menu.item(at: 0) !== accountsEnd {
            menu.removeItem(at: 0)
        }

        var items: [NSMenuItem] = []
        for entry in store.entries ?? [] {
            if !items.isEmpty { items.append(.separator()) }
            items.append(cardItem(entry))
        }
        if items.isEmpty {
            let title = store.accounts == nil ? "Looking for accounts…" : "No accounts found. Add a folder in Settings."
            let message = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            message.isEnabled = false
            items = [message]
        }
        for (index, item) in items.enumerated() {
            menu.insertItem(item, at: index)
        }
    }

    private func cardItem(_ entry: Entry) -> NSMenuItem {
        let card = AccountCard(entry: entry, resetFormat: settings.resetFormat, level: settings.level)
        let view = NSHostingView(rootView: card)
        view.frame.size = view.fittingSize
        let item = NSMenuItem()
        item.view = view
        return item
    }

    @objc private func refreshNow() { store.refresh(force: true) }
    @objc private func showSettings() { openSettings() }
    @objc private func quit() { NSApp.terminate(nil) }
}
