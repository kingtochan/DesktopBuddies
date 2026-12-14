import SwiftUI
import AppKit

/// The drawn character: emote bubble, head, body and ground shadow, bottom-aligned
/// so the feet sit on the bottom edge of the canvas.
public struct BuddyFigureView: View {
    public let buddy: Buddy
    public var showsEmote: Bool = true

    public init(buddy: Buddy, showsEmote: Bool = true) {
        self.buddy = buddy
        self.showsEmote = showsEmote
    }

    private var isAirborne: Bool {
        buddy.state == .dragged || buddy.state == .falling || buddy.state == .pushed
    }

    public var body: some View {
        VStack(spacing: 0) {
            if showsEmote {
                // Emote bubble (not flipped)
                EmoteOverlayView(emote: buddy.emote, state: buddy.state)
                    .frame(height: 32)
            }

            // Character body and head (flipped based on direction)
            VStack(spacing: -6) {
                FaceView(buddy: buddy, faceSize: 56)
                    .zIndex(2)
                BuddyBodyView(buddy: buddy)
                    .zIndex(1)
            }
            .scaleEffect(x: buddy.direction.isRight ? 1.0 : -1.0, y: 1.0)

            // Soft ground contact shadow; keeps its space when hidden so nothing jumps.
            Ellipse()
                .fill(Color.black.opacity(0.18))
                .frame(width: 44, height: 8)
                .blur(radius: 1.5)
                .opacity(isAirborne ? 0 : 1)
                .frame(height: 10, alignment: .top)
        }
    }
}

/// Top-level view for a desktop buddy inside its individual transparent window.
public struct BuddyView: View {
    public let buddy: Buddy
    @ObservedObject private var manager = BuddyManager.shared

    public init(buddy: Buddy) {
        self.buddy = buddy
    }

    public var body: some View {
        let window = buddy.windowSize
        BuddyFigureView(buddy: buddy)
            .frame(width: Buddy.canvasSize.width, height: Buddy.canvasSize.height, alignment: .bottom)
            // Scale from the feet so a bigger buddy grows upward instead of sinking below the floor.
            .scaleEffect(CGFloat(buddy.scale), anchor: .bottom)
            .frame(width: window.width, height: window.height, alignment: .bottom)
            .contentShape(Rectangle())
            .help(buddy.displayName)
            .contextMenu {
                buddyContextMenu
            }
    }

    // MARK: - Context Menu

    @ViewBuilder
    private var buddyContextMenu: some View {
        Text("\(buddy.displayName) · \(buddy.state.displayName)")

        Divider()

        Button {
            manager.pokeBuddy(id: buddy.id)
        } label: {
            Label(buddy.state == .sleeping ? "Wake Up!" : "Poke", systemImage: "hand.point.up.left.fill")
        }

        Button {
            manager.giveBigPush(id: buddy.id, rightward: buddy.direction.isRight)
        } label: {
            Label("Big Push", systemImage: "wind")
        }

        Button {
            manager.cheer(id: buddy.id)
        } label: {
            Label("Dance & Cheer", systemImage: "sparkles")
        }

        Button {
            manager.toggleSleep(id: buddy.id)
        } label: {
            Label(buddy.state == .sleeping ? "Wake Up" : "Take a Nap",
                  systemImage: buddy.state == .sleeping ? "sun.max" : "moon.zzz")
        }

        Divider()

        Button {
            BuddyActions.choosePhoto(for: buddy.id)
        } label: {
            Label(buddy.faceImagePath == nil ? "Upload Face Photo…" : "Change Face Photo…",
                  systemImage: "photo.badge.plus")
        }

        if buddy.faceImagePath != nil {
            Button {
                manager.removeFacePhoto(id: buddy.id)
            } label: {
                Label("Use Cartoon Face", systemImage: "face.smiling")
            }
        } else {
            Button {
                manager.cycleCartoonFace(id: buddy.id)
            } label: {
                Label("Next Cartoon Face", systemImage: "arrow.triangle.2.circlepath")
            }
        }

        Button {
            BuddyActions.rename(id: buddy.id)
        } label: {
            Label("Rename…", systemImage: "pencil")
        }

        Picker(selection: Binding(
            get: { buddy.bodyColorHex.uppercased() },
            set: { manager.setBodyColor(id: buddy.id, hex: $0) }
        )) {
            ForEach(BuddyPalette.colors) { color in
                Text("\(color.emoji)  \(color.name)").tag(color.hex)
            }
        } label: {
            Label("Shirt Color", systemImage: "tshirt")
        }

        Picker(selection: Binding(
            get: { buddy.scale },
            set: { manager.setScale(id: buddy.id, scale: $0) }
        )) {
            ForEach(BuddyPalette.sizes, id: \.scale) { size in
                Text(size.label).tag(size.scale)
            }
        } label: {
            Label("Size", systemImage: "arrow.up.left.and.arrow.down.right")
        }

        Picker(selection: $manager.windowLevel) {
            ForEach(BuddyWindowLevel.allCases, id: \.self) { level in
                Text(level.rawValue).tag(level)
            }
        } label: {
            Label("Display Layer", systemImage: "square.3.layers.3d")
        }

        Divider()

        Button {
            manager.addBuddy()
        } label: {
            Label("Add Another Buddy", systemImage: "person.badge.plus")
        }

        Button {
            StatusItemManager.shared.openSettings()
        } label: {
            Label("Buddy Manager…", systemImage: "slider.horizontal.3")
        }

        if manager.buddies.count > 1 {
            Button(role: .destructive) {
                BuddyActions.confirmRemove(id: buddy.id)
            } label: {
                Label("Remove \(buddy.displayName)…", systemImage: "trash")
            }
        }
    }
}
