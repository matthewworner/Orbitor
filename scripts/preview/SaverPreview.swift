// SaverPreview — run a built .saver bundle off-screen and save PNG frames over time.
//
// Why this exists: the 2026-08-16 cinematic overhaul failed because nobody could see the output
// without driving System Settings by hand (docs/VISUAL_OVERHAUL.md). This hosts the saver's
// ScreenSaverView in a transparent, click-through window, lets it run in real time, and writes
// SCNView snapshots (3D scene + SpriteKit HUD) to disk so every visual change can be looked at.
//
// Build + run: scripts/preview/preview.sh  (see that file for arguments)

import AppKit
import ScreenSaver
import SceneKit
import SpriteKit

let args = CommandLine.arguments
guard args.count >= 3 else {
    print("usage: SaverPreview <path/to/X.saver> <outDir> [seconds=60] [every=5] [width=1920] [height=1080]")
    exit(2)
}
let saverPath = args[1]
let outDir = URL(fileURLWithPath: args[2])
let seconds = args.count > 3 ? Double(args[3])! : 60
let every = args.count > 4 ? Double(args[4])! : 5
let width = args.count > 5 ? Double(args[5])! : 1920
let height = args.count > 6 ? Double(args[6])! : 1080

try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

guard let bundle = Bundle(path: saverPath), bundle.load(),
      let saverClass = bundle.principalClass as? ScreenSaverView.Type else {
    print("❌ could not load principal class from \(saverPath)")
    exit(1)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let frame = NSRect(x: 0, y: 0, width: width, height: height)
// On-screen but fully transparent and click-through, so the Metal layer keeps rendering
// (an off-screen/occluded window gets its display link throttled) without covering the desktop.
let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
window.alphaValue = 0
window.ignoresMouseEvents = true
window.level = .normal
window.isReleasedWhenClosed = false

guard let view = saverClass.init(frame: frame, isPreview: false) else {
    print("❌ init returned nil"); exit(1)
}
window.contentView = view
window.orderBack(nil)
view.startAnimation()

func findSCNView(_ v: NSView) -> SCNView? {
    if let s = v as? SCNView { return s }
    for sub in v.subviews { if let s = findSCNView(sub) { return s } }
    return nil
}

let start = Date()
var shot = 0

func capture() {
    let t = Date().timeIntervalSince(start)
    guard let scn = findSCNView(view) else { print(String(format: "t=%5.1fs  (no SCNView yet)", t)); return }
    let image = scn.snapshot()
    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { return }
    let name = String(format: "frame_%02d_t%03d.png", shot, Int(t.rounded()))
    try? png.write(to: outDir.appendingPathComponent(name))
    print(String(format: "t=%5.1fs  %@", t, name))
    shot += 1
}

// Video mode (NVN_VIDEO_FPS=60): after the catalogue loads, step the saver's capture clock one frame at
// a time and write frame_00000.png… for `seconds`, so motion is smooth whatever a snapshot costs.
// NVN_VIDEO_HUD=0 hides the HUD (for footage that gets its own captions).
if let fps = Double(ProcessInfo.processInfo.environment["NVN_VIDEO_FPS"] ?? "") {
    let hideHUD = ProcessInfo.processInfo.environment["NVN_VIDEO_HUD"] == "0"
    // A timer, not a loop, so the main queue drains between frames and the HUD keeps updating.
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { MainActor.assumeIsolated {
        guard let scn = findSCNView(view) else { print("❌ no SCNView"); exit(1) }
        let frames = Int(seconds * fps)
        var f = 0
        Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { _ in MainActor.assumeIsolated {
            guard f < frames else { view.stopAnimation(); exit(0) }
            autoreleasepool {
                view.setValue(Double(f) / fps, forKey: "captureTime")
                if hideHUD { scn.overlaySKScene = nil }
                guard let cg = scn.snapshot().cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
                try? png?.write(to: outDir.appendingPathComponent(String(format: "frame_%05d.png", f)))
            }
            if f % 120 == 0 { print("frame \(f)/\(frames)") }
            f += 1
        } }
    } }
    app.run()
}

// First frame after setup settles, then on the interval.
DispatchQueue.main.asyncAfter(deadline: .now() + 2) { capture() }
Timer.scheduledTimer(withTimeInterval: every, repeats: true) { _ in capture() }
DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.5) {
    view.stopAnimation()
    exit(0)
}
app.run()
