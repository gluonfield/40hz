import AppKit
import AVFoundation
import CoreGraphics
import MetalKit

private let targetRefresh = 120.0
private var savedMode: CGDisplayMode?
private let verifyMode = CommandLine.arguments.contains("--verify")

@main
struct FortyHzApp {
    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            let check = checkStimulus()
            guard check.bursts == 40 else {
                fputs("expected 40 clicks, got \(check.bursts)\n", stderr)
                exit(1)
            }
            guard check.brightCount == 80 && check.darkCount == 40 else {
                fputs("bad frame pattern \(check.brightCount) \(check.darkCount)\n", stderr)
                exit(1)
            }
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 640, height: 460),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )
    let status = NSTextField(wrappingLabelWithString: "")
    let fullScreenBox = NSButton(checkboxWithTitle: "Full screen", target: nil, action: nil)
    let volume = NSSlider(value: 0.4, minValue: 0.05, maxValue: 1, target: nil, action: nil)
    let startButton = NSButton(title: "Start", target: nil, action: nil)
    let strobe = StrobeView()
    let audio = ClickPlayer()
    var keyMonitor: Any?
    var running = false
    var refreshBefore = 0.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        fullScreenBox.state = .on
        buildWindow()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 && self?.running == true {
                self?.stop(nil)
                return nil
            }
            return event
        }
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        refreshBefore = CGDisplayCopyDisplayMode(CGMainDisplayID())?.refreshRate ?? 0
        guard verifyMode else {
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.start(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                self?.finishVerify()
            }
        }
    }

    func finishVerify() {
        let fps = strobe.lastFramesPerSecond
        let audioOn = audio.running
        let during = CGDisplayCopyDisplayMode(CGMainDisplayID())?.refreshRate ?? 0
        let lights = strobe.presentedBright
        halt(rebuild: false)
        let after = CGDisplayCopyDisplayMode(CGMainDisplayID())?.refreshRate ?? 0
        let sawBright = lights.contains(true)
        let sawDark = lights.contains(false)
        let pixels = strobe.readback
        let pixelBright = pixels.contains { $0 > 200 }
        let pixelDark = pixels.contains { $0 < 40 }
        let fpsOk = fps >= 100 && fps <= 144
        let restored = abs(after - refreshBefore) < 0.5
        let ok = fpsOk && audioOn && sawBright && sawDark && pixelBright && pixelDark && abs(during - 120) < 0.5 && restored
        let pattern = lights.map { $0 ? "1" : "0" }.joined()
        let pixelText = pixels.map(String.init).joined(separator: ",")
        let line = String(
            format: "verify fps=%.1f audio=%@ before=%.2f during=%.2f after=%.2f pattern=%@ pixels=%@ ok=%@\n",
            fps,
            audioOn ? "yes" : "no",
            refreshBefore,
            during,
            after,
            pattern,
            pixelText,
            ok ? "yes" : "no"
        )
        FileHandle.standardError.write(Data(line.utf8))
        exit(ok ? 0 : 1)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        halt(rebuild: false)
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    func windowWillClose(_ notification: Notification) {
        halt(rebuild: false)
    }

    func applicationWillTerminate(_ notification: Notification) {
        restoreDisplay()
        CGRestorePermanentDisplayConfiguration()
    }

    @objc func start(_ sender: Any?) {
        guard !running else {
            return
        }
        let display = CGMainDisplayID()
        guard let current = CGDisplayCopyDisplayMode(display) else {
            status.stringValue = "Could not read the current display mode."
            return
        }
        guard let locked = mode(matching: current, refresh: targetRefresh) else {
            status.stringValue = "No 120 Hz mode for this resolution."
            return
        }
        savedMode = current
        let error = CGDisplaySetDisplayMode(display, locked, nil)
        guard error == .success else {
            savedMode = nil
            status.stringValue = "Could not set 120 Hz (\(error.rawValue))."
            return
        }
        running = true
        strobe.captureReadback = verifyMode
        strobe.playing = true
        window.contentView = strobe
        strobe.isPaused = false
        audio.volume = Float(volume.doubleValue)
        audio.start()
        if audio.running {
            window.title = "40 Hz"
        } else {
            window.title = "40 Hz · no audio"
        }
        if fullScreenBox.state == .on {
            if let screen = window.screen ?? NSScreen.main {
                strobe.enterFullScreenMode(screen, withOptions: nil)
            }
        }
        NSCursor.hide()
    }

    @objc func stop(_ sender: Any?) {
        halt(rebuild: true)
    }

    func halt(rebuild: Bool) {
        guard running else {
            restoreDisplay()
            return
        }
        running = false
        strobe.playing = false
        strobe.isPaused = true
        audio.stop()
        if strobe.isInFullScreenMode {
            strobe.exitFullScreenMode()
        }
        NSCursor.unhide()
        let measured = strobe.lastFramesPerSecond
        restoreDisplay()
        guard rebuild else {
            return
        }
        buildWindow()
        if measured > 0 {
            status.stringValue = String(format: "Stopped. The screen was drawing at %.0f frames per second. Refresh rate restored.", measured)
        } else {
            status.stringValue = "Stopped. Refresh rate restored."
        }
        window.makeKeyAndOrderFront(nil)
    }

    func restoreDisplay() {
        let display = CGMainDisplayID()
        guard let saved = savedMode else {
            return
        }
        let now = CGDisplayCopyDisplayMode(display)
        if now?.ioDisplayModeID != saved.ioDisplayModeID {
            CGDisplaySetDisplayMode(display, saved, nil)
        }
        savedMode = nil
    }

    func installMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        menu.addItem(appItem)
        let appMenu = NSMenu()
        let stopItem = NSMenuItem(title: "Stop", action: #selector(stop(_:)), keyEquivalent: ".")
        stopItem.keyEquivalentModifierMask = [.command]
        stopItem.target = self
        appMenu.addItem(stopItem)
        appMenu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        NSApp.mainMenu = menu
    }

    func buildWindow() {
        let title = NSTextField(labelWithString: "40 Hz")
        title.font = NSFont.systemFont(ofSize: 22, weight: .medium)
        let warning = NSTextField(wrappingLabelWithString: "The screen flashes white and black, and a sharp tick plays in both ears. Skip this if flicker, a seizure, or migraine aura has been a problem. Esc stops it.")
        warning.preferredMaxLayoutWidth = 560
        let detail = NSTextField(wrappingLabelWithString: "Start sets this screen to 120 Hz and plays two bright frames and one dark frame. Stop puts the previous refresh rate back. Quitting the app, or a restart, puts it back as well.")
        detail.preferredMaxLayoutWidth = 560
        let volumeLabel = NSTextField(labelWithString: "Tick volume")
        volume.minValue = 0.05
        volume.maxValue = 1
        if volume.doubleValue < 0.05 {
            volume.doubleValue = 0.4
        }
        volume.controlSize = .large
        startButton.title = "Start"
        startButton.bezelStyle = .rounded
        startButton.target = self
        startButton.action = #selector(start(_:))
        startButton.keyEquivalent = "\r"
        status.preferredMaxLayoutWidth = 560
        status.stringValue = currentRefreshText()
        let stack = NSStackView(views: [title, warning, detail, fullScreenBox, volumeLabel, volume, startButton, status])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 28, left: 28, bottom: 28, right: 28)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        window.contentView = root
        window.title = "40 Hz"
        window.setContentSize(NSSize(width: 640, height: 460))
        let guide = root.layoutMarginsGuide
        stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor).isActive = true
        stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor).isActive = true
        stack.topAnchor.constraint(equalTo: guide.topAnchor).isActive = true
    }

    func currentRefreshText() -> String {
        let mode = CGDisplayCopyDisplayMode(CGMainDisplayID())
        let hz = mode?.refreshRate ?? 0
        return String(format: "Current refresh rate: %.0f Hz.", hz)
    }

    func mode(matching current: CGDisplayMode, refresh: Double) -> CGDisplayMode? {
        let display = CGMainDisplayID()
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] else {
            return nil
        }
        return modes.first { candidate in
            candidate.pixelWidth == current.pixelWidth
                && candidate.pixelHeight == current.pixelHeight
                && abs(candidate.refreshRate - refresh) < 0.2
        }
    }
}

final class StrobeView: MTKView, MTKViewDelegate {
    var playing = false
    var lastFramesPerSecond = 0.0
    var captureReadback = false
    var presentedBright: [Bool] = []
    var readback: [Int] = []
    private var frameIndex = 0
    private var sampleFrames = 0
    private var windowStart = CACurrentMediaTime()
    private let queue: MTLCommandQueue?

    init() {
        let device = MTLCreateSystemDefaultDevice()
        self.queue = device?.makeCommandQueue()
        super.init(frame: .zero, device: device)
        self.delegate = self
        self.preferredFramesPerSecond = 120
        self.enableSetNeedsDisplay = false
        self.isPaused = true
        self.framebufferOnly = false
        self.colorPixelFormat = .bgra8Unorm
        self.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    }

    required init(coder: NSCoder) {
        fatalError("unused")
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    }

    func draw(in view: MTKView) {
        guard playing else {
            return
        }
        guard let descriptor = currentRenderPassDescriptor else {
            return
        }
        guard let drawable = currentDrawable else {
            return
        }
        let bright = isBrightFrame(frameIndex)
        if presentedBright.count < 12 {
            presentedBright.append(bright)
        }
        let level = bright ? 1.0 : 0.0
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = MTLClearColor(red: level, green: level, blue: level, alpha: 1)
        guard let buffer = queue?.makeCommandBuffer() else {
            return
        }
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }
        frameIndex += 1
        sampleFrames += 1
        let now = CACurrentMediaTime()
        let elapsed = now - windowStart
        if elapsed >= 0.5 {
            lastFramesPerSecond = Double(sampleFrames) / elapsed
            sampleFrames = 0
            windowStart = now
            DispatchQueue.main.async { [weak self] in
                guard let self else {
                    return
                }
                self.window?.title = String(format: "40 Hz · %.0f fps", self.lastFramesPerSecond)
            }
        }
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
        guard captureReadback && readback.count < 6 else {
            return
        }
        buffer.waitUntilCompleted()
        let texture = drawable.texture
        var pixel = [UInt8](repeating: 0, count: 4)
        let x = texture.width / 2
        let y = texture.height / 2
        let region = MTLRegion(origin: MTLOrigin(x: x, y: y, z: 0), size: MTLSize(width: 1, height: 1, depth: 1))
        texture.getBytes(&pixel, bytesPerRow: 4, from: region, mipmapLevel: 0)
        readback.append(Int(pixel[0]))
    }
}

final class ClickPlayer {
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    var volume: Float = 0.4
    var running = false
    private var attached = false

    func start() {
        let buffer = makeClickBuffer(sampleRate: 48_000, seconds: 2)
        if !attached {
            engine.attach(player)
            attached = true
        }
        do {
            engine.disconnectNodeOutput(player)
            try engine.connectNode(player, to: engine.mainMixerNode, format: buffer.format)
            player.volume = volume
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            try engine.start()
            try player.playAudio()
            running = true
        } catch {
            running = false
        }
    }

    func stop() {
        player.stop()
        engine.stop()
        running = false
    }
}
