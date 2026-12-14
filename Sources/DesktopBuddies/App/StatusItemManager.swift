import AppKit
import SwiftUI

/// Manages the macOS Menu Bar Status Item (Tray Icon) and its menu actions.
@MainActor
public final class StatusItemManager: NSObject, NSMenuDelegate {
    public static let shared = StatusItemManager()

    private var statusItem: NSStatusItem?
    private var settingsWindowController: NSWindowController?

    private override init() {
        super.init()
    }

    public func setup() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            if let img = NSImage(systemSymbolName: "figure.walk.motion", accessibilityDescription: "Desktop Buddies") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "🚶"
            }
            button.toolTip = "Desktop Buddies"
        }

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
    }

    // Dynamically rebuild the menu each time it opens
    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let manager = BuddyManager.shared

        let count = manager.buddies.count
        let header = NSMenuItem(title: "Desktop Buddies — \(count) \(count == 1 ? "buddy" : "buddies")", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        menu.addItem(item("Add New Buddy", symbol: "person.badge.plus", action: #selector(handleAddBuddy), key: "n"))

        // One submenu per buddy for photo, name and actions.
        for buddy in manager.buddies {
            let buddyItem = NSMenuItem(title: buddy.displayName, action: nil, keyEquivalent: "")
            buddyItem.image = symbol(buddy.faceImagePath != nil ? "person.crop.circle.fill" : "person.crop.circle")
            buddyItem.submenu = submenu(for: buddy, canRemove: count > 1)
            menu.addItem(buddyItem)
        }

        menu.addItem(item("Buddy Manager…", symbol: "slider.horizontal.3", action: #selector(handleOpenSettings), key: ","))
        menu.addItem(.separator())

        // Display Layer Submenu
        let layerSubmenu = NSMenu()
        for level in BuddyWindowLevel.allCases {
            let levelItem = item(level.rawValue, action: #selector(handleSetLevel(_:)))
            levelItem.representedObject = level.rawValue
            levelItem.state = manager.windowLevel == level ? .on : .off
            layerSubmenu.addItem(levelItem)
        }
        let layerParent = NSMenuItem(title: "Display Layer", action: nil, keyEquivalent: "")
        layerParent.image = symbol("square.3.layers.3d")
        layerParent.submenu = layerSubmenu
        menu.addItem(layerParent)

        let soundItem = item("Sound Effects", symbol: "speaker.wave.2", action: #selector(handleToggleSound))
        soundItem.state = SoundManager.shared.isMuted ? .off : .on
        menu.addItem(soundItem)

        menu.addItem(.separator())
        menu.addItem(item("Wake All", symbol: "sun.max", action: #selector(handleWakeAll)))
        menu.addItem(item("Put All to Sleep", symbol: "moon.zzz", action: #selector(handleSleepAll)))
        menu.addItem(item("Line Up at Bottom", symbol: "person.3", action: #selector(handleResetPositions), key: "r"))
        menu.addItem(.separator())
        menu.addItem(item("Quit Desktop Buddies", action: #selector(handleQuit), key: "q"))
    }

    private func submenu(for buddy: Buddy, canRemove: Bool) -> NSMenu {
        let sub = NSMenu()
        let status = NSMenuItem(title: buddy.state.displayName, action: nil, keyEquivalent: "")
        status.isEnabled = false
        sub.addItem(status)
        sub.addItem(.separator())

        func add(_ title: String, _ symbolName: String, _ action: Selector) {
            let entry = item(title, symbol: symbolName, action: action)
            entry.representedObject = buddy.id
            sub.addItem(entry)
        }

        add(buddy.faceImagePath == nil ? "Upload Face Photo…" : "Change Face Photo…", "photo.badge.plus", #selector(handleChoosePhoto(_:)))
        if buddy.faceImagePath != nil {
            add("Use Cartoon Face", "face.smiling", #selector(handleRemovePhoto(_:)))
        } else {
            add("Next Cartoon Face", "arrow.triangle.2.circlepath", #selector(handleNextFace(_:)))
        }
        add("Rename…", "pencil", #selector(handleRename(_:)))
        sub.addItem(.separator())
        add("Dance & Cheer", "sparkles", #selector(handleCheer(_:)))
        add(buddy.state == .sleeping ? "Wake Up" : "Take a Nap",
            buddy.state == .sleeping ? "sun.max" : "moon.zzz",
            #selector(handleToggleSleep(_:)))
        if canRemove {
            sub.addItem(.separator())
            add("Remove…", "trash", #selector(handleRemove(_:)))
        }
        return sub
    }

    private func item(_ title: String, symbol symbolName: String? = nil, action: Selector, key: String = "") -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = self
        if let symbolName { entry.image = symbol(symbolName) }
        return entry
    }

    private func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    private func buddyId(from sender: NSMenuItem) -> UUID? {
        sender.representedObject as? UUID
    }

    // MARK: - Settings Window

    public func openSettings() {
        if let window = settingsWindowController?.window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hostingController = NSHostingController(rootView: SettingsWindow())
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Buddy Manager"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        // Programmatic NSWindows default to release-on-close, which over-releases
        // under ARC when the controller still holds the window and it is reopened.
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 620, height: 700))
        window.center()
        window.setFrameAutosaveName("DesktopBuddiesSettingsWindow")

        let controller = NSWindowController(window: window)
        self.settingsWindowController = controller
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Actions

    @objc private func handleAddBuddy() { BuddyManager.shared.addBuddy() }
    @objc private func handleOpenSettings() { openSettings() }

    @objc private func handleChoosePhoto(_ sender: NSMenuItem) {
        guard let id = buddyId(from: sender) else { return }
        BuddyActions.choosePhoto(for: id)
    }

    @objc private func handleRemovePhoto(_ sender: NSMenuItem) {
        guard let id = buddyId(from: sender) else { return }
        BuddyManager.shared.removeFacePhoto(id: id)
    }

    @objc private func handleNextFace(_ sender: NSMenuItem) {
        guard let id = buddyId(from: sender) else { return }
        BuddyManager.shared.cycleCartoonFace(id: id)
    }

    @objc private func handleRename(_ sender: NSMenuItem) {
        guard let id = buddyId(from: sender) else { return }
        BuddyActions.rename(id: id)
    }

    @objc private func handleCheer(_ sender: NSMenuItem) {
        guard let id = buddyId(from: sender) else { return }
        BuddyManager.shared.cheer(id: id)
    }

    @objc private func handleToggleSleep(_ sender: NSMenuItem) {
        guard let id = buddyId(from: sender) else { return }
        BuddyManager.shared.toggleSleep(id: id)
    }

    @objc private func handleRemove(_ sender: NSMenuItem) {
        guard let id = buddyId(from: sender) else { return }
        BuddyActions.confirmRemove(id: id)
    }

    @objc private func handleSetLevel(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let level = BuddyWindowLevel(rawValue: raw) else { return }
        BuddyManager.shared.windowLevel = level
    }

    @objc private func handleToggleSound() { SoundManager.shared.isMuted.toggle() }
    @objc private func handleWakeAll() { BuddyManager.shared.setAllSleep(false) }
    @objc private func handleSleepAll() { BuddyManager.shared.setAllSleep(true) }
    @objc private func handleResetPositions() { BuddyManager.shared.resetAllPositions() }
    @objc private func handleQuit() { NSApplication.shared.terminate(nil) }
}
