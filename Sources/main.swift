import AppKit

// From a terminal, for scripts and agents. Prints where the file is and leaves the clipboard alone.
//   Snip shot x,y,width,height [avif|jpeg|png]
//   Snip record x,y,width,height seconds [hevc|h264] [none|mac|microphone]
func command(_ a: [String]) async throws {
    func box(_ s: String) throws -> CGRect {
        let n = s.split(separator: ",").compactMap { Double($0) }
        guard n.count == 4, n[2] > 0, n[3] > 0 else { throw Failure("Give the area as x,y,width,height") }
        return CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
    }
    let more = Set(a.dropFirst(2))
    switch a[0] {
    case "shot" where a.count >= 2:
        guard let png = try await Shot.take(.rect(box(a[1]))) else { throw Failure("Nothing was captured. Allow screen recording for this terminal.") }
        print(try Store.save(png: png, as: Settings.Image.allCases.first { more.contains($0.rawValue) } ?? Settings.image).path)
    case "record" where a.count >= 3:
        guard let seconds = Double(a[2]), seconds > 0 else { throw Failure("Give the length in seconds") }
        let r = Recorder()
        try await r.start(display: CGMainDisplayID(), area: box(a[1]), codec: Settings.Video.allCases.first { more.contains($0.rawValue) } ?? Settings.video, sound: Settings.Sound.allCases.first { more.contains($0.rawValue) } ?? .none)
        try await Task.sleep(for: .seconds(seconds))
        print(try await r.stop().path)
    default: throw Failure("Use: Snip shot x,y,width,height   or   Snip record x,y,width,height seconds")
    }
}

let args = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-") }
if ["shot", "record"].contains(args.first) {
    Task {
        do { try await command(args); exit(0) } catch {
            FileHandle.standardError.write(Data("snip: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    RunLoop.main.run()
} else {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    MainActor.assumeIsolated { app.delegate = App.shared }
    app.run()
}
