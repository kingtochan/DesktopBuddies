import SwiftUI
import AppKit

/// Buddy Manager window: global settings plus a card per buddy to customise face, name, outfit and size.
public struct SettingsWindow: View {
    // Observes only roster/config changes — not the 60 Hz simulation.
    @ObservedObject private var manager = BuddyManager.shared
    @State private var soundEnabled: Bool = !SoundManager.shared.isMuted

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("General")
                    generalCard

                    HStack(alignment: .firstTextBaseline) {
                        sectionTitle("Your Buddies")
                        Text("\(manager.buddies.count)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                        Spacer()
                    }
                    .padding(.top, 8)

                    ForEach(manager.buddies) { buddy in
                        if let model = manager.liveModel(for: buddy.id) {
                            BuddyCard(
                                buddy: buddy,
                                live: model,
                                canRemove: manager.buddies.count > 1
                            )
                        }
                    }
                }
                .padding(20)
            }
            Divider()
            footerBar
        }
        .frame(minWidth: 580, idealWidth: 620, minHeight: 520, idealHeight: 700)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.headline)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(
                        colors: [Color(hex: "#60A5FA"), Color(hex: "#3B82F6")],
                        startPoint: .top, endPoint: .bottom
                    ))
                Image(systemName: "figure.walk.motion")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text("Desktop Buddies")
                    .font(.title2.bold())
                Text("Little companions that live on your desktop")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                manager.addBuddy()
            } label: {
                Label("Add Buddy", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut("n", modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - General

    private var generalCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingRow("Display layer") {
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Display layer", selection: $manager.windowLevel) {
                        ForEach(BuddyWindowLevel.allCases, id: \.self) { level in
                            Text(level.shortName).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()

                    Text(manager.windowLevel == .floating
                         ? "Buddies walk on top of every window."
                         : "Buddies stay on the wallpaper, behind your windows.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            settingRow("Sound effects") {
                Toggle("Sound effects", isOn: Binding(
                    get: { soundEnabled },
                    set: { enabled in
                        soundEnabled = enabled
                        SoundManager.shared.isMuted = !enabled
                    }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }

            Divider()

            settingRow("Everyone") {
                HStack(spacing: 8) {
                    Button {
                        manager.setAllSleep(false)
                    } label: {
                        Label("Wake All", systemImage: "sun.max")
                    }
                    Button {
                        manager.setAllSleep(true)
                    } label: {
                        Label("Sleep All", systemImage: "moon.zzz")
                    }
                    Button {
                        manager.resetAllPositions()
                    } label: {
                        Label("Line Up", systemImage: "person.3")
                    }
                    .help("Gather every buddy along the bottom of this screen")
                }
                .buttonStyle(.bordered)
            }
        }
        .modifier(CardStyle())
    }

    private func settingRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .frame(width: 110, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 14) {
            tip("cursorarrow.click", "Click to poke")
            tip("cursorarrow.click.2", "Double-click to dance")
            tip("hand.draw", "Drag to throw")
            tip("contextualmenu.and.cursorarrow", "Right-click for more")
            Spacer(minLength: 0)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
    }
}

// MARK: - Buddy Card

private struct BuddyCard: View {
    let buddy: Buddy
    let live: BuddyLiveModel
    let canRemove: Bool

    private var manager: BuddyManager { BuddyManager.shared }
    @State private var isDropTargeted = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            previewTile

            VStack(alignment: .leading, spacing: 12) {
                // Name, live state, remove
                HStack(spacing: 8) {
                    TextField("Name", text: Binding(
                        get: { buddy.name },
                        set: { manager.rename(id: buddy.id, to: $0, commit: false) }
                    ))
                    .textFieldStyle(.plain)
                    .font(.title3.bold())
                    .frame(maxWidth: 180)
                    .onSubmit { manager.rename(id: buddy.id, to: buddy.name) }
                    .help("Click to rename")

                    LiveStateBadge(model: live)

                    Spacer(minLength: 0)

                    if canRemove {
                        Button {
                            BuddyActions.confirmRemove(id: buddy.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Remove \(buddy.displayName)")
                    }
                }

                // Face
                HStack(spacing: 8) {
                    Button {
                        BuddyActions.choosePhoto(for: buddy.id)
                    } label: {
                        Label(buddy.faceImagePath == nil ? "Upload Photo…" : "Change Photo…",
                              systemImage: "photo.badge.plus")
                    }

                    if buddy.faceImagePath != nil {
                        Button {
                            manager.removeFacePhoto(id: buddy.id)
                        } label: {
                            Label("Use Cartoon", systemImage: "face.smiling")
                        }
                    } else {
                        Button {
                            manager.cycleCartoonFace(id: buddy.id)
                        } label: {
                            Label("Next Face", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                // Outfit
                HStack(spacing: 6) {
                    ForEach(BuddyPalette.colors) { color in
                        ColorSwatch(
                            color: Color(hex: color.hex),
                            isSelected: buddy.bodyColorHex.uppercased() == color.hex
                        ) {
                            manager.setBodyColor(id: buddy.id, hex: color.hex)
                        }
                        .help(color.name)
                    }
                    ColorPicker("Custom color", selection: Binding(
                        get: { Color(hex: buddy.bodyColorHex) },
                        set: { manager.setBodyColor(id: buddy.id, hex: $0.hexString) }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    .help("Custom color")
                }

                // Size
                HStack(spacing: 8) {
                    Image(systemName: "figure.stand")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { buddy.scale },
                            set: { manager.setScale(id: buddy.id, scale: $0) }
                        ),
                        in: Buddy.scaleRange,
                        step: 0.05
                    )
                    .frame(maxWidth: 200)
                    Image(systemName: "figure.stand")
                        .font(.body)
                        .foregroundStyle(.secondary)
                    Text("\(Int((buddy.scale * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }

                // Quick actions
                HStack(spacing: 6) {
                    Button { manager.pokeBuddy(id: buddy.id) } label: {
                        Label("Poke", systemImage: "hand.point.up.left")
                    }
                    Button { manager.giveBigPush(id: buddy.id, rightward: buddy.direction.isRight) } label: {
                        Label("Push", systemImage: "wind")
                    }
                    Button { manager.cheer(id: buddy.id) } label: {
                        Label("Dance", systemImage: "sparkles")
                    }
                    LiveSleepButton(model: live)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .modifier(CardStyle())
    }

    /// Live, animated preview. Drop an image file on it to set the face.
    private var previewTile: some View {
        let shirt = Color(hex: buddy.bodyColorHex)
        return ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(
                    colors: [shirt.opacity(0.22), shirt.opacity(0.06)],
                    startPoint: .top, endPoint: .bottom
                ))

            LiveFigure(model: live)
                .frame(width: Buddy.canvasSize.width, height: 120, alignment: .bottom)
                .scaleEffect(0.74, anchor: .bottom)
                .frame(width: 104, height: 112, alignment: .bottom)
                .padding(.bottom, 4)

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.accentColor.opacity(0.12)))
                Label("Drop photo", systemImage: "photo")
                    .font(.caption.bold())
                    .foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: 112, height: 124)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture(count: 2) { manager.cheer(id: buddy.id) }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            return BuddyActions.applyPhoto(url, to: buddy.id)
        } isTargeted: { isDropTargeted = $0 }
        .help("Drop a photo here to use it as \(buddy.displayName)'s face")
    }
}

// MARK: - Live Subviews (observe one buddy's simulation state)

private struct LiveFigure: View {
    @ObservedObject var model: BuddyLiveModel
    var body: some View {
        BuddyFigureView(buddy: model.buddy, showsEmote: false)
    }
}

private struct LiveStateBadge: View {
    @ObservedObject var model: BuddyLiveModel

    var body: some View {
        let state = model.buddy.state
        HStack(spacing: 4) {
            Circle()
                .fill(color(for: state))
                .frame(width: 6, height: 6)
            Text(state.displayName)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.secondary.opacity(0.12)))
        .animation(.easeInOut(duration: 0.2), value: state)
    }

    private func color(for state: BuddyState) -> Color {
        switch state {
        case .walking, .running: return .green
        case .sleeping: return .indigo
        case .cheering: return .pink
        case .sitting: return .teal
        case .dragged, .falling, .pushed: return .orange
        case .idle: return .gray
        }
    }
}

private struct LiveSleepButton: View {
    @ObservedObject var model: BuddyLiveModel

    var body: some View {
        let asleep = model.buddy.state == .sleeping
        Button {
            BuddyManager.shared.toggleSleep(id: model.id)
        } label: {
            Label(asleep ? "Wake" : "Nap", systemImage: asleep ? "sun.max" : "moon.zzz")
        }
    }
}

// MARK: - Components

private struct ColorSwatch: View {
    let color: Color
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(color)
                .frame(width: 20, height: 20)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 1))
                .padding(3)
                .overlay(
                    Circle().strokeBorder(Color.accentColor, lineWidth: isSelected ? 2 : 0)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
            )
    }
}

// MARK: - Color → Hex

extension Color {
    /// `#RRGGBB` in sRGB.
    var hexString: String {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return "#3B82F6" }
        let r = Int((rgb.redComponent * 255).rounded())
        let g = Int((rgb.greenComponent * 255).rounded())
        let b = Int((rgb.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
