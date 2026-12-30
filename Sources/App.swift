import AppKit
import Carbon.HIToolbox
import ServiceManagement

@MainActor final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let shared = App()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var busy = false
    private var recorder: Recorder?
    private var ending: Task<Void, Never>?
    private var frame: NSWindow?
    private var clock: Timer?
    private var last: URL?
    private var picker: Picker?

    func applicationDidFinishLaunching(_ n: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        icon("camera.viewfinder")
        keys()
        if !UserDefaults.standard.bool(forKey: "launched") {
            UserDefaults.standard.set(true, forKey: "launched")
            try? SMAppService.mainApp.register()
        }
        // Asks once. macOS shows its own explanation.
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
    }

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        guard recorder != nil || ending != nil else { return .terminateNow }
        Task { await stopRecording(); app.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    // MARK: Shortcuts

    /// These need no Accessibility permission and cost nothing while idle.
    private func keys() {
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let key = id.id
            DispatchQueue.main.async {
                switch key {
                case 3: App.shared.shootScreen()
                case 4: App.shared.shootArea()
                default: App.shared.record()
                }
            }
            return noErr
        }, 1, &kind, nil, nil)
        for (id, code) in [(3, kVK_ANSI_3), (4, kVK_ANSI_4), (5, kVK_ANSI_5)] {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(code), UInt32(cmdKey | shiftKey), EventHotKeyID(signature: 0x534E_4950, id: UInt32(id)), GetEventDispatcherTarget(), 0, &ref)
        }
    }

    // MARK: Screenshots

    @objc func shootArea() {
        // Pressed again while the last area is shown.
        if let picker { return picker.startOver() }
        shoot { try await self.chooseArea() }
    }
    @objc func shootScreen() {
        let s = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let s else { return }
        shoot { try await Shot.take(.rect(CGRect(origin: s.topLeft, size: s.frame.size))) }
    }

    private func chooseArea() async throws -> Data? {
        let frozen = try await Shot.freeze()
        let p = Picker()
        picker = p
        defer { picker = nil }
        switch await p.choose(recording: false, last: Settings.area, on: frozen) {
        case .area(let screen, let area):
            Settings.area = area.offsetBy(dx: screen.topLeft.x, dy: screen.topLeft.y)
            guard let image = frozen[screen.id] else { throw Failure("That display is gone.") }
            let scale = CGFloat(image.width) / screen.frame.width
            return await Task.detached(priority: .userInitiated) { Shot.cut(image, area, scale: scale) }.value
        case .window(let id): return try await Shot.take(.window(id))
        case nil: return nil
        }
    }

    private func shoot(_ take: @escaping () async throws -> Data?) {
        guard !busy, allowed() else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                guard let png = try await take() else { return }
                Store.copy(png: png)
                let format = Settings.image
                // The clipboard is ready at once. The small file follows a moment later.
                saved(try await Task.detached(priority: .userInitiated) { try Store.save(png: png, as: format) }.value)
            } catch { show(error) }
        }
    }

    // MARK: Recording

    @objc func record() {
        if recorder != nil { Task { await stopRecording() }; return }
        guard !busy, allowed() else { return }
        busy = true
        Task {
            defer { busy = false }
            guard case .area(let screen, let area) = await Picker().choose(recording: true) else { return }
            let r = Recorder()
            r.ended = { Task { await App.shared.stopRecording() } }
            do {
                outline(screen, area)
                try await r.start(display: screen.id, area: area, codec: Settings.video, sound: Settings.sound)
                recorder = r
                let began = Date()
                icon("record.circle.fill", .systemRed)
                tick(began)
                clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { App.shared.tick(began) } }
                clock?.tolerance = 0.1
            } catch {
                outline(nil, .zero)
                show(error)
            }
        }
    }

    private func stopRecording() async {
        if ending == nil, let r = recorder {
            recorder = nil
            ending = Task { await finish(r); ending = nil }
        }
        await ending?.value
    }

    private func finish(_ r: Recorder) async {
        clock?.invalidate()
        outline(nil, .zero)
        item.button?.title = ""
        icon("ellipsis.circle")
        do {
            let url = try await r.stop()
            Store.copy(file: url)
            saved(url)
        } catch {
            icon("camera.viewfinder")
            show(error)
        }
    }

    private func tick(_ began: Date) {
        let s = Int(Date().timeIntervalSince(began))
        item.button?.title = String(format: " %d:%02d", s / 60, s % 60)
    }

    /// A thin frame around the recorded area. It isn't in the recording.
    private func outline(_ screen: NSScreen?, _ area: CGRect) {
        frame?.orderOut(nil)
        frame = nil
        guard let screen, area.size != screen.frame.size else { return }
        let box = CGRect(x: screen.frame.minX + area.minX, y: screen.frame.maxY - area.maxY, width: area.width, height: area.height).insetBy(dx: -3, dy: -3)
        let w = NSWindow(contentRect: box, styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.level = .statusBar
        w.isOpaque = false
        w.backgroundColor = .clear
        w.ignoresMouseEvents = true
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let v = NSView()
        v.wantsLayer = true
        v.layer?.borderWidth = 2
        v.layer?.borderColor = NSColor.systemRed.cgColor
        w.contentView = v
        w.orderFrontRegardless()
        frame = w
    }

    // MARK: Feedback

    private func icon(_ name: String, _ color: NSColor? = nil) {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Snip")
        item.button?.image = color.map { image?.withSymbolConfiguration(.init(paletteColors: [$0])) ?? NSImage() } ?? image
        item.button?.imagePosition = .imageLeading
    }

    private func saved(_ url: URL) {
        last = url
        icon("checkmark.circle.fill")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if self.recorder == nil { self.icon("camera.viewfinder") } }
    }

    private func allowed() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        let a = NSAlert()
        a.messageText = "Allow Snip to see your screen"
        a.informativeText = "Turn on Snip in System Settings, under Privacy & Security, Screen & System Audio Recording. Then open Snip again."
        a.addButton(withTitle: "Open System Settings")
        a.addButton(withTitle: "Cancel")
        NSApp.activate()
        if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }
        return false
    }

    private func show(_ error: Error) {
        NSApp.activate()
        let a = NSAlert(error: error)
        a.runModal()
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, _ key: String = "", to m: NSMenu, on: Bool = false, _ value: Any? = nil) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = [.command, .shift]
            i.target = self
            i.state = on ? .on : .off
            i.representedObject = value
            m.addItem(i)
        }
        func choices(_ title: String, _ all: [(String, String, Bool)], _ action: Selector) {
            let sub = NSMenu()
            all.forEach { add($0.0, action, to: sub, on: $0.2, $0.1) }
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            i.submenu = sub
            menu.addItem(i)
        }
        if recorder != nil {
            add("Stop Recording", #selector(record), "5", to: menu)
        } else {
            add("Capture Area or Window", #selector(shootArea), "4", to: menu)
            add("Capture Screen", #selector(shootScreen), "3", to: menu)
            add("Record Screen…", #selector(record), "5", to: menu)
        }
        menu.addItem(.separator())
        if let last, FileManager.default.fileExists(atPath: last.path) { add("Show Last in Finder (\(Store.size(last)))", #selector(reveal), to: menu) }
        add("Open Screenshots Folder", #selector(openFolder), to: menu)
        menu.addItem(.separator())
        choices("Image Format", Settings.Image.allCases.map { ($0.title, $0.rawValue, $0 == Settings.image) }, #selector(setImage))
        choices("Video Format", Settings.Video.allCases.map { ($0.title, $0.rawValue, $0 == Settings.video) }, #selector(setVideo))
        choices("Sound in Recordings", Settings.Sound.allCases.map { ($0.title, $0.rawValue, $0 == Settings.sound) }, #selector(setSound))
        add("Start at Login", #selector(toggleLogin), to: menu, on: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add("Quit Snip", #selector(quit), to: menu)
    }

    @objc private func reveal() { if let last { NSWorkspace.shared.activateFileViewerSelecting([last]) } }
    @objc private func openFolder() {
        try? FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Store.folder)
    }
    @objc private func setImage(_ i: NSMenuItem) { Settings.image = Settings.Image(rawValue: i.representedObject as? String ?? "") ?? .avif }
    @objc private func setVideo(_ i: NSMenuItem) { Settings.video = Settings.Video(rawValue: i.representedObject as? String ?? "") ?? .hevc }
    @objc private func setSound(_ i: NSMenuItem) { Settings.sound = Settings.Sound(rawValue: i.representedObject as? String ?? "") ?? .none }
    @objc private func toggleLogin() {
        do { try SMAppService.mainApp.status == .enabled ? SMAppService.mainApp.unregister() : SMAppService.mainApp.register() } catch { show(error) }
    }
    @objc private func quit() { Task { await stopRecording(); NSApp.terminate(nil) } }
}
