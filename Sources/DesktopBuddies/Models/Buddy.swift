import Foundation
import CoreGraphics
import SwiftUI

/// Data model representing an individual desktop walker.
public struct Buddy: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var name: String

    /// Path to user-uploaded face image (absolute, inside App Support)
    public var faceImagePath: String?

    /// Index for default cartoon avatar when no custom face is uploaded (0 to 5)
    public var defaultAvatarIndex: Int

    /// Hex color string for shirt/clothing
    public var bodyColorHex: String

    /// Scale factor for size (see `Buddy.scaleRange`)
    public var scale: Double

    /// Window origin in screen coordinates (AppKit: bottom-left is 0,0). `y` is where the feet touch.
    public var x: CGFloat
    public var y: CGFloat

    /// Physics velocity (points per tick)
    public var vx: CGFloat
    public var vy: CGFloat

    /// Facing direction
    public var direction: Direction

    /// Current behavioral state
    public var state: BuddyState

    /// Walk cycle phase (0.0 to 1.0) for limb kinematics
    public var walkCycle: Double

    /// Active emote bubble (e.g. zzz, heart, exclamation)
    public var emote: BuddyEmote?

    /// Remaining seconds for the emote bubble
    public var emoteTimer: Double

    /// Timer for current state action (e.g. wandering duration, sitting duration)
    public var stateTimer: Double

    public init(
        id: UUID = UUID(),
        name: String = "Buddy",
        faceImagePath: String? = nil,
        defaultAvatarIndex: Int = 0,
        bodyColorHex: String = "#3B82F6", // bright friendly blue
        scale: Double = 1.0,
        x: CGFloat = 300,
        y: CGFloat = 100,
        vx: CGFloat = 0,
        vy: CGFloat = 0,
        direction: Direction = .right,
        state: BuddyState = .idle,
        walkCycle: Double = 0.0,
        emote: BuddyEmote? = nil,
        emoteTimer: Double = 0.0,
        stateTimer: Double = 3.0
    ) {
        self.id = id
        self.name = name
        self.faceImagePath = faceImagePath
        self.defaultAvatarIndex = defaultAvatarIndex
        self.bodyColorHex = bodyColorHex
        self.scale = scale
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.direction = direction
        self.state = state
        self.walkCycle = walkCycle
        self.emote = emote
        self.emoteTimer = emoteTimer
        self.stateTimer = stateTimer
    }
}

// MARK: - Layout Metrics

extension Buddy {
    /// Unscaled drawing canvas for a buddy (emote bubble + head + body + ground shadow).
    public static let canvasSize = CGSize(width: 140, height: 150)

    /// Allowed size multipliers.
    public static let scaleRange: ClosedRange<Double> = 0.6...1.6

    /// Size of the transparent window hosting this buddy; grows with `scale` so nothing is clipped.
    public var windowSize: CGSize {
        CGSize(
            width: (Self.canvasSize.width * scale).rounded(),
            height: (Self.canvasSize.height * scale).rounded()
        )
    }

    /// Name suitable for menus and titles (never empty).
    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Buddy" : trimmed
    }
}

// MARK: - Shared Palette

/// Outfit colors offered everywhere in the UI.
public struct BuddyColor: Identifiable, Hashable, Sendable {
    public let hex: String
    public let name: String
    public let emoji: String
    public var id: String { hex }
}

public enum BuddyPalette {
    public static let colors: [BuddyColor] = [
        BuddyColor(hex: "#3B82F6", name: "Cool Blue", emoji: "🔵"),
        BuddyColor(hex: "#EF4444", name: "Crimson Red", emoji: "🔴"),
        BuddyColor(hex: "#10B981", name: "Mint Green", emoji: "🟢"),
        BuddyColor(hex: "#F59E0B", name: "Sunny Gold", emoji: "🟡"),
        BuddyColor(hex: "#8B5CF6", name: "Electric Purple", emoji: "🟣"),
        BuddyColor(hex: "#EC4899", name: "Bubblegum Pink", emoji: "🌸"),
        BuddyColor(hex: "#14B8A6", name: "Ocean Teal", emoji: "🩵"),
        BuddyColor(hex: "#374151", name: "Sleek Charcoal", emoji: "⚫"),
    ]

    public static let sizes: [(label: String, scale: Double)] = [
        ("Small (80%)", 0.8),
        ("Normal (100%)", 1.0),
        ("Large (125%)", 1.25),
        ("Jumbo (150%)", 1.5),
    ]
}
