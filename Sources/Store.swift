import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Where captures end up: the clipboard, and ~/Pictures/Screenshots.
enum Store {
    static let folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("Screenshots")
    static var clipboard = NSPasteboard.general

    /// A free name such as "Screenshot 2026-12-28 at 14.05.09.avif".
    static func place(_ kind: String, _ ext: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = "\(kind) \(f.string(from: Date()))"
        var url = folder.appendingPathComponent("\(name).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) \(n).\(ext)")
            n += 1
        }
        return url
    }

    /// PNG, because every app can paste it. Agents in a terminal can too.
    static func copy(png: Data) {
        clipboard.clearContents()
        clipboard.setData(png, forType: .png)
    }

    /// Recordings are copied as a file, the way Finder does it.
    static func copy(file: URL) {
        clipboard.clearContents()
        clipboard.writeObjects([file as NSURL])
    }

    static func save(png: Data, as format: Settings.Image) throws -> URL {
        if format != .png, let small = compress(png, format) {
            let url = try place("Screenshot", format.ext)
            try small.write(to: url, options: .atomic)
            tag(url, "kMDItemIsScreenCapture")
            return url
        }
        let url = try place("Screenshot", "png")
        try png.write(to: url, options: .atomic)
        tag(url, "kMDItemIsScreenCapture")
        return url
    }

    /// The mark macOS puts on its own captures. Raycast's screenshot search looks for it.
    static func tag(_ url: URL, _ name: String) {
        guard let yes = try? PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0) else { return }
        _ = yes.withUnsafeBytes { setxattr(url.path, "com.apple.metadata:\(name)", $0.baseAddress, $0.count, 0, 0) }
    }

    /// Keeps the resolution, colour profile and Retina scale.
    static func compress(_ png: Data, _ format: Settings.Image) -> Data? {
        let type = (format == .avif ? "public.avif" : "public.jpeg") as CFString
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), var image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        // JPEG has no transparency, so a window's rounded corners become white instead of black.
        if format == .jpeg, let space = image.colorSpace, let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
            let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            c.setFillColor(.white)
            c.fill(all)
            c.draw(image, in: all)
            image = c.makeImage() ?? image
        }
        var options = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        options = options.filter { [kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight].contains($0.key) }
        options[kCGImageDestinationLossyCompressionQuality] = 0.85
        let out = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(out, type, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, options as CFDictionary)
        return CGImageDestinationFinalize(target) && out.length > 0 ? out as Data : nil
    }

    static func size(_ url: URL) -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
