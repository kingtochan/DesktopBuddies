import AppKit
import SwiftUI
import Combine

/// Root view of a buddy panel; re-renders only when *this* buddy changes.
public struct BuddyContainerView: View {
    @ObservedObject private var model: BuddyLiveModel

    public init(model: BuddyLiveModel) {
        self.model = model
    }

    public var body: some View {
        BuddyView(buddy: model.buddy)
    }
}

/// Manages the collection of BuddyPanel floating windows for each active buddy.
@MainActor
public final class WindowManager {
    public static let shared = WindowManager()

    private var panels: [UUID: BuddyPanel] = [:]
    private var cancellables = Set<AnyCancellable>()

    private init() {
        setupBindings()
    }

    public func start() {
        syncPanels()
    }

    private func setupBindings() {
        // Add / remove panels when the roster changes.
        BuddyManager.shared.$buddyIDs
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncPanels()
            }
            .store(in: &cancellables)

        // Follow physics/AI movement and size changes.
        BuddyManager.shared.onBuddyFrameChanged = { [weak self] buddy in
            guard let self, let panel = self.panels[buddy.id] else { return }
            // While dragging, the panel itself follows the mouse.
            guard buddy.state != .dragged else { return }
            let frame = NSRect(origin: CGPoint(x: buddy.x, y: buddy.y), size: buddy.windowSize)
            if panel.frame != frame {
                panel.setFrame(frame, display: false)
            }
        }

        BuddyManager.shared.onWindowLevelChanged = { [weak self] level in
            guard let self else { return }
            for panel in self.panels.values {
                panel.updateWindowLevel(level: level)
            }
        }
    }

    private func syncPanels() {
        let manager = BuddyManager.shared
        let currentIds = Set(manager.buddyIDs)

        for id in Set(panels.keys).subtracting(currentIds) {
            if let panel = panels.removeValue(forKey: id) {
                panel.orderOut(nil)
                panel.close()
            }
        }

        for buddy in manager.buddies where panels[buddy.id] == nil {
            guard let model = manager.liveModel(for: buddy.id) else { continue }
            let frame = NSRect(origin: CGPoint(x: buddy.x, y: buddy.y), size: buddy.windowSize)
            let panel = BuddyPanel(buddyId: buddy.id, initialFrame: frame)
            let hostingView = NSHostingView(rootView: BuddyContainerView(model: model))
            // The manager owns the panel frame; don't let SwiftUI resize the window.
            hostingView.sizingOptions = []
            panel.contentView = hostingView
            panel.orderFront(nil)
            panels[buddy.id] = panel
        }
    }
}
