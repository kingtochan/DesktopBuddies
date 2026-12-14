import AppKit

/// Plays subtle macOS system sound effects for interactive events.
@MainActor
public final class SoundManager {
    public static let shared = SoundManager()

    public var isMuted: Bool {
        get { UserDefaults.standard.bool(forKey: "DesktopBuddies_Muted") }
        set { UserDefaults.standard.set(newValue, forKey: "DesktopBuddies_Muted") }
    }

    private init() {}

    public func playPoke() { play("Pop", volume: 0.5) }
    public func playWake() { play("Tink", volume: 0.5) }
    public func playSleep() { play("Bottle", volume: 0.35) }
    // Was "Basso" — the system alert sound, which made every landing sound like an error.
    public func playDrop() { play("Purr", volume: 0.3) }
    public func playCheer() { play("Hero", volume: 0.4) }

    private func play(_ name: String, volume: Float) {
        guard !isMuted, let sound = NSSound(named: NSSound.Name(name)) else { return }
        sound.volume = volume
        if sound.isPlaying { sound.stop() }
        sound.play()
    }
}
