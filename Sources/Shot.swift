import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

enum Shot {
    /// An area counts from the main display's top left corner, in points.
    enum What { case rect(CGRect), window(CGWindowID) }

    /// macOS's own `screencapture` takes the picture. It runs only for the moment it is needed.
    static func take(_ what: What) async throws -> Data? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("snip-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        var args = ["-x", "-t", "png"]
        switch what {
        case .rect(let r): args += ["-R", [r.minX, r.minY, r.width, r.height].map { String(Double($0)) }.joined(separator: ",")]
        // Without its shadow.
        case .window(let id): args += ["-o", "-l\(id)"]
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = args + [file.path]
        p.standardError = FileHandle.nullDevice
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            p.terminationHandler = { _ in c.resume() }
            do { try p.run() } catch { p.terminationHandler = nil; c.resume(throwing: error) }
        }
        return try? Data(contentsOf: file)
    }

    /// Every display as it is now. Choosing an area covers the screen and takes the keyboard, which closes open menus
    /// and ends hover effects, so the picture has to come first.
    @MainActor static func freeze() async throws -> [CGDirectDisplayID: CGImage] {
        var all: [CGDirectDisplayID: CGImage] = [:]
        for s in NSScreen.screens { all[s.id] = try await SCScreenshotManager.captureImage(in: CGRect(origin: s.topLeft, size: s.frame.size)) }
        return all
    }

    /// Part of a frozen display as a PNG that knows its Retina scale. `area` is in points from the display's top left corner.
    static func cut(_ image: CGImage, _ area: CGRect, scale: CGFloat) -> Data? {
        let out = NSMutableData()
        guard let part = image.cropping(to: area.applying(CGAffineTransform(scaleX: scale, y: scale))), let png = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(png, part, [kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale] as CFDictionary)
        return CGImageDestinationFinalize(png) ? out as Data : nil
    }
}
