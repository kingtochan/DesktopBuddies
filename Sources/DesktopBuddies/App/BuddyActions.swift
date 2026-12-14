import AppKit

/// User-facing actions shared by the menu bar, the buddy context menu and the manager window.
@MainActor
public enum BuddyActions {
    /// Lets the user pick a photo and applies it, reporting unreadable files.
    public static func choosePhoto(for id: UUID) {
        let manager = BuddyManager.shared
        guard let buddy = manager.buddy(id: id),
              let url = FaceStorage.shared.promptUserForPhoto(for: buddy.displayName) else { return }
        applyPhoto(url, to: id)
    }

    @discardableResult
    public static func applyPhoto(_ url: URL, to id: UUID) -> Bool {
        if BuddyManager.shared.setFacePhoto(id: id, imageURL: url) {
            return true
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Couldn't use that photo"
        alert.informativeText = "\"\(url.lastPathComponent)\" isn't an image Desktop Buddies can read. Try a PNG, JPEG or HEIC file."
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        return false
    }

    public static func rename(id: UUID) {
        let manager = BuddyManager.shared
        guard let buddy = manager.buddy(id: id) else { return }

        let alert = NSAlert()
        alert.messageText = "Rename \(buddy.displayName)"
        alert.informativeText = "Give your buddy a new name."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = buddy.name
        field.placeholderString = "Name"
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            manager.rename(id: id, to: field.stringValue)
        }
    }

    public static func confirmRemove(id: UUID) {
        let manager = BuddyManager.shared
        guard let buddy = manager.buddy(id: id), manager.buddies.count > 1 else { return }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Remove \(buddy.displayName)?"
        alert.informativeText = buddy.faceImagePath != nil
            ? "This buddy and their face photo will be deleted."
            : "This buddy will leave your desktop."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            manager.removeBuddy(id: id)
        }
    }
}
