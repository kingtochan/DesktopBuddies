import Foundation
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Utility class to handle user photo uploads, square cropping, local storage, and caching.
@MainActor
public final class FaceStorage {
    public static let shared = FaceStorage()

    /// Pixel size of stored faces (crisp on Retina at the largest buddy size).
    private let outputPixelSize = 512

    private var memoryCache: [String: NSImage] = [:]

    private var facesDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("DesktopBuddies/Faces", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private init() {}

    /// Presents an open file dialog to choose a face photo.
    public func promptUserForPhoto(for buddyName: String? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.title = buddyName.map { "Choose a Face Photo for \($0)" } ?? "Choose a Face Photo for Your Buddy"
        panel.message = "Pick a photo with the face near the centre. It will be cropped to a circle."
        panel.prompt = "Use Photo"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canCreateDirectories = false

        // Accessory apps must activate or the panel opens behind other windows.
        NSApp.activate(ignoringOtherApps: true)

        let response = panel.runModal()
        return response == .OK ? panel.url : nil
    }

    /// Imports a chosen image for a buddy, crops it to a square, and saves it as PNG.
    ///
    /// Each save gets a unique file name so views showing the previous photo refresh,
    /// and older photos for the same buddy are deleted.
    public func saveFaceImage(from sourceURL: URL, for buddyId: UUID) -> String? {
        guard let cgImage = squareFace(from: sourceURL) else { return nil }

        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = rep.representation(using: .png, properties: [:]) else { return nil }

        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let destinationURL = facesDirectory.appendingPathComponent("\(buddyId.uuidString)-\(stamp).png")
        do {
            try pngData.write(to: destinationURL, options: .atomic)
        } catch {
            print("Failed to save face image: \(error)")
            return nil
        }

        removeFaceImages(for: buddyId, except: destinationURL.path)
        memoryCache[destinationURL.path] = NSImage(cgImage: cgImage, size: NSSize(width: 256, height: 256))
        return destinationURL.path
    }

    /// Loads an image from the given path, utilizing in-memory caching.
    public func loadImage(at path: String) -> NSImage? {
        if let cached = memoryCache[path] {
            return cached
        }
        if let image = NSImage(contentsOfFile: path) {
            memoryCache[path] = image
            return image
        }
        return nil
    }

    /// Deletes every stored photo for a buddy (optionally keeping one path).
    public func removeFaceImages(for buddyId: UUID, except keptPath: String? = nil) {
        let prefix = buddyId.uuidString
        let files = (try? FileManager.default.contentsOfDirectory(at: facesDirectory, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.lastPathComponent.hasPrefix(prefix) && url.path != keptPath {
            try? FileManager.default.removeItem(at: url)
            memoryCache.removeValue(forKey: url.path)
        }
    }

    /// Decodes (honouring EXIF orientation), crops to a square, and resamples to `outputPixelSize`.
    private func squareFace(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,   // apply EXIF rotation
            kCGImageSourceThumbnailMaxPixelSize: 2048,
        ]
        guard let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let width = oriented.width
        let height = oriented.height
        let side = min(width, height)
        guard side > 0 else { return nil }

        // Faces in portrait photos usually sit in the upper part, so bias the crop upward.
        let cropX = (width - side) / 2
        let cropY = Int(Double(height - side) * 0.3)   // CGImage origin is top-left
        guard let cropped = oriented.cropping(to: CGRect(x: cropX, y: cropY, width: side, height: side)) else {
            return nil
        }

        let size = outputPixelSize
        guard let context = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: size, height: size))
        return context.makeImage()
    }
}
