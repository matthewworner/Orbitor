import SpriteKit
import AppKit

/// Head-Up Display for the screensaver — "Astra" Mission Control redesign.
///
/// Layout (corner-anchored over the live 3D scene):
///   • top-left      mission title + simulated UTC clock + 100× SPEED pill + version/catalogue age
///   • top-right     telemetry dashboard (total + ACTIVE / DEBRIS | EST. POSITION) — `StatsPanel`
///   • bottom-left   live ISS telemetry (NAME / ALT / VEL / INCL)
///   • bottom-right  classification legend (live counts + plain-English descriptions)
///   • bottom        gradient scrim + centered ambient ticker + 2-line honest scale/tracking footer
///   • scene layer   thread-safe `SceneLabels` pinned to ISS, GEO belt, Moon & planets with HUD exclusion
class HUDOverlay: SKScene {

    // MARK: - UI Components

    private var backgroundLayer: SKNode!
    private var bottomScrim: SKSpriteNode!
    private var statsPanel: StatsPanel!               // top-right telemetry dashboard
    private var focusPanel: ContextualFocusPanel!     // bottom-left
    private var legendPanel: ClassificationLegend!     // bottom-right
    private var infoCard: InfoCardView!               // contextual dossier
    private var factOverlay: FactOverlay!
    private var gridOverlay: SKShapeNode!
    private var scanline: SKShapeNode!
    private var ambientTicker: AmbientTicker!

    // Top-left mission cluster
    private var missionPanel: GlassPanel!
    private var clockLabel: SKLabelNode!
    private var trackingDot: SKShapeNode!
    private var speedLabel: SKLabelNode!
    private var osFooter: SKLabelNode!
    private var footerStrip: SKLabelNode!
    private var footerScale: SKLabelNode!

    /// Names pinned to the ISS, the geostationary belt, the Moon and the planets.
    /// Created in `setupUI()` after bundled fonts are registered; updated on main via `submitSceneLabels(_:)`.
    private(set) var sceneLabels: SceneLabels!

    // Lock-protected slot for coalescing render-thread label frames onto the main thread, plus a
    // thread-safe mirror of `size` so SceneKit's render thread never reads `SKScene.size` directly.
    private let labelLock = NSLock()
    private var pendingLabelFrame: SceneLabels.Frame?
    private var labelFlushScheduled = false
    private var cachedSceneSize: CGSize = .zero

    /// Thread-safe HUD size mirror for the SceneKit render thread.
    var threadSafeSize: CGSize {
        labelLock.lock()
        let s = cachedSceneSize
        labelLock.unlock()
        return s
    }

    /// The moment the scene shows (the view's simulated clock), how fast it runs, and catalogue provenance.
    var simDate = Date()
    var timeScale: Double = 100 { didSet { speedLabel?.text = String(format: "%.0f× SPEED", timeScale) } }
    var catalogDate: Date?
    var isUsingBundledCatalog: Bool = true

    // Settings
    var infoDensity: InfoDensity = .moderate {
        didSet { updateVisibility() }
    }

    // Update timer
    private var updateTimer: Timer?
    private let updateInterval: TimeInterval = 0.5

    // Current state
    private var currentAltitude: Double = 420
    private var currentVelocity: Double = 7.66
    private var currentInclination: Double = 51.6
    private var currentFocusName: String = "ISS"
    private var currentZone: OrbitalZone = .leo
    private var satelliteCount: Int = 0
    private var census: SatelliteManager.OrbitalCensus?

    private let utcFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "dd MMM HH:mm"          // minutes, not seconds: at 100× the seconds are a blur
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    private let snapshotMonthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM yyyy"
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    private let ageFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "en_US")
        f.unitsStyle = .full
        return f
    }()

    private static let decimalFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f
    }()

    private let version = Bundle(for: HUDOverlay.self).infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"

    // MARK: - Initialization

    override init(size: CGSize) {
        super.init(size: size)
        cachedSceneSize = size
        setupUI()
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        cachedSceneSize = size
        setupUI()
    }

    // MARK: - Setup

    private func setupUI() {
        self.backgroundColor = .clear
        self.scaleMode = .resizeFill

        // Register bundled JetBrains Mono (falls back to system mono if missing)
        MissionControlTheme.registerFonts(in: Bundle(for: HUDOverlay.self))

        setupBackground()

        sceneLabels = SceneLabels()
        sceneLabels.zPosition = -50            // under the panels and bottom scrim
        addChild(sceneLabels)

        // Soft bottom gradient scrim so footer & ticker stay legible over bright Earth horizons
        bottomScrim = SKSpriteNode(texture: Self.makeBottomScrimTexture())
        bottomScrim.anchorPoint = CGPoint(x: 0.5, y: 0)
        bottomScrim.zPosition = -20
        addChild(bottomScrim)

        setupMissionCluster()

        // Top-right telemetry dashboard
        statsPanel = StatsPanel()
        addChild(statsPanel)

        // Bottom-left contextual focus
        focusPanel = ContextualFocusPanel()
        addChild(focusPanel)

        // Bottom-right classification legend
        legendPanel = ClassificationLegend()
        addChild(legendPanel)

        // Contextual dossier card (right, appears on focus)
        infoCard = InfoCardView()
        addChild(infoCard)

        // Fact overlay (bottom center, shown in Educational mode)
        factOverlay = FactOverlay()
        addChild(factOverlay)

        // Footer: exactly what is (and isn't) on screen — rewritten from the census each tick —
        // and what isn't to scale.
        footerStrip = SKLabelNode.hudLabel("LOADING CATALOG…",
                                           size: 10, color: MissionControlTheme.textSec.withAlphaComponent(0.92),
                                           hAlign: .center, vAlign: .bottom)
        addChild(footerStrip)
        footerScale = SKLabelNode.hudLabel(Self.scaleStatement,
                                           size: 10, color: MissionControlTheme.textSec.withAlphaComponent(0.84),
                                           hAlign: .center, vAlign: .bottom)
        addChild(footerScale)

        // Ambient ticker (centered above the footer strip)
        ambientTicker = AmbientTicker()
        addChild(ambientTicker)

        layoutComponents()
        startUpdateTimer()
        updateVisibility()
        presentBootSequence()
    }

    private var bootOverlay: BootSequenceOverlay?

    /// Show a clean, honest opening title card briefly on first appearance, then fade into the live scene.
    private func presentBootSequence() {
        let boot = BootSequenceOverlay(size: size)
        boot.zPosition = 1000
        addChild(boot)
        bootOverlay = boot
        boot.start { [weak self] in
            self?.bootOverlay?.removeFromParent()
            self?.bootOverlay = nil
        }
    }

    private func setupBackground() {
        backgroundLayer = SKNode()
        backgroundLayer.zPosition = -100
        addChild(backgroundLayer)

        // Faint full-screen telemetry grid
        gridOverlay = SKShapeNode()
        gridOverlay.strokeColor = MissionControlTheme.primaryCyan.withAlphaComponent(0.035)
        gridOverlay.lineWidth = 0.5
        gridOverlay.alpha = 1
        backgroundLayer.addChild(gridOverlay)

        // Slow scanline sweeping top → bottom
        scanline = SKShapeNode()
        scanline.fillColor = MissionControlTheme.primarySoft.withAlphaComponent(0.045)
        scanline.strokeColor = .clear
        scanline.zPosition = 1
        backgroundLayer.addChild(scanline)
    }

    private static func makeBottomScrimTexture() -> SKTexture {
        let sz = NSSize(width: 4, height: 128)
        let image = NSImage(size: sz)
        image.lockFocus()
        let colors = [
            NSColor(red: 4/255, green: 8/255, blue: 16/255, alpha: 0.94),
            NSColor(red: 4/255, green: 8/255, blue: 16/255, alpha: 0.76),
            NSColor(red: 4/255, green: 8/255, blue: 16/255, alpha: 0.0)
        ]
        var locs: [CGFloat] = [0.0, 0.56, 1.0]
        NSGradient(colors: colors, atLocations: &locs, colorSpace: .deviceRGB)?
            .draw(in: NSRect(origin: .zero, size: sz), angle: 90)
        image.unlockFocus()
        return SKTexture(image: image)
    }

    private func setupMissionCluster() {
        missionPanel = GlassPanel(size: CGSize(width: 330, height: 70))
        addChild(missionPanel)
        let c = missionPanel.content

        let title = SKLabelNode.hudLabel("NATURE'S CALM vs. HUMANITY'S NOISE", size: 9,
                                         color: MissionControlTheme.primarySoftColor, weight: .bold)
        title.position = CGPoint(x: 14, y: 70 - 18)
        c.addChild(title)

        let clockCaption = SKLabelNode.hudLabel("TIME SHOWN · UTC", size: 8, color: MissionControlTheme.textMut)
        clockCaption.position = CGPoint(x: 14, y: 70 - 34)
        c.addChild(clockCaption)

        clockLabel = SKLabelNode.hudLabel("--", size: 18, color: MissionControlTheme.white)
        clockLabel.position = CGPoint(x: 14, y: 70 - 54)
        c.addChild(clockLabel)

        // Speed pill (right side)
        let pill = SKShapeNode(rect: CGRect(x: 330 - 96, y: 70 - 50, width: 84, height: 20), cornerRadius: 3)
        pill.fillColor = MissionControlTheme.primaryCyan.withAlphaComponent(0.12)
        pill.strokeColor = MissionControlTheme.primaryCyan.withAlphaComponent(0.3)
        pill.lineWidth = 1
        c.addChild(pill)

        trackingDot = SKShapeNode(circleOfRadius: 3)
        trackingDot.fillColor = MissionControlTheme.primaryCyan
        trackingDot.strokeColor = .clear
        trackingDot.position = CGPoint(x: 330 - 86, y: 70 - 40)
        c.addChild(trackingDot)
        trackingDot.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.3, duration: 1.0), .fadeAlpha(to: 1.0, duration: 1.0)
        ])))

        // The scene starts at the real "now" and runs fast; say so, or the clock looks broken.
        speedLabel = SKLabelNode.hudLabel(String(format: "%.0f× SPEED", timeScale), size: 9,
                                          color: MissionControlTheme.primaryCyan, weight: .bold)
        speedLabel.position = CGPoint(x: 330 - 76, y: 70 - 40)
        c.addChild(speedLabel)

        // Version + where the data comes from and how fresh it is (below the panel)
        osFooter = SKLabelNode.hudLabel("v\(version)", size: 9,
                                        color: MissionControlTheme.primarySoft.withAlphaComponent(0.65))
    }

    /// Honest provenance string: distinguishes live CelesTrak downloads from the bundled snapshot.
    private func provenance() -> String {
        let source: String
        if isUsingBundledCatalog {
            if let d = catalogDate {
                source = "BUNDLED SNAPSHOT (\(snapshotMonthFormatter.string(from: d)))"
            } else {
                source = "BUNDLED COPY"
            }
        } else if let d = catalogDate {
            let age = Date().timeIntervalSince(d)
            let when = age < 60 ? "JUST NOW" : ageFormatter.localizedString(for: d, relativeTo: Date())
            source = "CELESTRAK, UPDATED \(when)"
        } else {
            source = "BUNDLED COPY"
        }
        return "v\(version)   ·   " + "CATALOGUE: \(source)".uppercased()
    }

    // MARK: - Layout & Exclusion Zones

    private func layoutComponents() {
        let m: CGFloat = 20

        missionPanel.position = CGPoint(x: m, y: size.height - m - 70)
        osFooter.position = CGPoint(x: m + 2, y: size.height - m - 70 - 14)
        if osFooter.parent == nil { addChild(osFooter) }

        statsPanel.position = CGPoint(x: size.width - m - StatsPanel.panelWidth,
                                      y: size.height - m - StatsPanel.panelHeight)

        // Bottom panels sit above the two footer lines, which can be wider than the gap between them.
        let bottom: CGFloat = 46
        focusPanel.position = CGPoint(x: m, y: bottom)
        legendPanel.position = CGPoint(x: size.width - m - ClassificationLegend.panelWidth, y: bottom)

        infoCard.position = CGPoint(x: size.width - m - 240, y: size.height / 2 + 20)
        factOverlay.position = CGPoint(x: size.width / 2 - FactOverlay.cardWidth / 2, y: 74)

        footerStrip.position = CGPoint(x: size.width / 2, y: 22)
        footerScale.position = CGPoint(x: size.width / 2, y: 7)

        // Bottom gradient scrim spanning full width behind footer + ticker
        bottomScrim.size = CGSize(width: size.width, height: 96)
        bottomScrim.position = CGPoint(x: size.width / 2, y: 0)

        // True horizontally centered ambient ticker, constrained to the gap between bottom panels
        let gap = size.width - (m + ContextualFocusPanel.panelWidth) - (m + ClassificationLegend.panelWidth) - 28
        ambientTicker.maxWidth = max(240, gap)
        ambientTicker.position = CGPoint(x: size.width / 2, y: 51)

        rebuildBackground()
    }

    /// Rects currently occupied by corner HUD panels and the bottom footer/ticker band (with margin),
    /// used by `SceneLabels` so floating 3D callouts never collide with the HUD on any screen size.
    private func hudExclusionRects() -> [CGRect] {
        let pad: CGFloat = 12
        var rects: [CGRect] = [
            CGRect(x: missionPanel.position.x, y: missionPanel.position.y - 20, width: 350, height: 90).insetBy(dx: -pad, dy: -pad),
            CGRect(x: statsPanel.position.x, y: statsPanel.position.y, width: StatsPanel.panelWidth, height: StatsPanel.panelHeight).insetBy(dx: -pad, dy: -pad),
            CGRect(x: focusPanel.position.x, y: focusPanel.position.y, width: ContextualFocusPanel.panelWidth, height: ContextualFocusPanel.panelHeight).insetBy(dx: -pad, dy: -pad),
        ]
        if legendPanel.alpha > 0.05 {
            rects.append(CGRect(x: legendPanel.position.x, y: legendPanel.position.y,
                                width: ClassificationLegend.panelWidth,
                                height: ClassificationLegend.panelHeight).insetBy(dx: -pad, dy: -pad))
        }
        if footerStrip.alpha > 0.05 {
            rects.append(CGRect(x: 0, y: 0, width: size.width, height: 68))
        }
        if infoDensity == .educational {
            rects.append(CGRect(x: factOverlay.position.x, y: factOverlay.position.y,
                                width: FactOverlay.cardWidth, height: FactOverlay.cardHeight).insetBy(dx: -pad, dy: -pad))
        }
        return rects
    }

    private func rebuildBackground() {
        let gridPath = CGMutablePath()
        let stepX: CGFloat = 33.3, stepY: CGFloat = 30
        var x: CGFloat = 0
        while x <= size.width { gridPath.move(to: CGPoint(x: x, y: 0)); gridPath.addLine(to: CGPoint(x: x, y: size.height)); x += stepX }
        var y: CGFloat = 0
        while y <= size.height { gridPath.move(to: CGPoint(x: 0, y: y)); gridPath.addLine(to: CGPoint(x: size.width, y: y)); y += stepY }
        gridOverlay.path = gridPath

        let barH: CGFloat = 90
        scanline.path = CGPath(rect: CGRect(x: 0, y: 0, width: size.width, height: barH), transform: nil)
        scanline.removeAllActions()
        scanline.position = CGPoint(x: 0, y: size.height)
        let sweep = SKAction.sequence([
            SKAction.moveTo(y: -barH, duration: 8.0),
            SKAction.moveTo(y: size.height, duration: 0)
        ])
        scanline.run(.repeatForever(sweep))
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        labelLock.lock()
        cachedSceneSize = size
        labelLock.unlock()
        guard missionPanel != nil else { return }
        layoutComponents()
        bootOverlay?.relayout(size: size)
    }

    // MARK: - Thread-safe SceneLabels delivery

    /// Called from SceneKit's render thread (or main thread during offscreen snapshots) with projected
    /// 2D label data. Coalesces and applies on the main thread so SpriteKit is never mutated off-main.
    func submitSceneLabels(_ frame: SceneLabels.Frame) {
        if Thread.isMainThread {
            sceneLabels.apply(frame, exclusions: hudExclusionRects())
            return
        }
        labelLock.lock()
        pendingLabelFrame = frame
        let shouldSchedule = !labelFlushScheduled
        labelFlushScheduled = true
        labelLock.unlock()

        if shouldSchedule {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.labelLock.lock()
                let latest = self.pendingLabelFrame
                self.pendingLabelFrame = nil
                self.labelFlushScheduled = false
                self.labelLock.unlock()
                if let latest {
                    self.sceneLabels.apply(latest, exclusions: self.hudExclusionRects())
                }
            }
        }
    }

    // MARK: - Update Timer

    /// Start (or restart) the HUD update timer. Idempotent — safe to call from
    /// `startAnimation()` after a prior `stopAnimation()`.
    func startUpdateTimer() {
        updateTimer?.invalidate()
        updateTimer = Timer.scheduledTimer(withTimeInterval: updateInterval, repeats: true) { [weak self] _ in
            self?.updateDisplay()
        }
        updateDisplay()
    }

    private var tickCounter = 0

    /// The honest one-liner: what the dots are, where they come from, and what's missing.
    /// 1.2 M = ESA's estimate of 1–10 cm debris (Space Environment Report 2025) — too small to track.
    static func trackingStatement(_ c: SatelliteManager.OrbitalCensus) -> String {
        func n(_ v: Int) -> String { decimalFormatter.string(from: NSNumber(value: v)) ?? "\(v)" }
        var parts = ["SHOWING \(n(c.total)) CATALOGUED OBJECTS (CELESTRAK)",
                     "\(n(c.total - c.approximate)) ON THEIR PUBLISHED ORBITS"]
        if c.approximate > 0 {
            parts.append("\(n(c.approximate)) AT AN ESTIMATED POSITION ON THEIR REAL ORBIT")
        }
        return parts.joined(separator: "   ·   ")
    }

    /// Second footer line: what isn't to scale, and what isn't there at all.
    static let scaleStatement = ["DOTS ENLARGED SO YOU CAN SEE THEM",
                                 "MOON & PLANETS IN THEIR TRUE DIRECTION, SHOWN CLOSER",
                                 "NOT SHOWN: ~1.2M FRAGMENTS 1–10 CM, TOO SMALL TO TRACK (ESA)"].joined(separator: "   ·   ")

    private func updateDisplay() {
        clockLabel.text = utcFormatter.string(from: simDate).uppercased()
        osFooter.text = provenance()
        if let census = census {
            statsPanel.update(census: census)
            legendPanel.update(census: census)
            footerStrip.text = Self.trackingStatement(census)
        }
        focusPanel.update(name: currentFocusName,
                          altitude: currentAltitude,
                          velocity: currentVelocity,
                          inclination: currentInclination)

        // Rotate the ambient ticker every ~6s (timer fires every 0.5s).
        tickCounter += 1
        if tickCounter % 12 == 1 {
            ambientTicker.rotate(census: census, statsOnly: infoDensity == .educational)
        }
    }

    // MARK: - Visibility

    private func updateVisibility() {
        sceneLabels.alpha = infoDensity == .minimal ? 0 : 1
        defer {
            footerScale?.alpha = footerStrip.alpha
            bottomScrim?.alpha = footerStrip.alpha
        }
        switch infoDensity {
        case .minimal:
            statsPanel.alpha = 1; focusPanel.alpha = 1; legendPanel.alpha = 0.0
            missionPanel.alpha = 1; osFooter?.alpha = 0
            infoCard.alpha = 0; factOverlay.alpha = 0
            factOverlay.stopAutoShow()
            gridOverlay.alpha = 0; scanline.alpha = 0; footerStrip.alpha = 0
            ambientTicker?.alpha = 0
        case .moderate:
            statsPanel.alpha = 1; focusPanel.alpha = 1; legendPanel.alpha = 1
            missionPanel.alpha = 1; osFooter?.alpha = 1
            factOverlay.alpha = 0
            factOverlay.stopAutoShow()
            gridOverlay.alpha = 1; scanline.alpha = 1; footerStrip.alpha = 1
            ambientTicker?.alpha = 1
        case .educational:
            statsPanel.alpha = 1; focusPanel.alpha = 1; legendPanel.alpha = 1
            missionPanel.alpha = 1; osFooter?.alpha = 1
            factOverlay.alpha = 1
            gridOverlay.alpha = 1; scanline.alpha = 1; footerStrip.alpha = 1
            ambientTicker?.alpha = 1
            factOverlay.startAutoShow()
        }
    }

    // MARK: - Public Updates

    func updateStats(count: Int) {
        satelliteCount = count
    }

    func updateCamera(altitude: Double, velocity: Double) {
        currentAltitude = altitude
        currentVelocity = velocity
        currentZone = zoneForAltitude(altitude)
    }

    func updateCensus(_ census: SatelliteManager.OrbitalCensus) {
        self.census = census
    }

    func updateFocus(name: String, inclination: Double) {
        currentFocusName = name
        currentInclination = inclination
    }

    func showSatellite(_ satellite: NotableSatellite) {
        guard infoDensity != .minimal else { return }
        infoCard.showSatellite(satellite)
    }

    func showZone(_ zone: OrbitalZone) {
        guard infoDensity != .minimal else { return }
        currentZone = zone
        infoCard.showZone(zone)
    }

    func hideInfoCard() {
        infoCard.hide()
    }

    func showFact(_ fact: EducationalFact) {
        guard infoDensity == .educational else { return }
        factOverlay.showFact(fact)
    }

    func setEducationalFacts(enabled: Bool, frequency: FactOverlay.FactFrequency = .medium) {
        factOverlay.setAutoShow(enabled)
        factOverlay.updateFrequency(frequency)
    }

    // MARK: - Helpers

    private func zoneForAltitude(_ altitude: Double) -> OrbitalZone {
        if altitude <= 2000 { return .leo }
        else if altitude <= 35786 { return .meo }
        else { return .geo }
    }

    // MARK: - Cleanup

    func stopUpdateTimer() {
        updateTimer?.invalidate()
        updateTimer = nil
        factOverlay.stopAutoShow()
    }

    deinit {
        updateTimer?.invalidate()
        factOverlay?.stopAutoShow()
    }
}

// MARK: - Extension for old API compatibility

extension HUDOverlay {
    func updateTarget(_ name: String, coordinates: String) {
        if let satellite = NotableSatellites.find(name: name) {
            showSatellite(satellite)
        }
    }

    func updateStats(satelliteCount: Int, fps: Int) {
        self.satelliteCount = satelliteCount
    }
}

// MARK: - ContextualFocusPanel (bottom-left)

/// Bottom-left focus readout: NAME / ALTITUDE / VELOCITY / INCLINATION for the ISS,
/// with a gold ring glyph tying it directly to the gold ring pinned to the ISS in the 3D scene.
final class ContextualFocusPanel: SKNode {

    static let panelWidth: CGFloat = 300
    static let panelHeight: CGFloat = 122

    private let panel: GlassPanel
    private let nameValue: SKLabelNode
    private let altValue: SKLabelNode
    private let velValue: SKLabelNode
    private let incValue: SKLabelNode

    override init() {
        panel = GlassPanel(size: CGSize(width: ContextualFocusPanel.panelWidth,
                                        height: ContextualFocusPanel.panelHeight))
        nameValue = .hudLabel("ISS", size: 11, color: MissionControlTheme.gold, weight: .bold, hAlign: .right)
        altValue  = .hudLabel("—", size: 11, color: MissionControlTheme.white, hAlign: .right)
        velValue  = .hudLabel("—", size: 11, color: MissionControlTheme.white, hAlign: .right)
        incValue  = .hudLabel("—", size: 11, color: MissionControlTheme.white, hAlign: .right)
        super.init()
        setupUI()
    }

    required init?(coder aDecoder: NSCoder) {
        panel = GlassPanel(size: CGSize(width: ContextualFocusPanel.panelWidth,
                                        height: ContextualFocusPanel.panelHeight))
        nameValue = SKLabelNode(); altValue = SKLabelNode(); velValue = SKLabelNode(); incValue = SKLabelNode()
        super.init(coder: aDecoder)
        setupUI()
    }

    private func setupUI() {
        let w = ContextualFocusPanel.panelWidth, h = ContextualFocusPanel.panelHeight
        addChild(panel)
        let c = panel.content

        // Gold ring icon matching the gold ring around the ISS dot on screen
        let ringIcon = SKShapeNode(circleOfRadius: 4.5)
        ringIcon.strokeColor = SatelliteClass.iss.hudColor
        ringIcon.lineWidth = 1.2
        ringIcon.fillColor = .clear
        ringIcon.position = CGPoint(x: 19, y: h - 18)
        c.addChild(ringIcon)

        let header = SKLabelNode.hudLabel("TRACKING · ISS", size: 9,
                                          color: MissionControlTheme.gold, weight: .bold)
        header.position = CGPoint(x: 30, y: h - 18)
        c.addChild(header)

        let rows: [(String, SKLabelNode)] = [("STATION", nameValue), ("ALTITUDE", altValue),
                                             ("VELOCITY", velValue), ("INCLINATION", incValue)]
        var y = h - 40
        for (label, value) in rows {
            let l = SKLabelNode.hudLabel(label, size: 10, color: MissionControlTheme.textMut)
            l.position = CGPoint(x: 14, y: y)
            c.addChild(l)
            value.position = CGPoint(x: w - 14, y: y)
            c.addChild(value)
            if label != "INCLINATION" {
                let div = SKShapeNode(rect: CGRect(x: 14, y: y - 9, width: w - 28, height: 1))
                div.fillColor = MissionControlTheme.hairline.withAlphaComponent(0.3)
                div.strokeColor = .clear
                c.addChild(div)
            }
            y -= 22
        }
    }

    func update(name: String, altitude: Double, velocity: Double, inclination: Double) {
        nameValue.text = name.uppercased()
        altValue.text = String(format: "%.0f KM", altitude)
        velValue.text = String(format: "%.2f KM/S", velocity)
        incValue.text = String(format: "%.2f°", inclination)
    }
}

// MARK: - ClassificationLegend (bottom-right)

/// Bottom-right legend: color chip + class name + live count, then a plain-English description,
/// one row per `SatelliteClass`.
final class ClassificationLegend: SKNode {

    static let panelWidth: CGFloat = 320

    private let panel: GlassPanel
    private var countLabels: [String: SKLabelNode] = [:]

    private static let rows = SatelliteClass.legendOrder
    private static let rowHeight: CGFloat = 46
    static var panelHeight: CGFloat { 30 + CGFloat(rows.count) * rowHeight + 4 }

    private static let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f
    }()

    override init() {
        panel = GlassPanel(size: CGSize(width: ClassificationLegend.panelWidth,
                                        height: ClassificationLegend.panelHeight))
        super.init()
        setupUI()
    }

    required init?(coder aDecoder: NSCoder) {
        panel = GlassPanel(size: CGSize(width: ClassificationLegend.panelWidth,
                                        height: ClassificationLegend.panelHeight))
        super.init(coder: aDecoder)
        setupUI()
    }

    private func setupUI() {
        let w = ClassificationLegend.panelWidth
        let h = ClassificationLegend.panelHeight
        addChild(panel)
        let c = panel.content

        let header = SKLabelNode.hudLabel("CLASSIFICATION", size: 9, color: MissionControlTheme.textMut)
        header.position = CGPoint(x: 14, y: h - 18)
        c.addChild(header)

        let div = SKShapeNode(rect: CGRect(x: 14, y: h - 26, width: w - 28, height: 1))
        div.fillColor = MissionControlTheme.hairlineColor
        div.strokeColor = .clear
        c.addChild(div)

        var y = h - 42
        for cls in ClassificationLegend.rows {
            let chip = SKShapeNode(rect: CGRect(x: 14, y: y - 5, width: 10, height: 10), cornerRadius: 2)
            chip.fillColor = cls.hudColor
            chip.strokeColor = .clear
            c.addChild(chip)

            let code = SKLabelNode.hudLabel(cls.legendCode, size: 10, color: MissionControlTheme.white, weight: .bold)
            code.position = CGPoint(x: 32, y: y)
            c.addChild(code)

            let count = SKLabelNode.hudLabel("—", size: 10, color: MissionControlTheme.textSec, hAlign: .right)
            count.position = CGPoint(x: w - 14, y: y)
            c.addChild(count)
            countLabels[cls.legendCode] = count

            for (i, line) in cls.legendDetail.enumerated() {
                let detail = SKLabelNode.hudLabel(line, size: 9, color: MissionControlTheme.textSec)
                detail.position = CGPoint(x: 32, y: y - 14 - CGFloat(i) * 12)
                c.addChild(detail)
            }

            y -= ClassificationLegend.rowHeight
        }
    }

    func update(census: SatelliteManager.OrbitalCensus) {
        func set(_ cls: SatelliteClass, _ n: Int) { countLabels[cls.legendCode]?.text = format(n) }
        set(.iss, census.iss)
        set(.starlink, census.starlink)
        set(.notable(""), census.notable)
        set(.activeSatellite, census.active)
        set(.debris, census.debris)
    }

    private func format(_ n: Int) -> String {
        Self.numberFormatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

// MARK: - SceneLabels (pinned to the 3D scene)

/// Names pinned to things in the scene — the ISS, the geostationary belt, the Moon, and the
/// planets — with dark contrast pills, HUD-panel exclusion, ISS edge-flipping, and planet-label
/// collision avoidance. Always updated on the main thread from value-type `Frame` snapshots.
final class SceneLabels: SKNode {

    struct Frame {
        struct PlanetSample {
            let name: String
            let distanceText: String
            let center: CGPoint
            let radius: CGFloat
        }
        struct RingSample {
            let angle: Double
            let point: CGPoint
        }
        let size: CGSize
        let earth: CGPoint
        let iss: CGPoint?
        let geoSamples: [RingSample]
        let showGeoBelt: Bool
        let planets: [PlanetSample]
    }

    private final class PlanetMarker {
        let node = SKNode()
        let pill = SKShapeNode()
        let title: SKLabelNode
        let detail: SKLabelNode
        var lastDetailText: String = ""
        var pillWidth: CGFloat = 260
        let pillHeight: CGFloat = 32

        init(name: String) {
            title = SKLabelNode.hudLabel(name.uppercased(), size: 11, color: MissionControlTheme.white, weight: .bold)
            detail = SKLabelNode.hudLabel("", size: 9, color: MissionControlTheme.textSec)
            pill.fillColor = MissionControlTheme.labelScrimColor
            pill.strokeColor = SKColor(white: 1, alpha: 0.14)
            pill.lineWidth = 0.75
            node.addChild(pill)
            node.addChild(title)
            node.addChild(detail)
            node.alpha = 0
        }

        func setDetail(_ text: String) {
            guard text != lastDetailText else { return }
            lastDetailText = text
            detail.text = text
            pillWidth = max(title.frame.width, detail.frame.width) + 16
            pill.path = CGPath(roundedRect: CGRect(x: 0, y: 0, width: pillWidth, height: pillHeight),
                               cornerWidth: 4, cornerHeight: 4, transform: nil)
            title.position = CGPoint(x: 8, y: pillHeight - 10)
            detail.position = CGPoint(x: 8, y: 9)
        }
    }

    // ISS marker
    private let issMarker = SKNode()
    private let issPill = SKShapeNode()
    private let issLabel: SKLabelNode
    private let issPillWidth: CGFloat
    private let issPillHeight: CGFloat = 20

    // Geostationary belt marker
    private let geoMarker = SKNode()
    private let geoTick = SKShapeNode()
    private let geoPill = SKShapeNode()
    private let geoTitle = SKLabelNode.hudLabel("GEOSTATIONARY BELT · 35,786 KM UP", size: 10,
                                                color: MissionControlTheme.white, weight: .bold)
    private let geoDetail = SKLabelNode.hudLabel("ONE ORBIT A DAY, SO EACH SATELLITE HANGS OVER ONE SPOT",
                                                 size: 9, color: MissionControlTheme.textSec)
    private let geoPillWidth: CGFloat
    private let geoPillHeight: CGFloat = 34
    private var geoAngle: Double?

    private var planetMarkers: [String: PlanetMarker] = [:]

    private static let kmFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()

    override init() {
        let gold = SatelliteClass.iss.hudColor
        issLabel = SKLabelNode.hudLabel("ISS · CREWED", size: 10, color: gold, weight: .bold)
        issPillWidth = max(92, issLabel.frame.width + 14)
        geoPillWidth = max(geoTitle.frame.width, geoDetail.frame.width) + 16
        super.init()

        // Dark outer halo beneath gold ring so it pops across bright Earth limbs & clouds
        let halo = SKShapeNode(circleOfRadius: 11)
        halo.strokeColor = MissionControlTheme.labelScrimColor.withAlphaComponent(0.9)
        halo.lineWidth = 3.4
        issMarker.addChild(halo)

        let ring = SKShapeNode(circleOfRadius: 11)
        ring.strokeColor = gold
        ring.lineWidth = 1.4
        issMarker.addChild(ring)

        issPill.path = CGPath(roundedRect: CGRect(x: 0, y: -issPillHeight / 2, width: issPillWidth, height: issPillHeight),
                              cornerWidth: 4, cornerHeight: 4, transform: nil)
        issPill.fillColor = MissionControlTheme.labelScrimColor
        issPill.strokeColor = gold.withAlphaComponent(0.45)
        issPill.lineWidth = 0.8
        issMarker.addChild(issPill)
        issMarker.addChild(issLabel)
        layoutISSLabel(flippedLeft: false)

        // GEO belt marker: crisp ringed anchor + vertical leader + dark pill
        let dotHalo = SKShapeNode(circleOfRadius: 3.5)
        dotHalo.strokeColor = MissionControlTheme.labelScrimColor
        dotHalo.lineWidth = 2.6
        geoMarker.addChild(dotHalo)

        let dot = SKShapeNode(circleOfRadius: 3)
        dot.strokeColor = MissionControlTheme.white
        dot.lineWidth = 1.1
        geoMarker.addChild(dot)

        geoTick.path = CGPath(rect: CGRect(x: -0.5, y: 5, width: 1, height: 18), transform: nil)
        geoTick.fillColor = MissionControlTheme.white.withAlphaComponent(0.65)
        geoTick.strokeColor = .clear
        geoMarker.addChild(geoTick)

        geoPill.fillColor = MissionControlTheme.labelScrimColor
        geoPill.strokeColor = SKColor(white: 1, alpha: 0.16)
        geoPill.lineWidth = 0.75
        geoMarker.addChild(geoPill)
        geoMarker.addChild(geoTitle)
        geoMarker.addChild(geoDetail)
        layoutGeoPill(alignRight: false)

        for node in [issMarker, geoMarker] { node.alpha = 0; addChild(node) }
    }

    required init?(coder aDecoder: NSCoder) { return nil }

    private func layoutISSLabel(flippedLeft: Bool) {
        if flippedLeft {
            issPill.position = CGPoint(x: -16 - issPillWidth, y: 0)
            issLabel.horizontalAlignmentMode = .right
            issLabel.position = CGPoint(x: -23, y: 0)
        } else {
            issPill.position = CGPoint(x: 16, y: 0)
            issLabel.horizontalAlignmentMode = .left
            issLabel.position = CGPoint(x: 23, y: 0)
        }
    }

    private func layoutGeoPill(alignRight: Bool) {
        let x: CGFloat = alignRight ? (-geoPillWidth + 6) : -6
        let y: CGFloat = 24
        geoPill.path = CGPath(roundedRect: CGRect(x: x, y: y, width: geoPillWidth, height: geoPillHeight),
                              cornerWidth: 4, cornerHeight: 4, transform: nil)
        geoTitle.horizontalAlignmentMode = .left
        geoDetail.horizontalAlignmentMode = .left
        geoTitle.position = CGPoint(x: x + 8, y: y + geoPillHeight - 11)
        geoDetail.position = CGPoint(x: x + 8, y: y + 10)
    }

    private func geoLabelRect(at p: CGPoint, alignRight: Bool) -> CGRect {
        let x = p.x + (alignRight ? (-geoPillWidth + 6) : -6)
        return CGRect(x: x, y: p.y + 24, width: geoPillWidth, height: geoPillHeight)
    }

    func apply(_ frame: Frame, exclusions: [CGRect]) {
        let size = frame.size
        guard size.width > 1, size.height > 1 else { return }
        let screen = CGRect(origin: .zero, size: size).insetBy(dx: 16, dy: 16)

        // Track occupied regions so planets, GEO belt and ISS avoid overlapping HUD panels & each other.
        var occupied = exclusions

        // 1. Planets & Moon (placed first, sorted top-to-bottom so upper labels settle cleanly)
        var seenPlanets = Set<String>()
        let visiblePlanets = frame.planets
            .filter { screen.contains($0.center) }
            .sorted { $0.center.y > $1.center.y }

        // Reserve planet disc rects so labels for nearby worlds don't draw over another world's sphere
        let discRects = visiblePlanets.map { p -> CGRect in
            let r = max(14, p.radius + 6)
            return CGRect(x: p.center.x - r, y: p.center.y - r, width: r * 2, height: r * 2)
        }
        var planetOccupied = occupied + discRects

        for planet in visiblePlanets {
            seenPlanets.insert(planet.name)
            let m = marker(for: planet.name)
            m.setDetail(planet.distanceText)

            let pw = m.pillWidth, ph = m.pillHeight
            let r = max(8, planet.radius)
            let c = planet.center
            let gap: CGFloat = 12

            let candidates: [CGRect] = [
                CGRect(x: c.x + r + gap, y: c.y - ph / 2, width: pw, height: ph),                 // right
                CGRect(x: c.x - r - gap - pw, y: c.y - ph / 2, width: pw, height: ph),            // left
                CGRect(x: c.x - pw / 2, y: c.y + r + gap, width: pw, height: ph),                 // above
                CGRect(x: c.x - pw / 2, y: c.y - r - gap - ph, width: pw, height: ph),            // below
                CGRect(x: c.x + r + gap, y: c.y + ph * 0.75, width: pw, height: ph),              // upper-right
                CGRect(x: c.x + r + gap, y: c.y - ph * 1.75, width: pw, height: ph),              // lower-right
                CGRect(x: c.x - r - gap - pw, y: c.y + ph * 0.75, width: pw, height: ph),         // upper-left
                CGRect(x: c.x - r - gap - pw, y: c.y - ph * 1.75, width: pw, height: ph),         // lower-left
            ]

            let chosen = candidates.first { rect in
                screen.contains(rect) && !planetOccupied.contains { $0.intersects(rect.insetBy(dx: -4, dy: -4)) }
            } ?? candidates.first { screen.contains($0) } ?? CGRect(
                x: min(max(c.x + r + gap, screen.minX), screen.maxX - pw),
                y: min(max(c.y - ph / 2, screen.minY), screen.maxY - ph),
                width: pw, height: ph
            )

            m.node.position = chosen.origin
            planetOccupied.append(chosen)
            occupied.append(chosen)
            fade(m.node, visible: true)
        }

        // Fade out any planet/Moon markers not currently visible
        for (name, m) in planetMarkers where !seenPlanets.contains(name) {
            fade(m.node, visible: false)
        }

        // 2. ISS marker (edge-flipped left if near right edge or right HUD panels; hidden behind HUD)
        var issVisible = false
        if let p = frame.iss, screen.contains(p),
           !exclusions.contains(where: { $0.contains(p) }) {
            let rightRect = CGRect(x: p.x + 16, y: p.y - issPillHeight / 2, width: issPillWidth, height: issPillHeight)
            let leftRect = CGRect(x: p.x - 16 - issPillWidth, y: p.y - issPillHeight / 2, width: issPillWidth, height: issPillHeight)
            let rightClean = screen.contains(rightRect) && !occupied.contains { $0.intersects(rightRect) }
            let leftClean = screen.contains(leftRect) && !occupied.contains { $0.intersects(leftRect) }
            let flipLeft = !rightClean && (leftClean || p.x > size.width - issPillWidth - 36)
            layoutISSLabel(flippedLeft: flipLeft)
            issMarker.position = p
            occupied.append(flipLeft ? leftRect : rightRect)
            issVisible = true
        }
        fade(issMarker, visible: issVisible)

        // 3. Geostationary belt marker — shown only when enough of the ring is visible & FOV isn't
        //    a tight telephoto planetrise, and placed strictly clear of all HUD panels & planets.
        let safeBand = CGRect(x: size.width * 0.06, y: 78, width: size.width * 0.88, height: size.height - 170)
        let planetCenters = visiblePlanets.map(\.center)

        func usableSample(_ sample: Frame.RingSample) -> (point: CGPoint, alignRight: Bool)? {
            let p = sample.point
            guard safeBand.contains(p) else { return nil }
            guard planetCenters.allSatisfy({ hypot($0.x - p.x, $0.y - p.y) > 160 }) else { return nil }
            let preferRight = p.x > size.width / 2
            for alignRight in [preferRight, !preferRight] {
                let rect = geoLabelRect(at: p, alignRight: alignRight)
                let padded = rect.insetBy(dx: -8, dy: -6)
                if screen.contains(rect),
                   !occupied.contains(where: { $0.intersects(padded) }),
                   !discRects.contains(where: { $0.intersects(padded) }) {
                    return (p, alignRight)
                }
            }
            return nil
        }

        let currentMatch: (point: CGPoint, alignRight: Bool)? = frame.showGeoBelt
            ? geoAngle.flatMap { target in
                frame.geoSamples.min(by: { angleDiff($0.angle, target) < angleDiff($1.angle, target) })
                    .flatMap { angleDiff($0.angle, target) < 0.15 ? usableSample($0) : nil }
            }
            : nil

        if currentMatch == nil, frame.showGeoBelt, geoMarker.alpha < 0.05 {
            geoAngle = frame.geoSamples
                .compactMap { s -> (Double, CGFloat)? in
                    guard let hit = usableSample(s) else { return nil }
                    return (s.angle, hypot(hit.point.x - frame.earth.x, hit.point.y - frame.earth.y))
                }
                .max { $0.1 < $1.1 }?.0
        }

        if let target = geoAngle,
           let sample = frame.geoSamples.min(by: { angleDiff($0.angle, target) < angleDiff($1.angle, target) }),
           angleDiff(sample.angle, target) < 0.15 {
            let alignRight = currentMatch?.alignRight ?? (sample.point.x > size.width / 2)
            geoMarker.position = sample.point
            layoutGeoPill(alignRight: alignRight)
        }
        fade(geoMarker, visible: currentMatch != nil)
    }

    private func angleDiff(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 2 * .pi)
        return min(d, 2 * .pi - d)
    }

    private func marker(for name: String) -> PlanetMarker {
        if let m = planetMarkers[name] { return m }
        let m = PlanetMarker(name: name)
        addChild(m.node)
        planetMarkers[name] = m
        return m
    }

    private func fade(_ node: SKNode, visible: Bool) {
        node.alpha += ((visible ? 1 : 0) - node.alpha) * 0.12
    }

    static func distance(_ km: Double) -> String {
        if km >= 1e9 {
            return String(format: "%.1f BILLION KM", km / 1e9)
        } else if km >= 1e6 {
            return String(format: "%.0f MILLION KM", km / 1e6)
        } else {
            let rounded = (km / 100).rounded() * 100
            let formatted = kmFormatter.string(from: NSNumber(value: rounded)) ?? String(format: "%.0f", rounded)
            return "\(formatted) KM"
        }
    }
}

// MARK: - BootSequenceOverlay

/// Clean, honest opening title card shown briefly (~1.8 s) on launch before fading into the live view.
final class BootSequenceOverlay: SKNode {

    private let backdrop: SKShapeNode
    private let titleLabel: SKLabelNode
    private let rule: SKShapeNode
    private let subtitleLabel: SKLabelNode
    private var screenSize: CGSize

    init(size: CGSize) {
        screenSize = size
        backdrop = SKShapeNode(rect: CGRect(origin: .zero, size: size))
        titleLabel = .hudLabel("NATURE'S CALM  vs.  HUMANITY'S NOISE", size: 22,
                               color: MissionControlTheme.primarySoftColor, weight: .bold,
                               hAlign: .center, vAlign: .center)
        rule = SKShapeNode(rect: CGRect(x: -90, y: 0, width: 180, height: 1))
        subtitleLabel = .hudLabel("EVERY CATALOGUED OBJECT IN EARTH ORBIT  ·  DATA: CELESTRAK  ·  100× SPEED",
                                  size: 10, color: MissionControlTheme.textSec, hAlign: .center, vAlign: .center)
        super.init()
        setupUI()
    }

    required init?(coder aDecoder: NSCoder) {
        screenSize = .zero
        backdrop = SKShapeNode(); titleLabel = SKLabelNode(); rule = SKShapeNode(); subtitleLabel = SKLabelNode()
        super.init(coder: aDecoder)
        setupUI()
    }

    private func setupUI() {
        backdrop.fillColor = NSColor(red: 5/255, green: 10/255, blue: 20/255, alpha: 0.86)
        backdrop.strokeColor = .clear
        rule.fillColor = MissionControlTheme.primaryCyan.withAlphaComponent(0.4)
        rule.strokeColor = .clear
        [backdrop, titleLabel, rule, subtitleLabel].forEach { addChild($0) }
        relayout(size: screenSize)
    }

    func relayout(size: CGSize) {
        screenSize = size
        backdrop.path = CGPath(rect: CGRect(origin: .zero, size: size), transform: nil)
        let cx = size.width / 2, cy = size.height / 2
        titleLabel.position = CGPoint(x: cx, y: cy + 16)
        rule.position = CGPoint(x: cx, y: cy - 4)
        subtitleLabel.position = CGPoint(x: cx, y: cy - 22)
    }

    /// Hold briefly so the title reads, then fade cleanly into the live scene.
    func start(completion: @escaping () -> Void) {
        run(.sequence([
            .wait(forDuration: 1.2),
            .fadeOut(withDuration: 0.65),
            .run { completion() }
        ]))
    }
}

// MARK: - AmbientTicker (bottom-center, always-on)

/// Slim one-line ambient ticker: a small pulsing dot + rotating text, dynamically centered on screen
/// and constrained to stay clear of the bottom-left and bottom-right panels.
final class AmbientTicker: SKNode {

    private let dot: SKShapeNode
    private let label: SKLabelNode
    private var rotateIndex = 0
    var maxWidth: CGFloat = 600 { didSet { recenter() } }

    private static let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f
    }()

    override init() {
        dot = SKShapeNode(circleOfRadius: 3)
        label = .hudLabel("", size: 9, color: MissionControlTheme.textSec, hAlign: .left, vAlign: .center)
        super.init()
        dot.fillColor = MissionControlTheme.primaryCyan
        dot.strokeColor = .clear
        addChild(dot)
        addChild(label)
        dot.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.3, duration: 1.2), .fadeAlpha(to: 1.0, duration: 1.2)
        ])))
    }

    required init?(coder aDecoder: NSCoder) {
        dot = SKShapeNode(); label = SKLabelNode()
        super.init(coder: aDecoder)
    }

    /// Advance to the next ticker message. Alternates census stats with facts (or census-only in
    /// Educational mode, where `FactOverlay` already displays facts).
    func rotate(census: SatelliteManager.OrbitalCensus?, statsOnly: Bool = false) {
        rotateIndex += 1
        let useStat = statsOnly || (rotateIndex % 2 == 0)
        if useStat, let c = census {
            var stats = [
                "STARLINK · \(format(c.starlink)) tracked",
                "DEBRIS · \(format(c.debris)) dead satellites, rocket bodies and fragments",
                "ACTIVE · \(format(c.activeTotal)) functioning craft",
                "TRACKED · \(format(c.total)) total objects",
                "UNTRACKED · ~1.2 million fragments of 1–10 cm, too small to follow (ESA estimate)"
            ]
            if c.approximate > 0 {
                stats.append("EST. POSITION · \(format(c.approximate)) with real altitude & tilt, estimated spot along orbit")
            }
            let idx = statsOnly ? rotateIndex : (rotateIndex / 2)
            setText(stats[idx % stats.count], color: MissionControlTheme.primaryCyan)
        } else {
            setText(EducationalFacts.randomFact().text, color: MissionControlTheme.textSec)
        }
    }

    private func setText(_ text: String, color: SKColor) {
        dot.fillColor = color
        label.text = text
        recenter()
        label.removeAllActions()
        label.alpha = 0
        label.run(.fadeIn(withDuration: 0.4))
    }

    private func recenter() {
        label.xScale = 1
        label.yScale = 1
        let rawW = label.frame.width
        let availableForText = max(120, maxWidth - 16)
        if rawW > availableForText, rawW > 0 {
            let s = availableForText / rawW
            label.xScale = s
            label.yScale = s
        }
        let totalW = 12 + label.frame.width
        dot.position = CGPoint(x: -totalW / 2 + 3, y: 0)
        label.position = CGPoint(x: -totalW / 2 + 12, y: 0)
    }

    private func format(_ n: Int) -> String {
        Self.numberFormatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}
