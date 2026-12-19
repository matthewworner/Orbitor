import ScreenSaver
import SceneKit
import SpriteKit


class NatureVsNoiseView: ScreenSaverView, SCNSceneRendererDelegate {

    // MARK: - Properties
    private var sceneView: SCNView!
    private var scene: SCNScene!
    private var cameraNode: SCNNode!
    private var earthNode: SCNNode?
    private var starfieldNode: SCNNode?
    private var sunNode: SCNNode!
    private var sunLightNode: SCNNode!
    private var satelliteManager: SatelliteManager!
    private let swarm = SatelliteRenderer()
    private var swarmGeneration: UInt64 = .max
    private var planets: Planets?
    private var featuredLoop = Int.min
    private var featured: Planets.Body?
    private var settingsObserver: NSObjectProtocol?

    // Shared between render thread and main thread for audio + featured planet coordination
    private let stateLock = NSLock()
    private var activePlanetriseName: String?

    /// Materials whose shaders need the Sun direction every frame (Earth, atmosphere).
    private var sunAwareMaterials: [SCNMaterial] = []

    // Simulated clock: starts at the real "now" — so the day/night line and every satellite are where
    // they really are — then runs `timeScale`× faster so the swarm visibly flows.
    private let timeScale = 100.0                     // PRD: 50–500×, default 100×
    private let startJD = Astro.julianDate(Date())
    private let startMediaTime = CACurrentMediaTime()
    /// Seconds to skip into the camera loop — set only by scripts/preview to jump to a given shot.
    private let directorOffset = Double(ProcessInfo.processInfo.environment["NVN_DIRECTOR_OFFSET"] ?? "")
        ?? CameraDirector.opening
    private var simJD: Double { startJD + (now() - startMediaTime) * timeScale / 86400 }
    /// Seconds since start, set only by scripts/preview when filming video, so each frame lands on an
    /// exact time instead of whenever the snapshot happens to run. Negative = use the real clock.
    @objc var captureTime: Double = -1
    private func now() -> Double { captureTime >= 0 ? startMediaTime + captureTime : CACurrentMediaTime() }

    // MARK: - Diagnostic State
    private var isFullScreenMode: Bool = false
    private var setupComplete: Bool = false
    private var firstFrameRendered: Bool = false
    private var setupStartTime: TimeInterval = 0
    private var firstFrameTime: TimeInterval = 0

    // Audio
    private var audioController: AudioController?

    // UI
    private var hudOverlay: HUDOverlay?

    // MARK: - Initialization

    private var hasSetupScene = false

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)

        // Detect full-screen mode: not preview AND has reasonable size
        isFullScreenMode = !isPreview && frame.width > 100 && frame.height > 100

        logDiagnostics("INIT", details: [
            "frame": "\(Int(frame.width))x\(Int(frame.height))",
            "isPreview": "\(isPreview)",
            "isFullScreen": "\(isFullScreenMode)"
        ])

        // Setup immediately if we have a valid frame
        if frame.width > 0 && frame.height > 0 {
            // For full-screen, defer setup slightly to ensure view hierarchy is ready
            if isFullScreenMode {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.setupScene()
                    self?.hasSetupScene = true
                }
            } else {
                setupScene()
                hasSetupScene = true
            }
        }
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)

        // Update full-screen detection
        isFullScreenMode = !isPreview && newSize.width > 100 && newSize.height > 100

        logDiagnostics("SET_FRAME_SIZE", details: [
            "newSize": "\(Int(newSize.width))x\(Int(newSize.height))",
            "isFullScreen": "\(isFullScreenMode)"
        ])

        // Setup scene when we first get a valid size
        if !hasSetupScene && newSize.width > 0 && newSize.height > 0 {
            // For full-screen, defer setup to ensure view hierarchy is ready
            if isFullScreenMode {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    guard let self = self, !self.setupComplete else { return }
                    self.setupScene()
                    self.hasSetupScene = true
                }
            } else {
                setupScene()
                hasSetupScene = true
            }
        }

        // Update SCNView frame and attach/detach HUD if resizing between thumbnail and full-screen
        sceneView?.frame = bounds
        if setupComplete {
            syncHUDForCurrentBounds()
        }
    }

    deinit {
        if let observer = settingsObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        audioController?.stop()
    }

    override func startAnimation() {
        super.startAnimation()
        // Mirror what stopAnimation() tears down so the System Settings preview (and wallpaper
        // host) can stop/start the saver on the same view instance without leaving it as a
        // frozen frame: delegate gone → no per-tick updates; isPlaying=false → SceneKit pauses;
        // HUD timer/SatManager timer gone → no overlay or network. Restore all of them.
        sceneView?.delegate = self
        sceneView?.isPlaying = true
        hudOverlay?.startUpdateTimer()
        satelliteManager?.resumeUpdates()
        applySettings()
        audioController?.start()
    }

    override func stopAnimation() {
        // Clean up resources when screensaver is disabled
        sceneView?.isPlaying = false
        sceneView?.delegate = nil

        // Stop HUD update timer and audio engine
        hudOverlay?.stopUpdateTimer()
        audioController?.stop()

        // Pause the hourly TLE fetch — keeps the saver from doing background network + parse
        // work the user believes is off, and avoids racing the (idle) render loop.
        satelliteManager?.pauseUpdates()

        super.stopAnimation()
    }

    // MARK: - Logging

    // Diagnostic log file for debugging screensaver issues
    private func logToFile(_ message: String) {
        let logDir = NSHomeDirectory() + "/Library/Logs"
        let logPath = logDir + "/NatureVsNoise.log"
        // ponytail: sandboxed containers don't ship a Library/Logs dir, so every write here was
        // silently failing via `try?` — the log file has never actually been written since the
        // app sandbox took effect. Create the dir once; cheap no-op once it exists.
        try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)

        // ponytail: rotate at startup if the log is over 500 KB — was unbounded across months.
        // True ring buffer is overkill; screensaver log is debug-only and a launch-time cap
        // keeps the latest session.
        if !logInitialized {
            logInitialized = true
            let maxBytes = 500_000
            if let attrs = try? FileManager.default.attributesOfItem(atPath: logPath),
               let size = attrs[.size] as? Int, size > maxBytes {
                try? "".write(toFile: logPath, atomically: true, encoding: .utf8)
            }
        }

        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let logMessage = "[\(timestamp)] \(message)\n"

        if let handle = FileHandle(forWritingAtPath: logPath) {
            handle.seekToEndOfFile()
            handle.write(logMessage.data(using: .utf8)!)
            handle.closeFile()
        } else {
            try? logMessage.write(toFile: logPath, atomically: true, encoding: .utf8)
        }
    }

    /// True after the first `logToFile` call has run the startup rotation check.
    private var logInitialized = false

    // Enhanced logging with context
    private func logDiagnostics(_ context: String, details: [String: Any] = [:]) {
        var message = "[DIAG] \(context)"
        message += " | isPreview: \(isPreview)"
        message += " | isFullScreen: \(isFullScreenMode)"
        message += " | bounds: \(Int(bounds.width))x\(Int(bounds.height))"
        message += " | setupComplete: \(setupComplete)"

        for (key, value) in details {
            message += " | \(key): \(value)"
        }

        logToFile(message)
    }

    // MARK: - Scene Setup

    private func setupScene() {
        guard !setupComplete else {
            logDiagnostics("SETUP_SKIP", details: ["reason": "already_complete"])
            return
        }

        setupStartTime = Date().timeIntervalSince1970
        // Bind FeatureFlags to ScreenSaverDefaults before reading any settings
        _ = SettingsController.shared
        FeatureFlags.initializeDefaults()

        logToFile("=== SCREENSAVER INIT START ===")
        logDiagnostics("SETUP_START", details: [
            "isFullScreen": "\(isFullScreenMode)",
            "isPreview": "\(isPreview)",
            "bounds": "\(Int(bounds.width))x\(Int(bounds.height))"
        ])
        logToFile("Bundle path: \(Bundle(for: type(of: self)).bundlePath)")

        sceneView = SCNView(frame: bounds)
        sceneView.autoresizingMask = [.width, .height]
        sceneView.backgroundColor = .black
        sceneView.antialiasingMode = .multisampling4X
        sceneView.preferredFramesPerSecond = 60
        addSubview(sceneView)

        scene = SCNScene()
        sceneView.scene = scene

        setupCamera()
        sceneView.pointOfView = cameraNode

        addSun()
        addEarth()
        let planets = Planets(bundle: Bundle(for: type(of: self)))
        scene.rootNode.addChildNode(planets.node)
        self.planets = planets
        addStarfield()
        starfieldNode?.isHidden = !FeatureFlags.enableStarfield

        satelliteManager = SatelliteManager(bundle: Bundle(for: type(of: self)))
        scene.rootNode.addChildNode(swarm.node)
        logToFile("Satellite Count: \(satelliteManager.satellites.count)")

        // Only now hook up per-frame updates: the render thread starts calling the delegate as soon as
        // the view is in a window, and an early call saw a half-built scene (no Sun node, no planets —
        // it featured "no planet" for the whole first loop). Then place everything for t=0.
        sceneView.delegate = self
        renderer(sceneView, updateAtTime: CACurrentMediaTime())
        sceneView.isPlaying = true

        setupComplete = true
        logDiagnostics("SETUP_COMPLETE", details: [
            "duration": String(format: "%.3f", Date().timeIntervalSince1970 - setupStartTime)
        ])

        syncHUDForCurrentBounds()
        applySettings()

        settingsObserver = NotificationCenter.default.addObserver(
            forName: SettingsController.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.applySettings()
        }
    }

    /// Only attach the full HUD when not inside System Settings' tiny preview tile.
    private func syncHUDForCurrentBounds() {
        let shouldShowHUD = !isPreview && bounds.width >= 800 && bounds.height >= 500
        if shouldShowHUD {
            if hudOverlay == nil {
                let hud = HUDOverlay(size: bounds.size)
                hud.infoDensity = SettingsController.shared.infoDensity
                hud.timeScale = timeScale
                stateLock.lock()
                hudOverlay = hud
                stateLock.unlock()
                sceneView?.overlaySKScene = hud
            }
        } else if let existing = hudOverlay {
            stateLock.lock()
            hudOverlay = nil
            stateLock.unlock()
            existing.stopUpdateTimer()
            sceneView?.overlaySKScene = nil
        }
    }

    /// Live-apply all Screen Saver Options without requiring a process restart.
    private func applySettings() {
        guard setupComplete else { return }
        hudOverlay?.infoDensity = SettingsController.shared.infoDensity
        starfieldNode?.isHidden = !FeatureFlags.enableStarfield
        swarm.node.childNode(withName: "ISS_Orbit", recursively: false)?.isHidden = !FeatureFlags.showTrails

        if FeatureFlags.enableAudio {
            if audioController == nil {
                audioController = AudioController()
                logToFile("🔊 Audio enabled and initialized")
            } else {
                audioController?.start()
            }
        } else {
            audioController?.stop()
            audioController = nil
        }
    }

    // MARK: - Camera

    private func setupCamera() {
        cameraNode = SCNNode()
        let camera = SCNCamera()
        camera.zNear = 0.02
        camera.zFar = 6000
        camera.fieldOfView = 40

        // HDR so the Sun, sunlit limb and brightest satellites can exceed 1.0 and bloom; exposure
        // adaptation off — re-metering as the camera swings between black space and bright Earth is
        // the "exposure hunting" jitter that sank the August cinematic pass.
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.exposureOffset = 0
        camera.bloomIntensity = 0.9
        camera.bloomThreshold = 0.85
        camera.bloomBlurRadius = 14
        camera.vignettingIntensity = 0.5
        camera.vignettingPower = 0.9
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)

        // Faint cool fill so the night side keeps its shape behind the city lights.
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.color = NSColor(red: 0.018, green: 0.024, blue: 0.04, alpha: 1)
        scene.rootNode.addChildNode(ambient)
    }

    // MARK: - Sun

    private func addSun() {
        sunLightNode = SCNNode()
        sunLightNode.light = SCNLight()
        sunLightNode.light?.type = .directional
        sunLightNode.light?.color = NSColor(red: 1.0, green: 0.97, blue: 0.92, alpha: 1)
        sunLightNode.light?.intensity = 1400
        scene.rootNode.addChildNode(sunLightNode)

        // The visible Sun: a small, very bright disc far away (≈1.7× its real angular size so it
        // reads on screen) plus a soft glare sprite; HDR + bloom do the rest.
        sunNode = SCNNode()
        let disc = SCNSphere(radius: 7)
        let discMaterial = SCNMaterial()
        discMaterial.lightingModel = .constant
        discMaterial.diffuse.contents = NSColor.black
        discMaterial.emission.contents = NSColor(red: 1.0, green: 0.96, blue: 0.88, alpha: 1)
        discMaterial.emission.intensity = 14
        disc.materials = [discMaterial]
        sunNode.addChildNode(SCNNode(geometry: disc))

        let glare = SCNPlane(width: 160, height: 160)
        let glareMaterial = SCNMaterial()
        glareMaterial.lightingModel = .constant
        glareMaterial.diffuse.contents = NSColor.black
        glareMaterial.emission.contents = NSColor(red: 1.0, green: 0.9, blue: 0.75, alpha: 1)
        glareMaterial.emission.intensity = 1.4
        glareMaterial.transparent.contents = Self.glowTexture(falloff: [1, 0.22, 0.05, 0.012, 0])
        glareMaterial.blendMode = .add
        glareMaterial.writesToDepthBuffer = false
        glare.materials = [glareMaterial]
        let glareNode = SCNNode(geometry: glare)
        glareNode.constraints = [SCNBillboardConstraint()]
        sunNode.addChildNode(glareNode)
        scene.rootNode.addChildNode(sunNode)
    }

    // MARK: - Earth

    private func addEarth() {
        let textures = TextureManager.shared.loadEarthTextures()

        let earthGeometry = SCNSphere(radius: 2.0)
        earthGeometry.segmentCount = 192
        let earthMaterial = SCNMaterial()
        earthMaterial.lightingModel = .blinn
        earthMaterial.diffuse.contents = textures.day ?? NSColor(red: 0.1, green: 0.25, blue: 0.5, alpha: 1)
        earthMaterial.emission.contents = textures.night
        earthMaterial.emission.intensity = 1.6
        earthMaterial.specular.contents = NSColor(white: 0.55, alpha: 1)
        earthMaterial.shininess = 30
        PlanetFactory.applyHighQualityFiltering(to: earthMaterial)
        earthMaterial.shaderModifiers = [.surface: Self.earthSurfaceShader]
        earthGeometry.materials = [earthMaterial]
        sunAwareMaterials.append(earthMaterial)

        let earth = SCNNode(geometry: earthGeometry)
        earth.name = "Earth"
        scene.rootNode.addChildNode(earth)
        earthNode = earth

        // Clouds: lit white over black, screen-blended — they brighten the day side and vanish on the
        // night side, without the old transparent-shell trick that greyed the whole globe.
        if let cloudTexture = textures.clouds {
            let cloudGeometry = SCNSphere(radius: 2.012)
            cloudGeometry.segmentCount = 128
            let cloudMaterial = SCNMaterial()
            cloudMaterial.lightingModel = .lambert
            cloudMaterial.diffuse.contents = cloudTexture
            cloudMaterial.blendMode = .screen
            cloudMaterial.writesToDepthBuffer = false
            PlanetFactory.applyHighQualityFiltering(to: cloudMaterial)
            cloudGeometry.materials = [cloudMaterial]
            let clouds = SCNNode(geometry: cloudGeometry)
            clouds.name = "Earth_Clouds"
            clouds.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 1800)))  // weather drift
            earth.addChildNode(clouds)
        }

        // Atmosphere: a shell whose shader integrates a thin exponential haze along each view ray, so
        // the glow hugs the limb, turns orange along the terminator, and flares when backlit.
        let atmosphereGeometry = SCNSphere(radius: 2.12)
        atmosphereGeometry.segmentCount = 128
        let atmosphereMaterial = SCNMaterial()
        atmosphereMaterial.lightingModel = .constant
        atmosphereMaterial.blendMode = .add
        atmosphereMaterial.writesToDepthBuffer = false
        atmosphereMaterial.shaderModifiers = [.fragment: Self.atmosphereShader]
        atmosphereGeometry.materials = [atmosphereMaterial]
        sunAwareMaterials.append(atmosphereMaterial)
        earth.addChildNode(SCNNode(geometry: atmosphereGeometry))
    }

    /// City lights only on the night side, fading in through twilight; sun glint only on water (the
    /// day map's oceans are where blue clearly beats red — no separate specular map is bundled).
    private static let earthSurfaceShader = """
    #pragma arguments
    float3 sunDir;
    #pragma body
    float3 L = normalize((scn_frame.viewTransform * float4(sunDir, 0.0)).xyz);
    float ndl = dot(_surface.normal, L);
    _surface.emission.rgb *= smoothstep(0.10, -0.15, ndl);
    float water = smoothstep(0.03, 0.12, _surface.diffuse.b - _surface.diffuse.r);
    _surface.specular.rgb *= water;
    """

    /// View space throughout. b = how close the view ray passes to Earth's centre, in Earth radii.
    private static let atmosphereShader = """
    #pragma arguments
    float3 sunDir;
    #pragma body
    float3 c = (scn_node.modelViewTransform * float4(0.0, 0.0, 0.0, 1.0)).xyz;
    float3 v = normalize(_surface.position);
    float3 closest = v * dot(c, v) - c;
    float b = length(closest) / 2.0;
    float h = b - 1.0;
    float glow = h > 0.0 ? exp(-h / 0.011) : 0.12 * pow(saturate(b), 12.0);
    float3 L = normalize((scn_frame.viewTransform * float4(sunDir, 0.0)).xyz);
    float3 n = h > 0.0 ? normalize(closest) : normalize(_surface.normal);
    float mu = dot(n, L);
    float day = smoothstep(-0.20, 0.30, mu);
    float dusk = exp(-(mu * mu) / 0.02);
    // Forward scattering (looking toward the Sun) brightens the limb itself, not the haze over the disc.
    float back = h > 0.0 ? pow(saturate(dot(v, L)), 8.0) : 0.0;
    float3 col = float3(0.30, 0.58, 1.0) * day + float3(1.0, 0.42, 0.14) * dusk * (0.4 + 2.0 * back);
    _output.color = float4(col * glow * (1.2 + 3.0 * back), 1.0);
    """

    // MARK: - Starfield

    private func addStarfield() {
        // One particle system: random sphere-surface distribution, one-time birth burst, per-particle
        // twinkle via a property controller (desynced by jittered lifespans).
        let stars = SCNParticleSystem()
        stars.emitterShape = SCNSphere(radius: 4000)
        stars.birthLocation = .surface
        stars.loops = false
        stars.emissionDuration = 1
        stars.birthRate = 6000
        stars.particleLifeSpan = 1_000_000
        stars.particleLifeSpanVariation = 200_000
        stars.particleSize = 2.6
        stars.particleSizeVariation = 2.2
        stars.particleColor = NSColor(white: 0.85, alpha: 1)
        stars.particleColorVariation = SCNVector4(0.1, 0.15, 0.25, 0)
        stars.particleIntensity = 0.7
        stars.particleIntensityVariation = 0.6
        stars.particleImage = Self.glowTexture(falloff: [1, 0.6, 0.15, 0])
        stars.blendMode = .additive
        stars.isAffectedByGravity = false
        stars.sortingMode = .none

        let twinkle = CAKeyframeAnimation(keyPath: "opacity")
        twinkle.values = [1.0, 0.45, 1.0]
        twinkle.keyTimes = [0, 0.5, 1]
        twinkle.duration = 3.0
        twinkle.repeatCount = .greatestFiniteMagnitude
        stars.propertyControllers = [.opacity: SCNParticlePropertyController(animation: twinkle)]

        let starContainer = SCNNode()
        starContainer.name = "Starfield"
        starContainer.addParticleSystem(stars)
        scene.rootNode.addChildNode(starContainer)
        starfieldNode = starContainer
    }

    /// White radial falloff; `falloff` gives alpha at evenly spaced radii from centre to edge.
    private static func glowTexture(falloff: [CGFloat]) -> NSImage {
        let size = NSSize(width: 128, height: 128)
        let image = NSImage(size: size)
        image.lockFocus()
        let center = NSPoint(x: size.width / 2, y: size.height / 2)
        let colors = falloff.map { NSColor(white: 1, alpha: $0) }
        var locations = falloff.indices.map { CGFloat($0) / CGFloat(falloff.count - 1) }
        NSGradient(colors: colors, atLocations: &locations, colorSpace: .deviceRGB)?
            .draw(fromCenter: center, radius: 0, toCenter: center, radius: size.width / 2, options: [])
        image.unlockFocus()
        return image
    }

    // MARK: - Animation

    override func animateOneFrame() {
        if !firstFrameRendered, sceneView != nil {
            firstFrameRendered = true
            firstFrameTime = Date().timeIntervalSince1970
            logDiagnostics("FIRST_FRAME", details: [
                "setupDuration": String(format: "%.3f", firstFrameTime - setupStartTime)
            ])
        }
        guard setupComplete, let manager = satelliteManager else { return }

        // Rebuild the swarm when the catalog changes (launch, hourly refresh) or once the shader's
        // float clock has run two simulated days — keeps per-vertex precision well under a pixel.
        let jd = simJD
        if manager.catalogGeneration != swarmGeneration || jd - swarm.referenceJD > 2 {
            swarmGeneration = manager.catalogGeneration
            // The render thread sets the swarm's uniforms every frame; hold SceneKit's lock so it
            // never sees a half-swapped geometry/material set.
            SCNTransaction.lock()
            swarm.rebuild(manager.satellites, classify: manager.classifySatellite, referenceJD: jd,
                          pixelScale: window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
            swarm.node.childNode(withName: "ISS_Orbit", recursively: false)?.isHidden = !FeatureFlags.showTrails
            SCNTransaction.unlock()
            logToFile("Swarm rebuilt: \(swarm.renderedCount) objects")
        }

        stateLock.lock()
        let activePlanet = activePlanetriseName
        stateLock.unlock()
        audioController?.update(activePlanetName: activePlanet)

        if let hud = hudOverlay {
            hud.updateCensus(manager.census)
            hud.simDate = Date(timeIntervalSince1970: (jd - 2440587.5) * 86400)
            hud.catalogDate = manager.catalogDate
            hud.isUsingBundledCatalog = manager.isUsingBundledCatalog
            if let iss = swarm.iss {
                let t = iss.telemetry(at: swarm.simSeconds(at: jd))
                hud.updateCamera(altitude: t.altitudeKm, velocity: t.speedKmS)
                hud.updateFocus(name: "ISS", inclination: iss.inclination * 180 / .pi)
            }
        }
    }

    // MARK: - SCNSceneRendererDelegate

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let jd = simJD
        let sun = Astro.scene(Astro.sunDirectionECI(jd: jd))
        let sunF = SIMD3<Float>(sun)

        // Earth turns at sidereal rate under the inertial (ECI) frame the satellites live in.
        // +π/2 because SCNSphere maps longitude 0 to +Z (measured with the preview harness).
        earthNode?.simdEulerAngles = SIMD3(0, Float(Astro.gmst(jd: jd) + .pi / 2), 0)

        sunNode.simdPosition = sunF * 900
        sunLightNode.simdPosition = sunF * 50
        sunLightNode.simdLook(at: .zero)
        let sunVector = SCNVector3(sunF.x, sunF.y, sunF.z)
        for m in sunAwareMaterials { m.setValue(sunVector, forKey: "sunDir") }

        swarm.update(simJD: jd, sun: sunF)
        planets?.update(jd: jd)

        let t = now() - startMediaTime + directorOffset
        var sky = CameraDirector.Sky(sun: sun)
        let loop = Int((t / CameraDirector.loopLength).rounded(.down))
        if loop != featuredLoop {                // a new planet each loop, picked away from its shot
            featuredLoop = loop
            featured = planets?.featured(loop: loop, sun: sun)
            if let f = featured {
                let d = SIMD3<Double>(f.node.simdPosition)
                logToFile(String(format: "Featured planet: %@ at %.0f units, %.0f° from the Sun", f.node.name ?? "?",
                                 simd_length(d), acos(simd_dot(simd_normalize(d), sun)) * 180 / .pi))
            }
        }
        if let featured {
            sky.planet = SIMD3<Double>(featured.node.simdPosition)
            sky.planetRadius = featured.framingRadius
        }
        let pose = CameraDirector.pose(at: t, sky: sky)
        cameraNode.simdPosition = SIMD3<Float>(pose.eye)
        cameraNode.simdLook(at: SIMD3<Float>(pose.target), up: SIMD3<Float>(pose.up), localFront: SIMD3(0, 0, -1))
        cameraNode.camera?.fieldOfView = pose.fov

        // Track when the planetrise shot (shot index 2) is framing the featured world for audio fade-in
        let shotIndex = Int(t / CameraDirector.shotLength) % CameraDirector.shots.count
        let planetInShot = (shotIndex == 2) ? featured?.node.name : nil
        stateLock.lock()
        activePlanetriseName = planetInShot
        stateLock.unlock()

        // Project 3D targets into pure 2D coordinates here, then hand off to SpriteKit on main.
        stateLock.lock()
        let currentHUD = hudOverlay
        stateLock.unlock()
        if let hud = currentHUD {
            let size = hud.threadSafeSize
            let viewport = renderer.currentViewport
            guard size.width > 1, size.height > 1, viewport.width > 1, viewport.height > 1 else { return }

            let forward = simd_normalize(pose.target - pose.eye)
            let right = simd_normalize(simd_cross(forward, pose.up))
            // The live SCNView projects into its own points (= the HUD's); an offscreen renderer (a
            // snapshot) projects into its viewport's pixels, so scale those down.
            let sx = renderer is SCNView ? 1 : size.width / viewport.width
            let sy = renderer is SCNView ? 1 : size.height / viewport.height
            func toHUD(_ v: SCNVector3) -> CGPoint { CGPoint(x: v.x * sx, y: v.y * sy) }
            func project(_ p: SIMD3<Double>) -> CGPoint? {
                guard simd_dot(p - pose.eye, forward) > 0, !Astro.hiddenByEarth(p, from: pose.eye) else { return nil }
                return toHUD(renderer.projectPoint(SCNVector3(p.x, p.y, p.z)))
            }

            let screenRect = CGRect(origin: .zero, size: size)
            let geoRadius = Astro.geostationaryRadiusKm * Astro.sceneUnitsPerKm
            var geoSamples: [SceneLabels.Frame.RingSample] = []
            var visibleGeoCount = 0
            for a in stride(from: 0.0, to: 2 * Double.pi, by: Double.pi / 36) {
                if let p = project(Astro.scene(SIMD3(cos(a), sin(a), 0)) * geoRadius) {
                    geoSamples.append(.init(angle: a, point: p))
                    if screenRect.contains(p) { visibleGeoCount += 1 }
                }
            }
            // Hide the GEO belt callout during tight telephoto planetrise shots where the ring
            // doesn't read as a continuous belt across the sky.
            let showGeoBelt = pose.fov >= 32 && visibleGeoCount >= 4

            let planetSamples = planets?.bodies.compactMap { b -> SceneLabels.Frame.PlanetSample? in
                let c3 = SIMD3<Double>(b.node.simdPosition)
                guard let c2 = project(c3) else { return nil }
                let e2 = project(c3 + right * b.framingRadius) ?? c2
                let radius = hypot(e2.x - c2.x, e2.y - c2.y)
                let dist = SceneLabels.distance(b.distanceKm(at: jd))
                return SceneLabels.Frame.PlanetSample(
                    name: b.node.name ?? "",
                    distanceText: "\(dist) AWAY · TRUE DIRECTION, SHOWN CLOSER",
                    center: c2,
                    radius: radius
                )
            } ?? []

            let issPoint = swarm.iss.flatMap { project($0.position(at: swarm.simSeconds(at: jd))) }
            let earth = toHUD(renderer.projectPoint(SCNVector3(0, 0, 0)))

            hud.submitSceneLabels(SceneLabels.Frame(
                size: size,
                earth: earth,
                iss: issPoint,
                geoSamples: geoSamples,
                showGeoBelt: showGeoBelt,
                planets: planetSamples
            ))
        }
    }

    override var hasConfigureSheet: Bool {
        return true
    }

    override var configureSheet: NSWindow? {
        return SettingsController.shared.makeConfigureSheet()
    }
}

// MARK: - Camera Director

/// A loop of slow, composed shots, cross-faded into each other. A pure function of (time, Sun
/// direction): no SCNActions, no cuts, nothing to drift or jitter. Shots are placed relative to
/// the Sun so the framing always has a lit side, a terminator, and night-side city lights.
enum CameraDirector {
    struct Pose { var eye: SIMD3<Double>; var target: SIMD3<Double>; var fov: Double; var up = SIMD3<Double>(0, 1, 0) }

    static let shotLength = 50.0
    static let blendLength = 14.0
    static var loopLength: Double { shotLength * Double(shots.count) }
    /// Where a session starts: 8 s on the wide view of the whole swarm, then the swoop into shot 1.
    static var opening: Double { loopLength - blendLength - 8 }

    struct Sky {
        var sun: SIMD3<Double>
        var sunAz: Double { atan2(-sun.z, sun.x) }
        var planet = SIMD3<Double>(200, 0, 0)    // featured planet's position, scene units
        var planetRadius = 5.0                   // including rings
    }

    /// Point at radius `r` around Earth: azimuth `az` east of the subsolar meridian, elevation `el`
    /// above the equator (radians).
    static func around(_ sunAz: Double, az: Double, el: Double, r: Double) -> SIMD3<Double> {
        let a = sunAz + az
        return SIMD3(cos(el) * cos(a), sin(el), -cos(el) * sin(a)) * r
    }

    /// Point at radius `r` on the great circle through the Sun and due east, `phi` radians from the
    /// Sun (negative = toward the dawn side). Keeps the Sun exactly in the plane of travel.
    static func sunPlane(_ sun: SIMD3<Double>, phi: Double, r: Double) -> SIMD3<Double> {
        let east = simd_normalize(simd_cross(SIMD3(0, 1, 0), sun))
        return (sun * cos(phi) + east * sin(phi)) * r
    }

    /// Each shot gets its local clock `u` in 0...shotLength+blendLength and the sky.
    static let shots: [(_ u: Double, _ sky: Sky) -> Pose] = [
        // Dusk terminator: day, night and the swarm streaming across both; orbiting and pushing in.
        { u, sky in Pose(eye: around(sky.sunAz, az: 1.50 + 0.010 * u, el: 0.30 - 0.0015 * u, r: 9.6 - 0.028 * u),
                         target: around(sky.sunAz, az: 1.50 + 0.010 * u - 0.9, el: 0.0, r: 0.9), fov: 40) },
        // Sunrise, low over the night side. Horizon dip from r=3.05 is 49°, so starting 145° from the
        // Sun puts it ~6° below the limb; the drift lifts it over the horizon about halfway through.
        { u, sky in
            let phi = -2.53 + 0.0032 * u
            let eye = sunPlane(sky.sun, phi: phi, r: 3.05)
            return Pose(eye: eye, target: sunPlane(sky.sun, phi: phi + 0.95, r: 2.35), fov: 55, up: simd_normalize(eye))
        },
        // Planetrise: this loop's planet hanging over Earth's limb with the swarm between them, on a
        // long lens from behind Earth. The slow push-in slides the swarm against the planet.
        { u, sky in
            let p = simd_normalize(sky.planet)
            let up = simd_normalize(SIMD3<Double>(0, 1, 0) - p * p.y)        // planet above Earth on screen
            let f = min(24, max(9, asin(sky.planetRadius / simd_length(sky.planet)) * 180 / .pi * 9)) * .pi / 180
            let r = 10.5 - 0.03 * u
            let gap = asin(2 / r) + 0.33 * f                                  // Earth centre → planet, seen from the eye
            var beta = gap, eye = SIMD3<Double>.zero, q = p
            for _ in 0..<3 {                                                  // settle the eye's parallax on the planet
                eye = (up * sin(beta) - p * cos(beta)) * r
                q = simd_normalize(sky.planet - eye)
                beta += gap - acos(min(1, simd_dot(-eye / r, q)))
            }
            let toEarth = -eye / r
            let across = simd_normalize(q - toEarth * simd_dot(q, toEarth))
            let view = toEarth * cos(gap - 0.12 * f) + across * sin(gap - 0.12 * f)
            return Pose(eye: eye, target: eye + view * 20, fov: f * 180 / .pi, up: across)
        },
        // Over the pole: the orbital shells' structure as Earth turns beneath.
        { u, sky in Pose(eye: around(sky.sunAz, az: 0.9 + 0.006 * u, el: 1.05, r: 9.5),
                         target: .zero, fov: 44) },
        // Pull back: LEO cloud, the navigation shells, the geostationary ring.
        { u, sky in Pose(eye: around(sky.sunAz, az: 2.05 + 0.005 * u, el: 0.36, r: 36),
                         target: .zero, fov: 40) },
    ]

    static func pose(at t: Double, sky: Sky) -> Pose {
        let k = Int(t / shotLength)
        let u = t - Double(k) * shotLength                // 0..<shotLength
        let current = shots[k % shots.count](u + blendLength, sky)
        let into = u - (shotLength - blendLength)
        guard into > 0 else { return current }
        let next = shots[(k + 1) % shots.count](into, sky)
        let w = into / blendLength
        return mix(current, next, w * w * w * (w * (w * 6 - 15) + 10))   // smootherstep
    }

    /// Eye travels on a sphere (slerp direction, log-lerp radius) so blends swing around Earth
    /// rather than cutting through it.
    static func mix(_ a: Pose, _ b: Pose, _ w: Double) -> Pose {
        let ra = simd_length(a.eye), rb = simd_length(b.eye)
        let r = exp(log(ra) + (log(rb) - log(ra)) * w)
        let da = a.eye / ra, db = b.eye / rb
        let theta = acos(max(-1, min(1, simd_dot(da, db))))
        let d = theta < 1e-4 ? da : (da * sin((1 - w) * theta) + db * sin(w * theta)) / sin(theta)
        return Pose(eye: d * r, target: a.target + (b.target - a.target) * w, fov: a.fov + (b.fov - a.fov) * w,
                    up: simd_normalize(a.up + (b.up - a.up) * w))
    }
}
