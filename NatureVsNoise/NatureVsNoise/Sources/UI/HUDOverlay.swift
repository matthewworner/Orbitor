import SpriteKit
import AppKit

/// Head-Up Display for the screensaver — "Astra" Mission Control redesign.
///
/// Layout (corner-anchored over the live 3D scene):
///   • top-left      mission title + live UTC clock + TRACKING pill + OS footer
///   • top-right     telemetry dashboard (total + ACTIVE/DEBRIS/DECAY) — `StatsPanel`
///   • bottom-left   contextual focus (NAME / ALT / VEL / INCL)
///   • bottom-right  classification legend (live counts per class)
///   • background    faint grid, a slow scanline + footer coord strip overlay
class HUDOverlay: SKScene {

    // MARK: - UI Components

    private var backgroundLayer: SKNode!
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

    /// Names pinned to the ISS, the geostationary belt and the planets; placed by the view every frame.
    let sceneLabels = SceneLabels()

    /// The moment the scene shows (the view's simulated clock), how fast it runs, and when the
    /// catalogue was downloaded — all set by the view.
    var simDate = Date()
    var timeScale: Double = 100 { didSet { speedLabel?.text = String(format: "%.0f× SPEED", timeScale) } }
    var catalogDate: Date?

    // Settings
    var infoDensity: InfoDensity = .moderate {
        didSet { updateVisibility() }
    }

    // Update timer
    private var updateTimer: Timer?
    private let updateInterval: TimeInterval = 0.5

    // Current state
    private var currentAltitude: Double = 400  // km
    private var currentVelocity: Double = 7.8  // km/s
    private var currentInclination: Double = 51.6 // deg (focused object)
    private var currentFocusName: String = "DEEP SPACE"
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

    private let ageFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "en_US")
        f.unitsStyle = .full
        return f
    }()

    private let version = Bundle(for: HUDOverlay.self).infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"

    // MARK: - Initialization

    override init(size: CGSize) {
        super.init(size: size)
        setupUI()
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        setupUI()
    }

    // MARK: - Setup

    private func setupUI() {
        self.backgroundColor = .clear
        self.scaleMode = .resizeFill

        // Register bundled JetBrains Mono (falls back to system mono if missing)
        MissionControlTheme.registerFonts(in: Bundle(for: HUDOverlay.self))

        setupBackground()
        sceneLabels.zPosition = -50            // under the panels
        addChild(sceneLabels)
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

        // Fact overlay (bottom center)
        factOverlay = FactOverlay()
        addChild(factOverlay)

        // Footer: exactly what is (and isn't) on screen — rewritten from the census each tick —
        // and what isn't to scale.
        footerStrip = SKLabelNode.hudLabel("LOADING CATALOG…",
                                           size: 10, color: MissionControlTheme.textMuted.withAlphaComponent(0.9),
                                           hAlign: .center, vAlign: .bottom)
        addChild(footerStrip)
        footerScale = SKLabelNode.hudLabel(Self.scaleStatement,
                                           size: 10, color: MissionControlTheme.textMuted.withAlphaComponent(0.9),
                                           hAlign: .center, vAlign: .bottom)
        addChild(footerScale)

        // Ambient ticker (slim one-liner above the footer strip)
        ambientTicker = AmbientTicker()
        addChild(ambientTicker)

        layoutComponents()
        startUpdateTimer()
        updateVisibility()
        presentBootSequence()
    }

    private var bootOverlay: BootSequenceOverlay?

    /// Show the boot sequence on first appearance, then fade into the live HUD.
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
        gridOverlay.strokeColor = MissionControlTheme.primaryCyan.withAlphaComponent(0.04)
        gridOverlay.lineWidth = 0.5
        gridOverlay.alpha = 1
        backgroundLayer.addChild(gridOverlay)

        // Slow scanline sweeping top → bottom
        scanline = SKShapeNode()
        scanline.fillColor = MissionControlTheme.primarySoft.withAlphaComponent(0.05)
        scanline.strokeColor = .clear
        scanline.zPosition = 1
        backgroundLayer.addChild(scanline)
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

        // TRACKING pill (right side)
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
                                        color: MissionControlTheme.primarySoft.withAlphaComponent(0.6))
    }

    /// "v1.3.2 · CATALOGUE: CELESTRAK, UPDATED 2 HOURS AGO"
    private func provenance() -> String {
        let source = catalogDate.map { "CELESTRAK, UPDATED " + ageFormatter.localizedString(for: $0, relativeTo: Date()) }
            ?? "BUNDLED COPY"
        return "v\(version)   ·   " + "CATALOGUE: \(source)".uppercased()
    }

    // MARK: - Layout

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
        factOverlay.position = CGPoint(x: size.width / 2 - 160, y: 96)
        footerStrip.position = CGPoint(x: size.width / 2, y: 21)
        footerScale.position = CGPoint(x: size.width / 2, y: 6)

        // Ambient ticker sits just above the footer, left-anchored from center.
        ambientTicker.position = CGPoint(x: size.width / 2 - 150, y: 50)

        rebuildBackground()
    }

    private func rebuildBackground() {
        // Grid spanning the screen
        let gridPath = CGMutablePath()
        let stepX: CGFloat = 33.3, stepY: CGFloat = 30
        var x: CGFloat = 0
        while x <= size.width { gridPath.move(to: CGPoint(x: x, y: 0)); gridPath.addLine(to: CGPoint(x: x, y: size.height)); x += stepX }
        var y: CGFloat = 0
        while y <= size.height { gridPath.move(to: CGPoint(x: 0, y: y)); gridPath.addLine(to: CGPoint(x: size.width, y: y)); y += stepY }
        gridOverlay.path = gridPath

        // Scanline bar + animation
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
        guard missionPanel != nil else { return }
        layoutComponents()
        bootOverlay?.relayout(size: size)
    }

    // MARK: - Update Timer

    /// Start (or restart) the HUD update timer. Idempotent — safe to call from
    /// `startAnimation()` after a prior `stopAnimation()`.
    func startUpdateTimer() {
        updateTimer?.invalidate()
        updateTimer = Timer.scheduledTimer(withTimeInterval: updateInterval, repeats: true) { [weak self] _ in
            self?.updateDisplay()
        }
    }

    private var tickCounter = 0

    /// The honest one-liner: what the dots are, where they come from, and what's missing.
    /// 1.2 M = ESA's estimate of 1–10 cm debris (Space Environment Report 2025) — too small to track.
    static func trackingStatement(_ c: SatelliteManager.OrbitalCensus) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal
        func n(_ v: Int) -> String { f.string(from: NSNumber(value: v)) ?? "\(v)" }
        var parts = ["SHOWING \(n(c.total)) CATALOGUED OBJECTS (CELESTRAK)",
                     "\(n(c.total - c.approximate)) ON THEIR PUBLISHED ORBITS"]
        if c.approximate > 0 {
            parts.append("\(n(c.approximate)) AT AN ESTIMATED POSITION ON THEIR REAL ORBIT")
        }
        return parts.joined(separator: "   ·   ")
    }

    /// Second footer line: what isn't to scale, and what isn't there at all.
    static let scaleStatement = ["DOTS ENLARGED SO YOU CAN SEE THEM",
                                 "PLANETS IN THEIR TRUE DIRECTION, SHOWN CLOSER",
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
            ambientTicker.rotate(census: census)
        }
    }

    // MARK: - Visibility

    private func updateVisibility() {
        sceneLabels.alpha = infoDensity == .minimal ? 0 : 1
        defer { footerScale?.alpha = footerStrip.alpha }
        switch infoDensity {
        case .minimal:
            statsPanel.alpha = 1; focusPanel.alpha = 1; legendPanel.alpha = 0.0
            missionPanel.alpha = 1; osFooter?.alpha = 0
            infoCard.alpha = 0; factOverlay.alpha = 0
            gridOverlay.alpha = 0; scanline.alpha = 0; footerStrip.alpha = 0
            ambientTicker?.alpha = 0
        case .moderate:
            statsPanel.alpha = 1; focusPanel.alpha = 1; legendPanel.alpha = 1
            missionPanel.alpha = 1; osFooter?.alpha = 1
            factOverlay.alpha = 0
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

    /// Update satellite count
    func updateStats(count: Int) {
        satelliteCount = count
    }

    /// Update camera position data
    func updateCamera(altitude: Double, velocity: Double) {
        currentAltitude = altitude
        currentVelocity = velocity
        currentZone = zoneForAltitude(altitude)
    }

    /// Update the orbital census used by the telemetry dashboard + classification legend.
    func updateCensus(_ census: SatelliteManager.OrbitalCensus) {
        self.census = census
    }

    /// Update the contextual-focus readout (bottom-left panel).
    func updateFocus(name: String, inclination: Double) {
        currentFocusName = name
        currentInclination = inclination
    }

    /// Show a satellite info card
    func showSatellite(_ satellite: NotableSatellite) {
        guard infoDensity != .minimal else { return }
        infoCard.showSatellite(satellite)
    }

    /// Show orbital zone info
    func showZone(_ zone: OrbitalZone) {
        guard infoDensity != .minimal else { return }
        currentZone = zone
        infoCard.showZone(zone)
    }

    /// Hide info card
    func hideInfoCard() {
        infoCard.hide()
    }

    /// Show a fact
    func showFact(_ fact: EducationalFact) {
        guard infoDensity == .educational else { return }
        factOverlay.showFact(fact)
    }

    /// Enable/disable educational facts
    func setEducationalFacts(enabled: Bool, frequency: FactOverlay.FactFrequency = .medium) {
        factOverlay.setAutoShow(enabled)
        factOverlay.updateFrequency(frequency)
    }

    // MARK: - Helpers

    private func zoneForAltitude(_ altitude: Double) -> OrbitalZone {
        if altitude <= 2000 {
            return .leo
        } else if altitude <= 35786 {
            return .meo
        } else {
            return .geo
        }
    }

    // MARK: - Cleanup

    /// Stop update timer - called when screensaver is disabled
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

    /// Legacy update method for compatibility
    func updateTarget(_ name: String, coordinates: String) {
        if let satellite = NotableSatellites.find(name: name) {
            showSatellite(satellite)
        }
    }

    /// Legacy update method for compatibility
    func updateStats(satelliteCount: Int, fps: Int) {
        self.satelliteCount = satelliteCount
    }
}

// MARK: - ContextualFocusPanel (bottom-left)

/// Bottom-left focus readout: NAME / ALTITUDE / VELOCITY / INCLINATION.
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
        nameValue = .hudLabel("DEEP SPACE", size: 11, color: MissionControlTheme.gold, hAlign: .right)
        altValue  = .hudLabel("0 KM", size: 11, color: MissionControlTheme.white, hAlign: .right)
        velValue  = .hudLabel("0 KM/S", size: 11, color: MissionControlTheme.white, hAlign: .right)
        incValue  = .hudLabel("0°", size: 11, color: MissionControlTheme.white, hAlign: .right)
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

        let header = SKLabelNode.hudLabel("◎ CONTEXTUAL_FOCUS", size: 9,
                                          color: MissionControlTheme.gold)
        header.position = CGPoint(x: 14, y: h - 18)
        c.addChild(header)

        let rows: [(String, SKLabelNode)] = [("NAME", nameValue), ("ALTITUDE", altValue),
                                             ("VELOCITY", velValue), ("INCLINATION", incValue)]
        var y = h - 40
        for (label, value) in rows {
            let l = SKLabelNode.hudLabel(label, size: 10, color: MissionControlTheme.textMut)
            l.position = CGPoint(x: 14, y: y)
            c.addChild(l)
            value.position = CGPoint(x: w - 14, y: y)
            c.addChild(value)
            // hairline under each row except last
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

/// Bottom-right legend: color chip + class code + live count, then a plain-English description,
/// one row per `SatelliteClass`.
final class ClassificationLegend: SKNode {

    static let panelWidth: CGFloat = 320

    private let panel: GlassPanel
    private var countLabels: [String: SKLabelNode] = [:]

    private static let rows = SatelliteClass.legendOrder
    private static let rowHeight: CGFloat = 46
    private static var panelHeight: CGFloat { 30 + CGFloat(rows.count) * rowHeight + 4 }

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

            let code = SKLabelNode.hudLabel(cls.legendCode, size: 10, color: MissionControlTheme.white)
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
        let f = NumberFormatter(); f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

// MARK: - SceneLabels (pinned to the 3D scene)

/// Names pinned to things in the scene — the ISS, the geostationary belt, the planets — so a viewer
/// can tell what they're looking at. The view calls `update` every frame from SceneKit's render
/// thread with a projection that returns nil for points behind the camera or behind Earth.
final class SceneLabels: SKNode {

    struct Planet { let name: String; let km: Double; let center: SIMD3<Double>; let edge: SIMD3<Double> }

    private let issMarker = SKNode()
    private let geoMarker = SKNode()
    private let geoTitle = SKLabelNode.hudLabel("GEOSTATIONARY BELT · 35,786 KM UP", size: 10,
                                                color: MissionControlTheme.white, weight: .bold)
    private let geoDetail = SKLabelNode.hudLabel("ONE ORBIT A DAY, SO EACH SATELLITE HANGS OVER ONE SPOT",
                                                 size: 9, color: MissionControlTheme.textSec)
    private var geoAngle: Double?
    private var planetMarkers: [String: (node: SKNode, name: SKLabelNode, detail: SKLabelNode)] = [:]

    override init() {
        super.init()
        let gold = SatelliteClass.iss.hudColor
        let ring = SKShapeNode(circleOfRadius: 11)
        ring.strokeColor = gold
        ring.lineWidth = 1.2
        issMarker.addChild(ring)
        let issLabel = SKLabelNode.hudLabel("ISS · CREWED", size: 10, color: gold, weight: .bold)
        issLabel.position = CGPoint(x: 17, y: 0)
        issMarker.addChild(issLabel)

        let dot = SKShapeNode(circleOfRadius: 3)
        dot.strokeColor = MissionControlTheme.white
        geoMarker.addChild(dot)
        let tick = SKShapeNode(rect: CGRect(x: -0.5, y: 5, width: 1, height: 18))
        tick.fillColor = MissionControlTheme.white.withAlphaComponent(0.6)
        tick.strokeColor = .clear
        geoMarker.addChild(tick)
        geoTitle.position = CGPoint(x: 0, y: 44)
        geoDetail.position = CGPoint(x: 0, y: 31)
        geoMarker.addChild(geoTitle)
        geoMarker.addChild(geoDetail)

        for node in [issMarker, geoMarker] { node.alpha = 0; addChild(node) }
    }

    required init?(coder aDecoder: NSCoder) { return nil }

    func update(size: CGSize, earth: CGPoint, iss: SIMD3<Double>?, planets: [Planet],
                project: (SIMD3<Double>) -> CGPoint?) {
        let screen = CGRect(origin: .zero, size: size).insetBy(dx: 20, dy: 20)

        let issPoint = iss.flatMap(project).flatMap { screen.contains($0) ? $0 : nil }
        if let p = issPoint { issMarker.position = p }
        fade(issMarker, visible: issPoint != nil)

        // The belt: a point on the ring well inside the screen and as far from Earth as possible. Keep
        // it until it leaves view, then fade out before picking another, so the label never hops.
        let r = Astro.geostationaryRadiusKm * Astro.sceneUnitsPerKm
        let safe = CGRect(x: size.width * 0.12, y: size.height * 0.22, width: size.width * 0.76, height: size.height * 0.56)
        let planetPoints = planets.compactMap { project($0.center) }
        func onRing(_ a: Double) -> CGPoint? { project(Astro.scene(SIMD3(cos(a), sin(a), 0)) * r) }
        func usable(_ a: Double) -> CGPoint? {      // inside the safe area and clear of the planets' labels
            onRing(a).flatMap { p in
                safe.contains(p) && planetPoints.allSatisfy { hypot($0.x - p.x, $0.y - p.y) > 260 } ? p : nil
            }
        }
        if geoAngle.flatMap(usable) == nil, geoMarker.alpha < 0.05 {
            geoAngle = stride(from: 0.0, to: 2 * Double.pi, by: Double.pi / 36)
                .compactMap { a in usable(a).map { (a, hypot($0.x - earth.x, $0.y - earth.y)) } }
                .max { $0.1 < $1.1 }?.0
        }
        if let a = geoAngle, let p = onRing(a) {
            geoMarker.position = p
            let align: SKLabelHorizontalAlignmentMode = p.x > size.width / 2 ? .right : .left
            geoTitle.horizontalAlignmentMode = align
            geoDetail.horizontalAlignmentMode = align
        }
        fade(geoMarker, visible: geoAngle.flatMap(usable) != nil)

        for planet in planets {
            let m = marker(for: planet.name)
            guard let c = project(planet.center), screen.contains(c) else { fade(m.node, visible: false); continue }
            let e = project(planet.edge) ?? c
            let radius = hypot(e.x - c.x, e.y - c.y)
            m.detail.text = "\(Self.distance(planet.km)) AWAY · TRUE DIRECTION, SHOWN CLOSER"
            let textWidth: CGFloat = 290
            let align: SKLabelHorizontalAlignmentMode
            if c.x + radius + 12 + textWidth < size.width - 20 {
                m.node.position = CGPoint(x: c.x + radius + 12, y: c.y); align = .left
            } else if c.x - radius - 12 - textWidth > 20 {
                m.node.position = CGPoint(x: c.x - radius - 12, y: c.y); align = .right
            } else {
                m.node.position = CGPoint(x: c.x, y: min(c.y + radius + 18, size.height - 40)); align = .center
            }
            m.name.horizontalAlignmentMode = align
            m.detail.horizontalAlignmentMode = align
            fade(m.node, visible: true)
        }
    }

    private func marker(for name: String) -> (node: SKNode, name: SKLabelNode, detail: SKLabelNode) {
        if let m = planetMarkers[name] { return m }
        let node = SKNode()
        let title = SKLabelNode.hudLabel(name.uppercased(), size: 11, color: MissionControlTheme.white, weight: .bold)
        title.position = CGPoint(x: 0, y: 7)
        let detail = SKLabelNode.hudLabel("", size: 9, color: MissionControlTheme.textSec)
        detail.position = CGPoint(x: 0, y: -7)
        node.addChild(title)
        node.addChild(detail)
        node.alpha = 0
        addChild(node)
        planetMarkers[name] = (node, title, detail)
        return (node, title, detail)
    }

    private func fade(_ node: SKNode, visible: Bool) {
        node.alpha += ((visible ? 1 : 0) - node.alpha) * 0.12
    }

    static func distance(_ km: Double) -> String {
        km >= 1e9 ? String(format: "%.1f BILLION KM", km / 1e9) : String(format: "%.0f MILLION KM", km / 1e6)
    }
}

// MARK: - BootSequenceOverlay

/// Opening "systems online" sequence: title + typed telemetry boot log + progress
/// line, shown for the first few seconds then faded out into the live scene.
final class BootSequenceOverlay: SKNode {

    private let backdrop: SKShapeNode
    private let titleLabel: SKLabelNode
    private let subtitleLabel: SKLabelNode
    private let logLabel: SKLabelNode
    private let progressTrack: SKShapeNode
    private let progressFill: SKShapeNode
    private let progressPct: SKLabelNode
    private var screenSize: CGSize

    private let logLines = [
        "Loading TLE catalog… 23,418 objects",
        "Propagating orbits (SGP4)…",
        "Renderer: SceneKit + Metal",
        "Connecting to Global Relay Network…",
        "Tracking online."
    ]

    init(size: CGSize) {
        screenSize = size
        backdrop = SKShapeNode(rect: CGRect(origin: .zero, size: size))
        titleLabel = .hudLabel("NATURE'S CALM  vs.  HUMANITY'S NOISE", size: 22,
                               color: MissionControlTheme.primarySoftColor, weight: .bold,
                               hAlign: .center, vAlign: .center)
        subtitleLabel = .hudLabel("REAL-TIME VISUALIZATION OF 23,000+ OBJECTS ORBITING EARTH · DATA: CELESTRAK · SGP4",
                                  size: 9, color: MissionControlTheme.textSec, hAlign: .center, vAlign: .center)
        logLabel = .hudLabel("", size: 11, color: MissionControlTheme.primaryCyan, hAlign: .left, vAlign: .top)
        progressTrack = SKShapeNode()
        progressFill = SKShapeNode()
        progressPct = .hudLabel("0%", size: 10, color: MissionControlTheme.primarySoftColor, hAlign: .right, vAlign: .center)
        super.init()
        setupUI()
    }

    required init?(coder aDecoder: NSCoder) {
        screenSize = .zero
        backdrop = SKShapeNode(); titleLabel = SKLabelNode(); subtitleLabel = SKLabelNode()
        logLabel = SKLabelNode(); progressTrack = SKShapeNode(); progressFill = SKShapeNode()
        progressPct = SKLabelNode()
        super.init(coder: aDecoder)
        setupUI()
    }

    private func setupUI() {
        backdrop.fillColor = NSColor(red: 5/255, green: 10/255, blue: 20/255, alpha: 0.92)
        backdrop.strokeColor = .clear
        addChild(backdrop)

        logLabel.numberOfLines = 0
        logLabel.preferredMaxLayoutWidth = 360

        [titleLabel, subtitleLabel, logLabel, progressTrack, progressFill, progressPct].forEach { addChild($0) }
        relayout(size: screenSize)
    }

    func relayout(size: CGSize) {
        screenSize = size
        backdrop.path = CGPath(rect: CGRect(origin: .zero, size: size), transform: nil)
        let cx = size.width / 2, cy = size.height / 2
        titleLabel.position = CGPoint(x: cx, y: cy + 80)
        subtitleLabel.position = CGPoint(x: cx, y: cy + 50)
        logLabel.position = CGPoint(x: cx - 180, y: cy - 10)

        let barW: CGFloat = 360, barH: CGFloat = 3
        let barX = cx - barW / 2, barY = cy - 90
        progressTrack.path = CGPath(rect: CGRect(x: barX, y: barY, width: barW, height: barH), transform: nil)
        progressTrack.fillColor = MissionControlTheme.textMuted.withAlphaComponent(0.25)
        progressTrack.strokeColor = .clear
        progressPct.position = CGPoint(x: barX + barW, y: barY + 14)
        updateProgress(0, barX: barX, barY: barY, barW: barW, barH: barH)
    }

    private func updateProgress(_ p: CGFloat, barX: CGFloat, barY: CGFloat, barW: CGFloat, barH: CGFloat) {
        progressFill.path = CGPath(rect: CGRect(x: barX, y: barY, width: barW * p, height: barH), transform: nil)
        progressFill.fillColor = MissionControlTheme.primaryCyan
        progressFill.strokeColor = .clear
        progressPct.text = "\(Int(p * 100))%"
    }

    /// Run the sequence (~4s), then fade out and call `completion`.
    func start(completion: @escaping () -> Void) {
        let cx = screenSize.width / 2, cy = screenSize.height / 2
        let barW: CGFloat = 360, barH: CGFloat = 3
        let barX = cx - barW / 2, barY = cy - 90

        var actions: [SKAction] = [.wait(forDuration: 0.4)]
        var shown = ""
        let perLine = 0.55
        for (i, line) in logLines.enumerated() {
            actions.append(.run { [weak self] in
                shown += (shown.isEmpty ? "" : "\n") + "[BOOT] " + line
                self?.logLabel.text = shown
                let p = CGFloat(i + 1) / CGFloat(self?.logLines.count ?? 1)
                self?.updateProgress(p, barX: barX, barY: barY, barW: barW, barH: barH)
            })
            actions.append(.wait(forDuration: perLine))
        }
        actions.append(.wait(forDuration: 0.4))
        actions.append(.fadeOut(withDuration: 0.6))
        actions.append(.run { completion() })
        run(.sequence(actions))
    }
}

// MARK: - AmbientTicker (bottom-center, always-on)

/// Slim one-line ambient ticker: a small pulsing dot + rotating text — a census
/// stat or a short educational one-liner. Matches the Stitch "Orbital Ambient Ticker".
final class AmbientTicker: SKNode {

    private let dot: SKShapeNode
    private let label: SKLabelNode
    private var rotateIndex = 0

    override init() {
        dot = SKShapeNode(circleOfRadius: 3)
        label = .hudLabel("", size: 9, color: MissionControlTheme.textSec, hAlign: .left, vAlign: .center)
        super.init()
        dot.fillColor = MissionControlTheme.primaryCyan
        dot.strokeColor = .clear
        dot.position = CGPoint(x: 0, y: 0)
        addChild(dot)
        label.position = CGPoint(x: 12, y: 0)
        addChild(label)
        dot.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.3, duration: 1.2), .fadeAlpha(to: 1.0, duration: 1.2)
        ])))
    }

    required init?(coder aDecoder: NSCoder) {
        dot = SKShapeNode(); label = SKLabelNode()
        super.init(coder: aDecoder)
    }

    /// Advance to the next ticker message. Alternates census stats with facts.
    func rotate(census: SatelliteManager.OrbitalCensus?) {
        rotateIndex += 1
        let useStat = (rotateIndex % 2 == 0)
        if useStat, let c = census {
            var stats = [
                "STARLINK · \(format(c.starlink)) tracked",
                "DEBRIS · \(format(c.debris)) dead satellites, rocket bodies and fragments",
                "ACTIVE · \(format(c.activeTotal)) functioning craft",
                "TRACKED · \(format(c.total)) total objects",
                "UNTRACKED · ~1.2 million fragments of 1–10 cm, too small to follow (ESA estimate)"
            ]
            if c.approximate > 0 {
                stats.append("EST. POSITION · \(format(c.approximate)) have no published orbit: real altitude and tilt, estimated position")
            }
            setText(stats[(rotateIndex / 2) % stats.count], color: MissionControlTheme.primaryCyan)
        } else {
            setText(EducationalFacts.randomFact().text, color: MissionControlTheme.textSec)
        }
    }

    private func setText(_ text: String, color: SKColor) {
        dot.fillColor = color
        label.text = text
        label.removeAllActions()
        label.alpha = 0
        label.run(.fadeIn(withDuration: 0.4))
    }

    private func format(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}
