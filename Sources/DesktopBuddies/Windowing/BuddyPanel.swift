import AppKit
import SwiftUI

/// Custom borderless, transparent floating NSPanel for an individual desktop buddy.
public final class BuddyPanel: NSPanel {
    public let buddyId: UUID
    private var initialMouseLocation: CGPoint = .zero
    private var initialWindowOrigin: CGPoint = .zero
    private var isCurrentlyDragging: Bool = false
    private var lastDragPoint: CGPoint = .zero
    private var lastDragTime: TimeInterval = 0
    /// Smoothed mouse velocity in points per simulation tick (1/60 s).
    private var dragVelocity: CGPoint = .zero
    private var mouseDownTime: TimeInterval = 0
    /// Single clicks wait briefly so a double click doesn't also poke.
    private var pendingPoke: Task<Void, Never>?

    public init(buddyId: UUID, initialFrame: NSRect) {
        self.buddyId = buddyId

        super.init(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.isMovableByWindowBackground = false
        self.becomesKeyOnlyIfNeeded = true
        self.isReleasedWhenClosed = false
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        updateWindowLevel(level: BuddyManager.shared.windowLevel)
    }

    public override var canBecomeKey: Bool {
        return false
    }

    public override var canBecomeMain: Bool {
        return false
    }

    public func updateWindowLevel(level: BuddyWindowLevel) {
        switch level {
        case .floating:
            self.level = .floating
        case .desktop:
            // Sits directly on desktop wallpaper, behind normal application windows
            self.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        }
    }

    // MARK: - Master Event Routing

    public override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            let now = ProcessInfo.processInfo.systemUptime
            initialMouseLocation = NSEvent.mouseLocation
            initialWindowOrigin = self.frame.origin
            lastDragPoint = initialMouseLocation
            lastDragTime = now
            dragVelocity = .zero
            mouseDownTime = now
            isCurrentlyDragging = false
            if event.clickCount >= 2 {
                cancelPendingPoke()
            }
            super.sendEvent(event)

        case .leftMouseDragged:
            let currentLocation = NSEvent.mouseLocation
            let dx = currentLocation.x - initialMouseLocation.x
            let dy = currentLocation.y - initialMouseLocation.y

            if hypot(dx, dy) > 4.0 && !isCurrentlyDragging {
                isCurrentlyDragging = true
                cancelPendingPoke()
                BuddyManager.shared.startDragging(id: buddyId)
            }

            if isCurrentlyDragging {
                let newOrigin = CGPoint(
                    x: initialWindowOrigin.x + dx,
                    y: initialWindowOrigin.y + dy
                )
                self.setFrameOrigin(newOrigin)

                // Track a smoothed, time-based velocity for the throw.
                let now = ProcessInfo.processInfo.systemUptime
                let elapsedTicks = max(now - lastDragTime, 1.0 / 240.0) * 60.0
                let instant = CGPoint(
                    x: (currentLocation.x - lastDragPoint.x) / elapsedTicks,
                    y: (currentLocation.y - lastDragPoint.y) / elapsedTicks
                )
                dragVelocity = CGPoint(
                    x: dragVelocity.x * 0.4 + instant.x * 0.6,
                    y: dragVelocity.y * 0.4 + instant.y * 0.6
                )
                lastDragPoint = currentLocation
                lastDragTime = now

                BuddyManager.shared.updateDragPosition(id: buddyId, newX: newOrigin.x, newY: newOrigin.y)
                return
            }
            super.sendEvent(event)

        case .leftMouseUp:
            let now = ProcessInfo.processInfo.systemUptime

            if isCurrentlyDragging {
                isCurrentlyDragging = false
                // If the mouse rested before release, just drop instead of flinging.
                let rested = now - lastDragTime > 0.08
                BuddyManager.shared.endDragging(id: buddyId, throwVelocity: rested ? .zero : dragVelocity)
                return
            }

            if now - mouseDownTime < 0.4 {
                if event.clickCount >= 2 {
                    cancelPendingPoke()
                    BuddyManager.shared.cheer(id: buddyId)
                } else if event.clickCount == 1 {
                    schedulePoke()
                }
            }
            super.sendEvent(event)

        default:
            super.sendEvent(event)
        }
    }

    private func schedulePoke() {
        cancelPendingPoke()
        let id = buddyId
        let delay = min(NSEvent.doubleClickInterval, 0.3)
        pendingPoke = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            BuddyManager.shared.pokeBuddy(id: id)
        }
    }

    private func cancelPendingPoke() {
        pendingPoke?.cancel()
        pendingPoke = nil
    }
}
