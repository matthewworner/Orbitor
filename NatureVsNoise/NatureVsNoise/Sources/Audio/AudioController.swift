import AVFoundation
import SceneKit

/// Manages optional audio playback for bundled planetary recordings (currently NASA/JPL Cassini
/// Saturn radio emissions). Only layers backed by real bundled files are attached to the engine.
final class AudioController {

    private let engine = AVAudioEngine()
    private let mixer = AVAudioMixerNode()
    private var planetLayers: [String: AudioLayer] = [:]
    private var isEngineRunning = false

    init() {
        setupEngine()
    }

    deinit {
        stop()
    }

    private func setupEngine() {
        engine.attach(mixer)
        engine.connect(mixer, to: engine.outputNode, format: nil)

        for planet in ["Mercury", "Venus", "Earth", "Mars", "Jupiter", "Saturn", "Uranus", "Neptune"] {
            let resourceName = "planet_\(planet.lowercased())"
            guard let url = bundleURL(for: resourceName) else { continue }
            do {
                let file = try AVAudioFile(forReading: url)
                guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                    frameCapacity: AVAudioFrameCount(file.length)) else { continue }
                try file.read(into: buffer)
                let layer = AudioLayer(name: resourceName, buffer: buffer)
                engine.attach(layer.player)
                engine.connect(layer.player, to: mixer, format: file.processingFormat)
                layer.player.volume = 0.0
                planetLayers[planet] = layer
            } catch {
                #if DEBUG
                print("⚠️ AudioController: Failed to load \(resourceName): \(error)")
                #endif
            }
        }

        start()
    }

    /// Start (or resume) audio playback if at least one bundled layer exists.
    func start() {
        guard !isEngineRunning, !planetLayers.isEmpty else { return }
        do {
            try engine.start()
            for layer in planetLayers.values {
                layer.player.stop()
                layer.player.scheduleBuffer(layer.buffer, at: nil, options: .loops, completionHandler: nil)
                layer.player.play()
            }
            isEngineRunning = true
        } catch {
            #if DEBUG
            print("❌ AudioController: Failed to start engine: \(error)")
            #endif
        }
    }

    /// Stop audio playback and release hardware resources (called on `stopAnimation()`).
    func stop() {
        guard isEngineRunning else { return }
        for layer in planetLayers.values {
            layer.player.stop()
            layer.player.volume = 0.0
        }
        engine.stop()
        isEngineRunning = false
    }

    /// Crossfade the active planet layer in when that planet is featured in view.
    func update(activePlanetName: String?) {
        guard isEngineRunning else { return }
        for (name, layer) in planetLayers {
            let targetVol: Float = (name == activePlanetName) ? 0.55 : 0.0
            let current = layer.player.volume
            if abs(current - targetVol) > 0.002 {
                layer.player.volume = current + (targetVol - current) * 0.03
            } else if current != targetVol {
                layer.player.volume = targetVol
            }
        }
    }

    private func bundleURL(for name: String) -> URL? {
        let bundle = Bundle(for: type(of: self))
        for ext in ["mp3", "wav", "m4a"] {
            if let url = bundle.url(forResource: name, withExtension: ext) { return url }
            if let path = bundle.path(forResource: name, ofType: ext, inDirectory: "Audio") {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }
}

private final class AudioLayer {
    let name: String
    let player = AVAudioPlayerNode()
    let buffer: AVAudioPCMBuffer

    init(name: String, buffer: AVAudioPCMBuffer) {
        self.name = name
        self.buffer = buffer
    }
}
