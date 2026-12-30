import Foundation

/// What the menu can change. Kept in the app's own preferences.
enum Settings {
    enum Image: String, CaseIterable {
        case avif, jpeg, png
        var title: String { ["avif": "AVIF (smallest)", "jpeg": "JPEG (opens everywhere)", "png": "PNG (exact copy)"][rawValue]! }
        var ext: String { self == .jpeg ? "jpg" : rawValue }
    }
    enum Video: String, CaseIterable {
        case hevc, h264
        var title: String { self == .hevc ? "HEVC (smallest)" : "H.264 (plays everywhere)" }
    }
    enum Sound: String, CaseIterable {
        case none, mac, microphone
        var title: String { ["none": "None", "mac": "Sound from This Mac", "microphone": "Microphone"][rawValue]! }
    }

    static var image: Image { get { read("image", .avif) } set { write("image", newValue.rawValue) } }
    static var video: Video { get { read("video", .hevc) } set { write("video", newValue.rawValue) } }
    static var sound: Sound { get { read("sound", .none) } set { write("sound", newValue.rawValue) } }

    /// The last area of a screenshot, in points from the main display's top left corner.
    static var area: CGRect? {
        get {
            guard let n = UserDefaults.standard.array(forKey: "area") as? [Double], n.count == 4, n[2] >= 1, n[3] >= 1 else { return nil }
            return CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
        }
        set { UserDefaults.standard.set(newValue.map { [$0.minX, $0.minY, $0.width, $0.height].map(Double.init) }, forKey: "area") }
    }

    private static func read<T: RawRepresentable>(_ key: String, _ normal: T) -> T where T.RawValue == String {
        UserDefaults.standard.string(forKey: key).flatMap(T.init) ?? normal
    }
    private static func write(_ key: String, _ value: String) { UserDefaults.standard.set(value, forKey: key) }
}

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
