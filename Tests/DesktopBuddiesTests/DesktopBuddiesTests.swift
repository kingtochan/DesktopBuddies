import Testing
import Foundation
import CoreGraphics
import SwiftUI
@testable import DesktopBuddies

@Suite("Desktop Buddies Tests", .serialized)
struct DesktopBuddiesTests {
    
    @Test("Buddy Model Codable JSON Roundtrip")
    func testBuddySerialization() throws {
        let originalBuddy = Buddy(
            id: UUID(),
            name: "TestBot",
            faceImagePath: "/path/to/face.png",
            defaultAvatarIndex: 3,
            bodyColorHex: "#EF4444",
            scale: 1.2,
            x: 500,
            y: 200,
            vx: 3.5,
            vy: -1.2,
            direction: .left,
            state: .walking,
            walkCycle: 0.5,
            emote: .heart,
            emoteTimer: 2.0,
            stateTimer: 4.5
        )
        
        let encoder = JSONEncoder()
        let data = try encoder.encode(originalBuddy)
        
        let decoder = JSONDecoder()
        let decodedBuddy = try decoder.decode(Buddy.self, from: data)
        
        #expect(decodedBuddy.id == originalBuddy.id)
        #expect(decodedBuddy.name == "TestBot")
        #expect(decodedBuddy.faceImagePath == "/path/to/face.png")
        #expect(decodedBuddy.defaultAvatarIndex == 3)
        #expect(decodedBuddy.bodyColorHex == "#EF4444")
        #expect(decodedBuddy.scale == 1.2)
        #expect(decodedBuddy.direction == .left)
        #expect(decodedBuddy.state == .walking)
        #expect(decodedBuddy.emote == .heart)
    }
    
    @Test("Color Hex Parser")
    func testColorHexParser() {
        let colorRed = Color(hex: "#EF4444")
        let colorBlue = Color(hex: "3B82F6")
        let colorShort = Color(hex: "#F00")
        
        #expect(colorRed != colorBlue)
        #expect(colorShort != colorBlue)
    }
    
    @Test("Buddy State & Emote Names")
    func testBuddyStates() {
        #expect(BuddyState.idle.displayName == "Idle")
        #expect(BuddyState.walking.displayName == "Walking")
        #expect(BuddyState.sleeping.displayName == "Sleeping")
        #expect(BuddyState.pushed.displayName == "Pushed!")
        #expect(BuddyEmote.zzz.symbol == "💤")
        #expect(BuddyEmote.heart.symbol == "💖")
    }
    
    @Test("Buddy Manager Interactions")
    @MainActor
    func testBuddyManagerInteractions() {
        let manager = BuddyManager.shared
        
        let testBuddyId = UUID()
        let testBuddy = Buddy(
            id: testBuddyId,
            name: "UnitTestBuddy",
            defaultAvatarIndex: 0,
            bodyColorHex: "#3B82F6",
            state: .idle
        )
        manager.buddies.append(testBuddy)
        
        // Test poke (awake buddy gets pushed)
        manager.pokeBuddy(id: testBuddyId)
        if let updated = manager.buddies.first(where: { $0.id == testBuddyId }) {
            #expect(updated.state == .pushed)
            #expect(updated.emote == .stars)
        }
        
        // Test toggle sleep
        manager.toggleSleep(id: testBuddyId)
        if let sleeping = manager.buddies.first(where: { $0.id == testBuddyId }) {
            #expect(sleeping.state == .sleeping)
            #expect(sleeping.emote == .zzz)
        }
        
        // Test waking up via poke
        manager.pokeBuddy(id: testBuddyId)
        if let awake = manager.buddies.first(where: { $0.id == testBuddyId }) {
            #expect(awake.state == .idle)
            #expect(awake.emote == .exclamation)
        }
        
        // Clean up
        manager.removeBuddy(id: testBuddyId)
        #expect(!manager.buddies.contains(where: { $0.id == testBuddyId }))
    }
    
    @Test("Window grows with scale so nothing is clipped")
    func testWindowSizeScales() {
        var buddy = Buddy(scale: 1.0)
        #expect(buddy.windowSize == Buddy.canvasSize)
        buddy.scale = 1.5
        #expect(buddy.windowSize.height == (Buddy.canvasSize.height * 1.5).rounded())
    }
    
    @Test("Sleeping mid-air still falls to the floor")
    @MainActor
    func testAirborneSleeperFalls() {
        let manager = BuddyManager.shared
        let id = UUID()
        let start: CGFloat = 900
        manager.buddies.append(Buddy(id: id, name: "Floaty", x: 200, y: start, state: .sleeping, stateTimer: 999))
        defer { manager.removeBuddy(id: id) }
        
        for _ in 0..<240 { manager.step() }
        
        let after = manager.buddy(id: id)
        #expect(after?.state == .sleeping)
        #expect((after?.y ?? start) < start - 100)
    }
    
    @Test("Rename trims on commit and never leaves an empty name")
    @MainActor
    func testRename() {
        let manager = BuddyManager.shared
        let id = UUID()
        manager.buddies.append(Buddy(id: id, name: "Old"))
        defer { manager.removeBuddy(id: id) }
        
        manager.rename(id: id, to: "Mr ", commit: false)
        #expect(manager.buddy(id: id)?.name == "Mr ")
        manager.rename(id: id, to: "  Mr Bean  ")
        #expect(manager.buddy(id: id)?.name == "Mr Bean")
        manager.rename(id: id, to: "   ")
        #expect(manager.buddy(id: id)?.name == "Buddy")
    }
    
    @Test("Live model exists per buddy and tracks changes")
    @MainActor
    func testLiveModel() {
        let manager = BuddyManager.shared
        let id = UUID()
        manager.buddies.append(Buddy(id: id, bodyColorHex: "#3B82F6"))
        #expect(manager.liveModel(for: id) != nil)
        manager.setBodyColor(id: id, hex: "#ef4444")
        #expect(manager.liveModel(for: id)?.buddy.bodyColorHex == "#EF4444")
        manager.removeBuddy(id: id)
        #expect(manager.liveModel(for: id) == nil)
    }
}
