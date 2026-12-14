import Foundation
import CoreGraphics
import AppKit
import Combine

/// Layer preference for displaying buddies on the screen.
public enum BuddyWindowLevel: String, Codable, CaseIterable, Sendable {
    case floating = "Float Above All Windows"
    case desktop = "On Desktop Wallpaper (Behind Windows)"

    /// Compact label for segmented controls and menus.
    public var shortName: String {
        switch self {
        case .floating: return "Above Windows"
        case .desktop: return "On Desktop"
        }
    }
}

/// Per-buddy observable used by on-screen views.
///
/// The simulation changes every buddy 60 times a second. Publishing that through the manager
/// would re-render *every* buddy window and the settings window on every tick; instead each view
/// observes only its own buddy, and only when that buddy actually changed.
@MainActor
public final class BuddyLiveModel: ObservableObject, Identifiable {
    public let id: UUID
    @Published public private(set) var buddy: Buddy

    init(buddy: Buddy) {
        self.id = buddy.id
        self.buddy = buddy
    }

    func publish(_ newValue: Buddy) {
        if newValue != buddy { buddy = newValue }
    }
}

/// Central state coordinator and physics/AI engine for Desktop Buddies.
@MainActor
public final class BuddyManager: ObservableObject {
    public static let shared = BuddyManager()

    /// Source of truth for all buddies.
    ///
    /// Deliberately *not* `@Published`: changes made by the physics tick are pushed to the
    /// per-buddy `BuddyLiveModel`s only. Any other change (user actions, edits) notifies
    /// observers of the manager as well.
    public var buddies: [Buddy] = [] {
        didSet { buddiesDidChange() }
    }

    /// Ordered ids of the current roster; changes only when buddies are added or removed.
    @Published public private(set) var buddyIDs: [UUID] = []

    @Published public var windowLevel: BuddyWindowLevel = .floating {
        didSet {
            UserDefaults.standard.set(windowLevel.rawValue, forKey: "DesktopBuddies_WindowLevel")
            onWindowLevelChanged?(windowLevel)
        }
    }

    public var onWindowLevelChanged: ((BuddyWindowLevel) -> Void)?
    /// Called after every tick with each buddy's latest state, so its window can follow.
    public var onBuddyFrameChanged: ((Buddy) -> Void)?

    private var liveModels: [UUID: BuddyLiveModel] = [:]
    private var isApplyingTick = false
    private var timer: AnyCancellable?
    private var pendingSave: Task<Void, Never>?
    private var lastAutosave: TimeInterval = ProcessInfo.processInfo.systemUptime

    private let tickInterval: Double = 1.0 / 60.0
    private let autosaveInterval: TimeInterval = 30
    private let gravity: CGFloat = 0.55
    private let bounceDamping: CGFloat = 0.35
    private let friction: CGFloat = 0.94
    private let maxThrowSpeed: CGFloat = 28

    private let storageKey = "DesktopBuddies_SavedBuddies_v1"
    private static let starterNames = ["Mochi", "Boba", "Felix", "Nori", "Ziggy", "Pippin", "Cleo", "Sprout", "Kiko", "Taro", "Juniper", "Waffles"]

    private init() {
        if let savedLevel = UserDefaults.standard.string(forKey: "DesktopBuddies_WindowLevel"),
           let level = BuddyWindowLevel(rawValue: savedLevel) {
            self.windowLevel = level
        }

        loadBuddies()

        if buddies.isEmpty {
            let area = Self.defaultScreen().visibleFrame
            buddies.append(Buddy(
                name: "Pip",
                bodyColorHex: "#3B82F6",
                x: area.midX - Buddy.canvasSize.width / 2,
                y: area.minY + 120,
                state: .falling
            ))
            saveNow()
        }

        startSimulation()
    }

    // MARK: - Live Models

    /// Observable for a single buddy; stays valid until that buddy is removed.
    public func liveModel(for id: UUID) -> BuddyLiveModel? {
        liveModels[id]
    }

    private func buddiesDidChange() {
        // Keep one live model per buddy.
        var present = Set<UUID>()
        for buddy in buddies {
            present.insert(buddy.id)
            if let model = liveModels[buddy.id] {
                if !isApplyingTick { model.publish(buddy) }
            } else {
                liveModels[buddy.id] = BuddyLiveModel(buddy: buddy)
            }
        }
        if liveModels.count != present.count {
            liveModels = liveModels.filter { present.contains($0.key) }
        }

        let ids = buddies.map(\.id)
        if ids != buddyIDs { buddyIDs = ids }

        if !isApplyingTick { objectWillChange.send() }
    }

    // MARK: - Screen Awareness

    private static func defaultScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) }
            ?? NSScreen.main ?? NSScreen.screens.first ?? NSScreen()
    }

    private func screenFor(point: CGPoint) -> NSScreen {
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            return screen
        }
        // Off every screen (e.g. a monitor was unplugged): use the nearest one.
        return NSScreen.screens.min { a, b in
            distance(from: point, to: a.frame) < distance(from: point, to: b.frame)
        } ?? NSScreen.main ?? NSScreen()
    }

    private func distance(from p: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - p.x, 0, p.x - rect.maxX)
        let dy = max(rect.minY - p.y, 0, p.y - rect.maxY)
        return hypot(dx, dy)
    }

    // MARK: - Simulation Loop

    public func startSimulation() {
        timer?.cancel()
        timer = Timer.publish(every: tickInterval, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.step()
            }
    }

    public func stopSimulation() {
        timer?.cancel()
        timer = nil
    }

    /// Advances the simulation by one tick.
    func step() {
        guard !buddies.isEmpty else { return }

        var updated = buddies
        for i in updated.indices {
            simulate(&updated[i])
        }

        isApplyingTick = true
        buddies = updated
        isApplyingTick = false

        for buddy in updated {
            liveModels[buddy.id]?.publish(buddy)
            onBuddyFrameChanged?(buddy)
        }

        let now = ProcessInfo.processInfo.systemUptime
        if now - lastAutosave > autosaveInterval {
            saveNow()
        }
    }

    private func simulate(_ b: inout Buddy) {
        let size = b.windowSize
        let screen = screenFor(point: CGPoint(x: b.x + size.width / 2, y: b.y))
        let area = screen.visibleFrame          // excludes menu bar and Dock (any side)
        let floorY = area.minY
        let minX = area.minX
        let maxX = max(area.minX, area.maxX - size.width)

        // 1. Emote timer
        if b.emoteTimer > 0 {
            b.emoteTimer -= tickInterval
            if b.emoteTimer <= 0 && b.state != .sleeping {
                b.emote = nil
            }
        } else if b.state == .sleeping {
            b.emote = .zzz
            b.emoteTimer = 2.0
        }

        // 2. State & physics
        switch b.state {
        case .dragged:
            b.vx = 0
            b.vy = 0
            b.walkCycle = advance(b.walkCycle, by: 0.08)
            return  // the panel owns the position while dragging

        case .falling, .pushed:
            b.vy -= gravity
            b.x += b.vx
            b.y += b.vy
            b.vx *= friction
            b.walkCycle = advance(b.walkCycle, by: 0.05)

            if b.y <= floorY {
                b.y = floorY
                if abs(b.vy) > 2.0 {
                    b.vy = -b.vy * bounceDamping
                    SoundManager.shared.playDrop()
                } else {
                    b.vy = 0
                    b.vx = 0
                    b.state = .idle
                    b.stateTimer = Double.random(in: 2.0...4.0)
                }
            }

            if b.x <= minX {
                b.x = minX
                b.vx = abs(b.vx) * 0.7
                b.direction = .right
            } else if b.x >= maxX {
                b.x = maxX
                b.vx = -abs(b.vx) * 0.7
                b.direction = .left
            }

        case .walking, .running:
            let running = b.state == .running
            b.vx = (b.direction.isRight ? 1 : -1) * (running ? 3.6 : 1.8)
            b.x += b.vx
            b.walkCycle = advance(b.walkCycle, by: running ? 0.09 : 0.04)

            if b.x <= minX {
                b.x = minX
                b.direction = .right
            } else if b.x >= maxX {
                b.x = maxX
                b.direction = .left
            }

            startFallingIfAirborne(&b, floorY: floorY)
            decrementStateTimer(buddy: &b)

        case .idle:
            b.vx = 0
            b.walkCycle = advance(b.walkCycle, by: 0.015)
            startFallingIfAirborne(&b, floorY: floorY)
            decrementStateTimer(buddy: &b)

        case .sitting, .sleeping, .cheering:
            // These can be triggered mid-air (menu, "Sleep All" during a throw):
            // keep the pose but let gravity bring the buddy down.
            b.vx = 0
            settleToFloor(&b, floorY: floorY)
            switch b.state {
            case .sitting: b.walkCycle = advance(b.walkCycle, by: 0.02)
            case .cheering: b.walkCycle = advance(b.walkCycle, by: 0.07)
            default: break
            }
            if b.state == .sleeping && b.emote != .zzz {
                b.emote = .zzz
                b.emoteTimer = 3.0
            }
            decrementStateTimer(buddy: &b)
        }

        // 3. Keep on-screen
        b.x = min(max(b.x, minX), maxX)
        if b.y < floorY { b.y = floorY }
    }

    private func advance(_ cycle: Double, by amount: Double) -> Double {
        (cycle + amount).truncatingRemainder(dividingBy: 1.0)
    }

    private func startFallingIfAirborne(_ b: inout Buddy, floorY: CGFloat) {
        if b.y > floorY + 4 {
            b.state = .falling
        } else {
            b.y = floorY
            b.vy = 0
        }
    }

    private func settleToFloor(_ b: inout Buddy, floorY: CGFloat) {
        guard b.y > floorY else {
            b.vy = 0
            return
        }
        b.vy -= gravity
        b.y += b.vy
        if b.y <= floorY {
            b.y = floorY
            b.vy = 0
        }
    }

    private func decrementStateTimer(buddy: inout Buddy) {
        buddy.stateTimer -= tickInterval
        if buddy.stateTimer <= 0 {
            transitionToNextAIState(buddy: &buddy)
        }
    }

    private func transitionToNextAIState(buddy: inout Buddy) {
        let roll = Double.random(in: 0...100)

        switch buddy.state {
        case .sleeping:
            if roll < 15 {
                buddy.state = .idle
                buddy.stateTimer = Double.random(in: 3.0...6.0)
                buddy.emote = .exclamation
                buddy.emoteTimer = 1.5
            } else {
                buddy.stateTimer = Double.random(in: 10.0...25.0)
            }

        case .sitting:
            if roll < 60 {
                buddy.state = .walking
                buddy.direction = Bool.random() ? .left : .right
                buddy.stateTimer = Double.random(in: 4.0...9.0)
            } else {
                buddy.state = .idle
                buddy.stateTimer = Double.random(in: 3.0...6.0)
            }

        default:
            if roll < 45 {
                buddy.state = .walking
                buddy.direction = Bool.random() ? .left : .right
                buddy.stateTimer = Double.random(in: 3.0...8.0)
            } else if roll < 68 {
                buddy.state = .idle
                buddy.stateTimer = Double.random(in: 2.5...5.5)
            } else if roll < 80 {
                buddy.state = .sitting
                buddy.stateTimer = Double.random(in: 4.0...9.0)
            } else if roll < 90 {
                buddy.state = .running
                buddy.direction = Bool.random() ? .left : .right
                buddy.stateTimer = Double.random(in: 2.0...4.0)
                buddy.emote = .musicalNote
                buddy.emoteTimer = 1.5
            } else if roll < 96 {
                buddy.state = .cheering
                buddy.stateTimer = 2.5
                buddy.emote = .heart
                buddy.emoteTimer = 2.0
            } else {
                buddy.state = .sleeping
                buddy.stateTimer = Double.random(in: 15.0...40.0)
                buddy.emote = .zzz
                buddy.emoteTimer = 2.0
            }
        }
    }

    // MARK: - Mutation Helpers

    public func buddy(id: UUID) -> Buddy? {
        buddies.first { $0.id == id }
    }

    /// Applies a user-initiated change to one buddy and notifies observers.
    private func update(_ id: UUID, save: Bool = true, _ change: (inout Buddy) -> Void) {
        guard let index = buddies.firstIndex(where: { $0.id == id }) else { return }
        change(&buddies[index])
        if save { scheduleSave() }
    }

    // MARK: - User Interactions

    public func pokeBuddy(id: UUID) {
        update(id) { b in
            if b.state == .sleeping {
                b.state = .idle
                b.stateTimer = Double.random(in: 3...6)
                b.emote = .exclamation
                b.emoteTimer = 2.0
                SoundManager.shared.playWake()
            } else {
                let pushDirection: CGFloat = b.direction.isRight ? 1.0 : -1.0
                b.vx = pushDirection * CGFloat.random(in: 7.0...10.0)
                b.vy = CGFloat.random(in: 4.5...7.5)
                b.state = .pushed
                b.emote = .stars
                b.emoteTimer = 1.8
                SoundManager.shared.playPoke()
            }
        }
    }

    public func giveBigPush(id: UUID, rightward: Bool) {
        update(id, save: false) { b in
            b.direction = rightward ? .right : .left
            b.vx = (rightward ? 1.0 : -1.0) * 14.0
            b.vy = 8.0
            b.state = .pushed
            b.emote = .stars
            b.emoteTimer = 2.0
        }
        SoundManager.shared.playPoke()
    }

    public func startDragging(id: UUID) {
        update(id, save: false) { b in
            b.state = .dragged
            b.vx = 0
            b.vy = 0
            b.emote = .sweat
            b.emoteTimer = 3.0
        }
    }

    /// Called for every mouse-drag event; updates silently since nothing but the panel cares.
    public func updateDragPosition(id: UUID, newX: CGFloat, newY: CGFloat) {
        guard let index = buddies.firstIndex(where: { $0.id == id }) else { return }
        isApplyingTick = true
        buddies[index].x = newX
        buddies[index].y = newY
        isApplyingTick = false
    }

    /// - Parameter throwVelocity: mouse velocity in points per simulation tick.
    public func endDragging(id: UUID, throwVelocity: CGPoint) {
        update(id) { b in
            b.state = .falling
            b.vx = max(-maxThrowSpeed, min(throwVelocity.x * 0.8, maxThrowSpeed))
            b.vy = max(-maxThrowSpeed, min(throwVelocity.y * 0.8, maxThrowSpeed))
            if abs(b.vx) > 1 { b.direction = b.vx > 0 ? .right : .left }
            b.emote = .question
            b.emoteTimer = 1.5
        }
    }

    public func toggleSleep(id: UUID) {
        update(id) { b in
            if b.state == .sleeping {
                b.state = .idle
                b.stateTimer = Double.random(in: 3...6)
                b.emote = .exclamation
                b.emoteTimer = 1.5
                SoundManager.shared.playWake()
            } else {
                b.state = .sleeping
                b.stateTimer = Double.random(in: 15.0...40.0)
                b.emote = .zzz
                b.emoteTimer = 3.0
                SoundManager.shared.playSleep()
            }
        }
    }

    public func cheer(id: UUID) {
        update(id) { b in
            b.state = .cheering
            b.stateTimer = 3.0
            b.emote = .heart
            b.emoteTimer = 2.5
        }
        SoundManager.shared.playCheer()
    }

    @discardableResult
    public func setFacePhoto(id: UUID, imageURL: URL) -> Bool {
        guard buddy(id: id) != nil,
              let savedPath = FaceStorage.shared.saveFaceImage(from: imageURL, for: id) else {
            return false
        }
        update(id) { b in
            b.faceImagePath = savedPath
            b.emote = .heart
            b.emoteTimer = 2.0
        }
        return true
    }

    /// Removes the custom photo and goes back to the current cartoon face.
    public func removeFacePhoto(id: UUID) {
        FaceStorage.shared.removeFaceImages(for: id)
        update(id) { $0.faceImagePath = nil }
    }

    /// Switches to the next built-in cartoon face.
    public func cycleCartoonFace(id: UUID) {
        update(id) { b in
            b.defaultAvatarIndex = (b.defaultAvatarIndex + 1) % FaceView.cartoonFaceCount
        }
    }

    public func setBodyColor(id: UUID, hex: String) {
        update(id) { $0.bodyColorHex = hex.uppercased() }
    }

    public func setScale(id: UUID, scale: Double) {
        update(id) { b in
            b.scale = min(max(scale, Buddy.scaleRange.lowerBound), Buddy.scaleRange.upperBound)
        }
    }

    /// Renames a buddy. While typing (`commit == false`) the text is kept as-is;
    /// on commit it is trimmed and an empty name falls back to "Buddy".
    public func rename(id: UUID, to newName: String, commit: Bool = true) {
        var name = String(newName.prefix(24))
        if commit {
            name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { name = "Buddy" }
        }
        update(id) { $0.name = name }
    }

    public func addBuddy(name: String? = nil, faceURL: URL? = nil) {
        let usedNames = Set(buddies.map(\.displayName))
        let freshNames = Self.starterNames.filter { !usedNames.contains($0) }
        let chosenName = name ?? freshNames.randomElement() ?? Self.starterNames.randomElement() ?? "Buddy"

        let usedColors = Set(buddies.map { $0.bodyColorHex.uppercased() })
        let freshColors = BuddyPalette.colors.filter { !usedColors.contains($0.hex) }
        let chosenColor = (freshColors.randomElement() ?? BuddyPalette.colors.randomElement())?.hex ?? "#3B82F6"

        // Drop the new buddy onto the screen the user is looking at.
        let area = Self.defaultScreen().visibleFrame
        let width = Buddy.canvasSize.width
        let spawnMin = max(area.minX, area.midX - 200)
        let spawnMax = max(spawnMin, min(area.maxX - width, area.midX + 200))

        let newBuddyId = UUID()
        var facePath: String? = nil
        if let faceURL {
            facePath = FaceStorage.shared.saveFaceImage(from: faceURL, for: newBuddyId)
        }

        buddies.append(Buddy(
            id: newBuddyId,
            name: chosenName,
            faceImagePath: facePath,
            defaultAvatarIndex: Int.random(in: 0..<FaceView.cartoonFaceCount),
            bodyColorHex: chosenColor,
            x: CGFloat.random(in: spawnMin...spawnMax),
            y: area.minY + 160,
            direction: Bool.random() ? .right : .left,
            state: .falling,
            emote: .heart,
            emoteTimer: 2.0
        ))
        SoundManager.shared.playCheer()
        scheduleSave()
    }

    public func removeBuddy(id: UUID) {
        FaceStorage.shared.removeFaceImages(for: id)
        buddies.removeAll { $0.id == id }
        scheduleSave()
    }

    /// Lines everyone up along the bottom of the current screen.
    public func resetAllPositions() {
        guard !buddies.isEmpty else { return }
        let area = Self.defaultScreen().visibleFrame
        let slot = area.width / CGFloat(buddies.count + 1)
        var updated = buddies
        for i in updated.indices {
            let center = area.minX + slot * CGFloat(i + 1)
            let width = updated[i].windowSize.width
            updated[i].x = min(max(center - width / 2, area.minX), area.maxX - width)
            updated[i].y = area.minY + 60
            updated[i].vx = 0
            updated[i].vy = 0
            updated[i].state = .falling
            updated[i].emote = .musicalNote
            updated[i].emoteTimer = 1.5
        }
        buddies = updated
        scheduleSave()
    }

    public func setAllSleep(_ sleep: Bool) {
        var updated = buddies
        for i in updated.indices where updated[i].state != .dragged {
            if sleep {
                updated[i].state = .sleeping
                updated[i].stateTimer = Double.random(in: 15.0...40.0)
                updated[i].emote = .zzz
                updated[i].emoteTimer = 3.0
            } else {
                updated[i].state = .idle
                updated[i].stateTimer = Double.random(in: 2.0...4.0)
                updated[i].emote = .exclamation
                updated[i].emoteTimer = 1.5
            }
        }
        buddies = updated
        if sleep {
            SoundManager.shared.playSleep()
        } else {
            SoundManager.shared.playWake()
        }
        scheduleSave()
    }

    // MARK: - Persistence

    /// Coalesces bursts of changes (e.g. dragging the size slider) into one write.
    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    public func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        lastAutosave = ProcessInfo.processInfo.systemUptime
        do {
            let data = try JSONEncoder().encode(buddies)
            UserDefaults.standard.set(data, forKey: storageKey)
        } catch {
            print("Failed to save buddies: \(error)")
        }
    }

    private func loadBuddies() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let loaded = try? JSONDecoder().decode([Buddy].self, from: data) else {
            return
        }
        buddies = loaded.map { saved in
            var b = saved
            // A buddy saved mid-drag or mid-air should just drop back down.
            if [.dragged, .falling, .pushed].contains(b.state) {
                b.state = .falling
                b.vx = 0
                b.vy = 0
            }
            b.scale = min(max(b.scale, Buddy.scaleRange.lowerBound), Buddy.scaleRange.upperBound)
            b.defaultAvatarIndex = abs(b.defaultAvatarIndex) % FaceView.cartoonFaceCount
            if let path = b.faceImagePath, !FileManager.default.fileExists(atPath: path) {
                b.faceImagePath = nil
            }
            return b
        }
    }
}
