import SpriteKit

/// Top-right **telemetry dashboard** (Astra HUD): total tracked objects with
/// `ACTIVE` + `DEBRIS` (= total) separated by a vertical hairline from `EST. POSITION`
/// (the overlapping catalog-placed subset with no published TLE).
class StatsPanel: SKNode {

    static let panelWidth: CGFloat = 260
    static let panelHeight: CGFloat = 104

    private let panel: GlassPanel
    private let totalLabel: SKLabelNode
    private let activeValue: SKLabelNode
    private let debrisValue: SKLabelNode
    private let approxValue: SKLabelNode

    private var displayedTotal = 0

    override init() {
        panel = GlassPanel(size: CGSize(width: StatsPanel.panelWidth, height: StatsPanel.panelHeight))
        totalLabel = .hudLabel("0", size: 28, color: MissionControlTheme.primarySoftColor,
                               weight: .bold, hAlign: .right)
        activeValue = .hudLabel("—", size: 11, color: MissionControlTheme.activeStatColor, weight: .bold)
        debrisValue = .hudLabel("—", size: 11, color: MissionControlTheme.debrisStatColor, weight: .bold)
        approxValue = .hudLabel("—", size: 11, color: MissionControlTheme.textSec)
        super.init()
        setupUI()
    }

    required init?(coder aDecoder: NSCoder) {
        panel = GlassPanel(size: CGSize(width: StatsPanel.panelWidth, height: StatsPanel.panelHeight))
        totalLabel = SKLabelNode(); activeValue = SKLabelNode()
        debrisValue = SKLabelNode(); approxValue = SKLabelNode()
        super.init(coder: aDecoder)
        setupUI()
    }

    private func setupUI() {
        let w = StatsPanel.panelWidth, h = StatsPanel.panelHeight
        addChild(panel)
        let c = panel.content

        let header = SKLabelNode.hudLabel("TRACKED OBJECTS", size: 9,
                                          color: MissionControlTheme.textMut, hAlign: .right)
        header.position = CGPoint(x: w - 14, y: h - 18)
        c.addChild(header)

        totalLabel.position = CGPoint(x: w - 46, y: h - 42)
        c.addChild(totalLabel)

        let objs = SKLabelNode.hudLabel("OBJS", size: 8,
                                        color: MissionControlTheme.primarySoft.withAlphaComponent(0.5),
                                        hAlign: .right)
        objs.position = CGPoint(x: w - 14, y: h - 36)
        c.addChild(objs)

        // Horizontal divider
        let div = SKShapeNode(rect: CGRect(x: 14, y: h - 58, width: w - 28, height: 1))
        div.fillColor = MissionControlTheme.hairlineColor
        div.strokeColor = .clear
        c.addChild(div)

        // Left pair: ACTIVE + DEBRIS (= total)
        let primaryCols: [(CGFloat, String, SKLabelNode)] = [
            (14, "ACTIVE", activeValue),
            (86, "DEBRIS", debrisValue),
        ]
        for (x, title, value) in primaryCols {
            let t = SKLabelNode.hudLabel(title, size: 8, color: MissionControlTheme.textMut)
            t.position = CGPoint(x: x, y: h - 72)
            c.addChild(t)
            value.position = CGPoint(x: x, y: h - 88)
            c.addChild(value)
        }

        // Vertical hairline separating the ACTIVE/DEBRIS split from the EST. POSITION subset
        let vDiv = SKShapeNode(rect: CGRect(x: 156, y: h - 94, width: 1, height: 28))
        vDiv.fillColor = MissionControlTheme.hairlineColor
        vDiv.strokeColor = .clear
        c.addChild(vDiv)

        let estTitle = SKLabelNode.hudLabel("EST. POSITION", size: 8, color: MissionControlTheme.textMut)
        estTitle.position = CGPoint(x: 168, y: h - 72)
        c.addChild(estTitle)
        approxValue.position = CGPoint(x: 168, y: h - 88)
        c.addChild(approxValue)
    }

    // MARK: - Update

    func update(census: SatelliteManager.OrbitalCensus) {
        animateTotal(to: census.total)
        activeValue.text = format(census.activeTotal)
        debrisValue.text = format(census.debris)
        approxValue.text = format(census.approximate)
    }

    private func animateTotal(to target: Int) {
        guard target != displayedTotal else { return }
        let start = displayedTotal
        displayedTotal = target
        let duration: TimeInterval = 0.5
        let action = SKAction.customAction(withDuration: duration) { [weak self] _, elapsed in
            let p = Double(elapsed) / duration
            let v = Int(Double(start) + (Double(target - start) * min(1, p)))
            self?.totalLabel.text = self?.format(v)
        }
        totalLabel.run(action)
    }

    private static let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f
    }()

    private func format(_ n: Int) -> String {
        Self.numberFormatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}
