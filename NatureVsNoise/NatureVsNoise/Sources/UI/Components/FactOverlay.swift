import SpriteKit

/// Overlay card for displaying educational facts in Educational HUD density mode.
class FactOverlay: SKNode {

    static let cardWidth: CGFloat = 440
    static let cardHeight: CGFloat = 72

    // MARK: - UI Elements

    private var panel: GlassPanel!
    private var iconLabel: SKLabelNode!
    private var factLabel: SKLabelNode!
    private var categoryLabel: SKLabelNode!

    // State
    private var isShowing = false
    private var currentFact: EducationalFact?
    private var dismissTimer: Timer?
    private var showTimer: Timer?

    // Settings
    var autoShowFacts = true
    var factFrequency: FactFrequency = .medium

    enum FactFrequency: TimeInterval {
        case low = 30
        case medium = 20
        case high = 10
    }

    // MARK: - Initialization

    override init() {
        super.init()
        setupUI()
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        setupUI()
    }

    deinit {
        stopAutoShow()
    }

    // MARK: - Setup

    private func setupUI() {
        let w = Self.cardWidth
        let h = Self.cardHeight

        panel = GlassPanel(size: CGSize(width: w, height: h),
                           borderColor: MissionControlTheme.primaryCyan.withAlphaComponent(0.35),
                           showBrackets: true)
        panel.alpha = 0
        addChild(panel)

        let c = panel.content

        iconLabel = SKLabelNode(fontNamed: MissionControlTheme.hudFontName())
        iconLabel.fontSize = 20
        iconLabel.text = "🛰️"
        iconLabel.horizontalAlignmentMode = .center
        iconLabel.verticalAlignmentMode = .center
        iconLabel.position = CGPoint(x: 28, y: h / 2)
        c.addChild(iconLabel)

        categoryLabel = SKLabelNode.hudLabel("", size: 9, color: MissionControlTheme.cyan, weight: .bold)
        categoryLabel.position = CGPoint(x: 52, y: h - 18)
        c.addChild(categoryLabel)

        factLabel = SKLabelNode.hudLabel("", size: 11, color: MissionControlTheme.white, vAlign: .top)
        factLabel.position = CGPoint(x: 52, y: h - 30)
        factLabel.numberOfLines = 0
        factLabel.preferredMaxLayoutWidth = w - 68
        c.addChild(factLabel)
    }

    // MARK: - Show / Hide

    func showNextFact() {
        guard !isShowing else { return }
        showFact(EducationalFacts.randomFact())
    }

    func showFact(_ fact: EducationalFact) {
        guard !isShowing else { return }

        currentFact = fact
        isShowing = true

        iconLabel.text = fact.emoji
        categoryLabel.text = fact.category.rawValue.uppercased()
        factLabel.text = fact.text

        panel.removeAllActions()
        panel.alpha = 0
        panel.run(.fadeIn(withDuration: 0.45))

        dismissTimer?.invalidate()
        dismissTimer = Timer.scheduledTimer(withTimeInterval: fact.duration, repeats: false) { [weak self] _ in
            self?.hideFact()
        }
    }

    func hideFact() {
        guard isShowing else { return }
        dismissTimer?.invalidate()
        dismissTimer = nil

        panel.removeAllActions()
        panel.run(.sequence([
            .fadeOut(withDuration: 0.45),
            .run { [weak self] in
                self?.isShowing = false
                self?.currentFact = nil
            }
        ]))
    }

    // MARK: - Auto-Show Timer

    func startAutoShow() {
        guard autoShowFacts else { return }
        stopAutoShow()

        // Show first fact after 5 s, then schedule the repeating cadence unconditionally
        // (`showNextFact()` guards against overlapping while a fact is already visible).
        showTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.showNextFact()
            self.scheduleFacts()
        }
    }

    private func scheduleFacts() {
        guard autoShowFacts else { return }
        showTimer?.invalidate()
        showTimer = Timer.scheduledTimer(withTimeInterval: factFrequency.rawValue, repeats: true) { [weak self] _ in
            self?.showNextFact()
        }
    }

    func stopAutoShow() {
        showTimer?.invalidate()
        showTimer = nil
        dismissTimer?.invalidate()
        dismissTimer = nil
        panel?.removeAllActions()
        panel?.alpha = 0
        isShowing = false
        currentFact = nil
    }

    // MARK: - Update Settings

    func updateFrequency(_ frequency: FactFrequency) {
        factFrequency = frequency
        if autoShowFacts { startAutoShow() }
    }

    func setAutoShow(_ enabled: Bool) {
        autoShowFacts = enabled
        if enabled {
            startAutoShow()
        } else {
            stopAutoShow()
        }
    }
}
