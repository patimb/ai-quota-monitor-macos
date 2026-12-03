import AppKit
import QuartzCore

// MARK: - Animated OLED Progress Bar

@MainActor
final class QuotaProgressBarView: NSView {
    private let trackLayer = CALayer()
    private let fillMaskLayer = CALayer()
    private let fillGradientLayer = CAGradientLayer()
    private let shimmerLayer = CAGradientLayer()
    private let resetFlashLayer = CALayer()

    private var accentColor: NSColor
    private var accentBrightColor: NSColor
    private var progress: CGFloat = 0.0
    private var isWorking: Bool = false
    private var alertLevel: QuotaAlertLevel = .normal
    private var isOffline: Bool = false

    init(accentColor: NSColor, accentBrightColor: NSColor) {
        self.accentColor = accentColor
        self.accentBrightColor = accentBrightColor
        super.init(frame: .zero)
        wantsLayer = true
        setupLayers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        guard let root = layer else { return }
        root.masksToBounds = false

        trackLayer.backgroundColor = NSColor(white: 1.0, alpha: 0.12).cgColor
        trackLayer.masksToBounds = true
        root.addSublayer(trackLayer)

        fillMaskLayer.backgroundColor = NSColor.white.cgColor
        fillGradientLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        fillGradientLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        fillGradientLayer.mask = fillMaskLayer
        fillGradientLayer.masksToBounds = true
        trackLayer.addSublayer(fillGradientLayer)

        shimmerLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        shimmerLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        shimmerLayer.colors = [
            NSColor.white.withAlphaComponent(0.0).cgColor,
            NSColor.white.withAlphaComponent(0.55).cgColor,
            NSColor.white.withAlphaComponent(0.0).cgColor,
        ]
        shimmerLayer.locations = [0.0, 0.5, 1.0]
        shimmerLayer.opacity = 0.0
        fillGradientLayer.addSublayer(shimmerLayer)

        resetFlashLayer.backgroundColor = NSColor.white.cgColor
        resetFlashLayer.opacity = 0.0
        fillGradientLayer.addSublayer(resetFlashLayer)

        applyColors()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let b = bounds
        let radius = b.height * 0.5
        trackLayer.frame = b
        trackLayer.cornerRadius = radius

        fillGradientLayer.frame = b
        fillGradientLayer.cornerRadius = radius

        updateFillMask(animated: false)

        let shimmerWidth = max(24.0, b.width * 0.42)
        shimmerLayer.frame = CGRect(x: -shimmerWidth, y: 0, width: shimmerWidth, height: b.height)
        resetFlashLayer.frame = b
        CATransaction.commit()

        if isWorking {
            startShimmerAnimation()
        }
    }

    func update(fraction: Double, isWorking: Bool, alertLevel: QuotaAlertLevel, isOffline: Bool) {
        let clamped = CGFloat(min(max(fraction, 0.0), 1.0))
        let workingChanged = self.isWorking != isWorking
        let appearanceChanged = self.alertLevel != alertLevel || self.isOffline != isOffline
        self.progress = clamped
        self.isWorking = isWorking
        self.alertLevel = alertLevel
        self.isOffline = isOffline

        updateFillMask(animated: true)

        if appearanceChanged {
            applyColors()
        }

        if workingChanged {
            if isWorking {
                startShimmerAnimation()
            } else {
                stopShimmerAnimation()
            }
        }
    }

    func playResetFlash(toFraction fraction: Double) {
        let clamped = CGFloat(min(max(fraction, 0.0), 1.0))
        self.progress = clamped
        let b = bounds
        let targetWidth = clamped > 0 ? max(min(b.height, b.width * clamped), b.width * clamped) : 0

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.28)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        fillMaskLayer.frame = CGRect(x: 0, y: 0, width: targetWidth, height: b.height)
        fillMaskLayer.cornerRadius = b.height * 0.5
        CATransaction.commit()

        resetFlashLayer.removeAnimation(forKey: "resetBarFlash")
        let flash = CABasicAnimation(keyPath: "opacity")
        flash.fromValue = 0.78
        flash.toValue = 0.0
        flash.duration = 0.44
        flash.timingFunction = CAMediaTimingFunction(name: .easeOut)
        resetFlashLayer.add(flash, forKey: "resetBarFlash")
    }

    private func applyColors() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        if isOffline {
            trackLayer.backgroundColor = NSColor(white: 1.0, alpha: 0.08).cgColor
            fillGradientLayer.colors = [
                NSColor(white: 0.45, alpha: 0.6).cgColor,
                NSColor(white: 0.55, alpha: 0.6).cgColor,
            ]
        } else if let gauge = alertLevel.gaugeColors {
            trackLayer.backgroundColor = NSColor(white: 1.0, alpha: 0.12).cgColor
            fillGradientLayer.colors = gauge.map(\.cgColor)
        } else {
            trackLayer.backgroundColor = NSColor(white: 1.0, alpha: 0.12).cgColor
            fillGradientLayer.colors = [
                accentColor.withAlphaComponent(0.85).cgColor,
                accentBrightColor.cgColor,
            ]
        }
        CATransaction.commit()
    }

    private func updateFillMask(animated: Bool) {
        let b = bounds
        let targetWidth = progress > 0 ? max(min(b.height, b.width * progress), b.width * progress) : 0
        let targetFrame = CGRect(x: 0, y: 0, width: targetWidth, height: b.height)

        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.08)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        } else {
            CATransaction.setDisableActions(true)
        }
        fillMaskLayer.frame = targetFrame
        fillMaskLayer.cornerRadius = b.height * 0.5
        CATransaction.commit()
    }

    private func startShimmerAnimation() {
        let b = bounds
        guard b.width > 0 else { return }
        shimmerLayer.removeAnimation(forKey: "shimmerSweep")
        shimmerLayer.opacity = 1.0

        let shimmerWidth = max(24.0, b.width * 0.42)
        let sweep = CABasicAnimation(keyPath: "transform.translation.x")
        sweep.fromValue = 0.0
        sweep.toValue = b.width + shimmerWidth * 1.4
        sweep.duration = 1.15
        sweep.repeatCount = .infinity
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        shimmerLayer.add(sweep, forKey: "shimmerSweep")
    }

    private func stopShimmerAnimation() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.2)
        shimmerLayer.opacity = 0.0
        CATransaction.commit()
        shimmerLayer.removeAnimation(forKey: "shimmerSweep")
    }
}

// MARK: - Red Pulsing Low-Quota Indicator (< 10%)

@MainActor
final class LowQuotaIndicatorView: NSView {
    private let pulseRingLayer = CAShapeLayer()
    private let coreDotLayer = CAShapeLayer()
    private var isActive: Bool = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setupLayers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        guard let root = layer else { return }
        root.masksToBounds = false

        let red = NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0)
        pulseRingLayer.fillColor = red.withAlphaComponent(0.55).cgColor
        pulseRingLayer.opacity = 0.0
        root.addSublayer(pulseRingLayer)

        coreDotLayer.fillColor = red.cgColor
        coreDotLayer.shadowColor = red.cgColor
        coreDotLayer.shadowRadius = 3.0
        coreDotLayer.shadowOpacity = 0.9
        coreDotLayer.shadowOffset = .zero
        root.addSublayer(coreDotLayer)

        isHidden = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let b = bounds
        let dotSize: CGFloat = min(b.width, b.height) * 0.68
        let dotRect = CGRect(
            x: (b.width - dotSize) * 0.5,
            y: (b.height - dotSize) * 0.5,
            width: dotSize,
            height: dotSize
        )
        coreDotLayer.frame = b
        coreDotLayer.path = CGPath(ellipseIn: dotRect, transform: nil)

        pulseRingLayer.frame = b
        pulseRingLayer.path = CGPath(ellipseIn: dotRect, transform: nil)
        CATransaction.commit()
    }

    private var level: QuotaAlertLevel = .critical

    /// Shows the pulsing dot in the level's color (hidden for .normal).
    func setLevel(_ newLevel: QuotaAlertLevel) {
        if newLevel.isAlert, newLevel != level, let color = newLevel.indicatorColor {
            level = newLevel
            pulseRingLayer.fillColor = color.withAlphaComponent(0.55).cgColor
            coreDotLayer.fillColor = color.cgColor
            coreDotLayer.shadowColor = color.cgColor
        }
        setActive(newLevel.isAlert)
    }

    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        isHidden = !active

        if active {
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 1.0
            scale.toValue = 2.3
            scale.duration = 0.95

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.85
            fade.toValue = 0.0
            fade.duration = 0.95

            let group = CAAnimationGroup()
            group.animations = [scale, fade]
            group.duration = 0.95
            group.repeatCount = .infinity
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            pulseRingLayer.add(group, forKey: "lowQuotaPulse")

            let corePulse = CABasicAnimation(keyPath: "opacity")
            corePulse.fromValue = 1.0
            corePulse.toValue = 0.45
            corePulse.duration = 0.55
            corePulse.autoreverses = true
            corePulse.repeatCount = .infinity
            corePulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            coreDotLayer.add(corePulse, forKey: "lowQuotaCorePulse")
        } else {
            pulseRingLayer.removeAllAnimations()
            coreDotLayer.removeAllAnimations()
        }
    }
}

// MARK: - Interactive Product Icon Badge (Short Tap + 1s Long Press)

@MainActor
final class AgentIconButtonView: NSView, NSGestureRecognizerDelegate {
    let kind: AgentKind
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?

    private let haloLayer = CAShapeLayer()
    private let resetRingLayer = CAShapeLayer()
    private let resetArcLayer = CAShapeLayer()
    private let badgeLayer = CALayer()
    private let iconImageView = NSImageView()
    private let checkmarkBadgeLayer = CALayer()
    private let checkmarkStrokeLayer = CAShapeLayer()

    private var clickRecognizer: NSClickGestureRecognizer!
    private var pressRecognizer: NSPressGestureRecognizer!

    private var isWorking: Bool = false
    private var showingCheckmark: Bool = false
    private let badgeDiameter: CGFloat
    private let iconAccentColor: NSColor
    private let iconAccentBrightColor: NSColor
    private let borderlessIdleStyle: Bool

    override var mouseDownCanMoveWindow: Bool { false }

    init(
        kind: AgentKind,
        badgeDiameter: CGFloat = 21.0,
        accentColor: NSColor? = nil,
        accentBrightColor: NSColor? = nil,
        borderlessIdleStyle: Bool = false
    ) {
        self.kind = kind
        self.badgeDiameter = badgeDiameter
        self.iconAccentColor = accentColor ?? kind.accentColor
        self.iconAccentBrightColor = accentBrightColor ?? kind.accentBrightColor
        self.borderlessIdleStyle = borderlessIdleStyle
        super.init(frame: .zero)
        wantsLayer = true
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        guard let root = layer else { return }
        root.masksToBounds = false

        haloLayer.fillColor = NSColor.clear.cgColor
        haloLayer.strokeColor = iconAccentColor.withAlphaComponent(0.75).cgColor
        haloLayer.lineWidth = 1.4
        haloLayer.opacity = 0.0
        root.addSublayer(haloLayer)

        resetRingLayer.fillColor = NSColor.clear.cgColor
        resetRingLayer.strokeColor = NSColor.white.withAlphaComponent(0.90).cgColor
        resetRingLayer.lineWidth = 1.6
        resetRingLayer.opacity = 0.0
        root.addSublayer(resetRingLayer)

        if borderlessIdleStyle {
            badgeLayer.backgroundColor = NSColor.clear.cgColor
            badgeLayer.borderColor = NSColor.clear.cgColor
            badgeLayer.borderWidth = 0.0
        } else {
            badgeLayer.backgroundColor = NSColor(srgbRed: 0.10, green: 0.11, blue: 0.15, alpha: 1.0).cgColor
            badgeLayer.borderColor = iconAccentColor.withAlphaComponent(0.35).cgColor
            badgeLayer.borderWidth = 0.85
        }
        badgeLayer.shadowColor = iconAccentColor.cgColor
        badgeLayer.shadowOffset = .zero
        badgeLayer.shadowRadius = 0.0
        badgeLayer.shadowOpacity = 0.0
        root.addSublayer(badgeLayer)

        resetArcLayer.fillColor = NSColor.clear.cgColor
        resetArcLayer.strokeColor = iconAccentBrightColor.blended(withFraction: 0.45, of: .white)?.cgColor
            ?? NSColor.white.cgColor
        resetArcLayer.lineWidth = 1.8
        resetArcLayer.lineCap = .round
        resetArcLayer.strokeEnd = 0.0
        resetArcLayer.opacity = 0.0
        root.addSublayer(resetArcLayer)

        let iconSize = borderlessIdleStyle ? badgeDiameter * 0.84 : badgeDiameter * 0.72
        iconImageView.image = AgentIcons.iconImage(for: kind, size: iconSize)
        iconImageView.imageScaling = .scaleProportionallyDown
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconImageView)

        NSLayoutConstraint.activate([
            iconImageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconImageView.widthAnchor.constraint(equalToConstant: iconSize),
            iconImageView.heightAnchor.constraint(equalToConstant: iconSize),
        ])

        checkmarkBadgeLayer.backgroundColor = NSColor(srgbRed: 0.13, green: 0.76, blue: 0.36, alpha: 1.0).cgColor
        checkmarkBadgeLayer.shadowColor = NSColor(srgbRed: 0.13, green: 0.85, blue: 0.42, alpha: 1.0).cgColor
        checkmarkBadgeLayer.shadowRadius = 5.0
        checkmarkBadgeLayer.shadowOpacity = 0.65
        checkmarkBadgeLayer.shadowOffset = .zero
        checkmarkBadgeLayer.opacity = 0.0
        root.addSublayer(checkmarkBadgeLayer)

        checkmarkStrokeLayer.fillColor = NSColor.clear.cgColor
        checkmarkStrokeLayer.strokeColor = NSColor.white.cgColor
        checkmarkStrokeLayer.lineWidth = 1.9
        checkmarkStrokeLayer.lineCap = .round
        checkmarkStrokeLayer.lineJoin = .round
        checkmarkStrokeLayer.strokeEnd = 0.0
        checkmarkBadgeLayer.addSublayer(checkmarkStrokeLayer)

        // Native gesture recognizers distinguish short tap from 1-second long press on Touch Bar & mouse.
        allowedTouchTypes = [.direct]

        pressRecognizer = NSPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        pressRecognizer.minimumPressDuration = 1.0
        pressRecognizer.allowableMovement = 14.0
        pressRecognizer.numberOfTouchesRequired = 1
        pressRecognizer.allowedTouchTypes = [.direct]
        pressRecognizer.delegate = self
        addGestureRecognizer(pressRecognizer)

        clickRecognizer = NSClickGestureRecognizer(target: self, action: #selector(handleShortTap(_:)))
        clickRecognizer.numberOfClicksRequired = 1
        clickRecognizer.numberOfTouchesRequired = 1
        clickRecognizer.allowedTouchTypes = [.direct]
        clickRecognizer.delegate = self
        addGestureRecognizer(clickRecognizer)
    }

    func gestureRecognizer(
        _ gestureRecognizer: NSGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: NSGestureRecognizer
    ) -> Bool {
        gestureRecognizer === clickRecognizer && otherGestureRecognizer === pressRecognizer
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let b = bounds
        let badgeRect = CGRect(
            x: (b.width - badgeDiameter) * 0.5,
            y: (b.height - badgeDiameter) * 0.5,
            width: badgeDiameter,
            height: badgeDiameter
        )

        badgeLayer.frame = badgeRect
        badgeLayer.cornerRadius = badgeDiameter * 0.5

        haloLayer.frame = badgeRect
        haloLayer.path = CGPath(ellipseIn: CGRect(origin: .zero, size: badgeRect.size), transform: nil)

        resetRingLayer.frame = badgeRect
        resetRingLayer.path = CGPath(ellipseIn: CGRect(origin: .zero, size: badgeRect.size), transform: nil)

        resetArcLayer.frame = badgeRect
        let arcPath = CGMutablePath()
        let center = CGPoint(x: badgeDiameter * 0.5, y: badgeDiameter * 0.5)
        arcPath.addArc(
            center: center,
            radius: badgeDiameter * 0.5,
            startAngle: .pi * 0.5,
            endAngle: .pi * 0.5 - (.pi * 2.0),
            clockwise: true
        )
        resetArcLayer.path = arcPath

        checkmarkBadgeLayer.frame = badgeRect
        checkmarkBadgeLayer.cornerRadius = badgeDiameter * 0.5

        checkmarkStrokeLayer.frame = CGRect(origin: .zero, size: badgeRect.size)
        let checkPath = CGMutablePath()
        let s = badgeDiameter
        checkPath.move(to: CGPoint(x: s * 0.28, y: s * 0.50))
        checkPath.addLine(to: CGPoint(x: s * 0.44, y: s * 0.34))
        checkPath.addLine(to: CGPoint(x: s * 0.74, y: s * 0.67))
        checkmarkStrokeLayer.path = checkPath

        CATransaction.commit()
    }

    func update(isWorking: Bool, showCheckmark: Bool) {
        if self.isWorking != isWorking {
            self.isWorking = isWorking
            if isWorking {
                startWorkingGlow()
            } else {
                stopWorkingGlow()
            }
        }

        if self.showingCheckmark != showCheckmark {
            self.showingCheckmark = showCheckmark
            if showCheckmark {
                presentStopCheckmark()
            } else {
                dismissStopCheckmark()
            }
        }
    }

    @objc private func handleShortTap(_ recognizer: NSClickGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        animateTapBounce()
        onTap?()
    }

    @objc private func handleLongPress(_ recognizer: NSPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        onLongPress?()
    }

    func playResetFeedback() {
        badgeLayer.removeAnimation(forKey: "resetPop")
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = [1.0, 1.18, 0.96, 1.0]
        pop.keyTimes = [0.0, 0.35, 0.72, 1.0]
        pop.duration = 0.34
        pop.timingFunction = CAMediaTimingFunction(name: .easeOut)
        badgeLayer.add(pop, forKey: "resetPop")

        resetRingLayer.removeAllAnimations()
        let ringScale = CABasicAnimation(keyPath: "transform.scale")
        ringScale.fromValue = 0.92
        ringScale.toValue = 1.46
        ringScale.duration = 0.45

        let ringFade = CABasicAnimation(keyPath: "opacity")
        ringFade.fromValue = 0.95
        ringFade.toValue = 0.0
        ringFade.duration = 0.45

        let ringGroup = CAAnimationGroup()
        ringGroup.animations = [ringScale, ringFade]
        ringGroup.duration = 0.45
        ringGroup.timingFunction = CAMediaTimingFunction(name: .easeOut)
        resetRingLayer.add(ringGroup, forKey: "resetRingPulse")

        resetArcLayer.removeAllAnimations()
        let sweep = CABasicAnimation(keyPath: "strokeEnd")
        sweep.fromValue = 0.0
        sweep.toValue = 1.0
        sweep.duration = 0.28
        sweep.fillMode = .forwards
        sweep.isRemovedOnCompletion = false
        sweep.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let arcFade = CAKeyframeAnimation(keyPath: "opacity")
        arcFade.values = [1.0, 1.0, 0.0]
        arcFade.keyTimes = [0.0, 0.55, 1.0]
        arcFade.duration = 0.56
        arcFade.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let arcGroup = CAAnimationGroup()
        arcGroup.animations = [sweep, arcFade]
        arcGroup.duration = 0.56
        resetArcLayer.add(arcGroup, forKey: "resetArcSweep")
    }

    private func animateTapBounce() {
        let bounce = CAKeyframeAnimation(keyPath: "transform.scale")
        bounce.values = [1.0, 0.86, 1.05, 1.0]
        bounce.keyTimes = [0.0, 0.35, 0.75, 1.0]
        bounce.duration = 0.22
        bounce.timingFunction = CAMediaTimingFunction(name: .easeOut)
        badgeLayer.add(bounce, forKey: "tapBounce")
    }

    private func startWorkingGlow() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.22)
        badgeLayer.backgroundColor = iconAccentColor.withAlphaComponent(0.20).cgColor
        badgeLayer.borderColor = iconAccentBrightColor.withAlphaComponent(0.90).cgColor
        badgeLayer.borderWidth = 1.15
        CATransaction.commit()

        let shadowRadius = CABasicAnimation(keyPath: "shadowRadius")
        shadowRadius.fromValue = 3.0
        shadowRadius.toValue = 8.5
        shadowRadius.duration = 1.05
        shadowRadius.autoreverses = true
        shadowRadius.repeatCount = .infinity
        shadowRadius.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        badgeLayer.add(shadowRadius, forKey: "workingShadowRadius")

        let shadowOpacity = CABasicAnimation(keyPath: "shadowOpacity")
        shadowOpacity.fromValue = 0.42
        shadowOpacity.toValue = 0.98
        shadowOpacity.duration = 1.05
        shadowOpacity.autoreverses = true
        shadowOpacity.repeatCount = .infinity
        shadowOpacity.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        badgeLayer.add(shadowOpacity, forKey: "workingShadowOpacity")

        let haloScale = CABasicAnimation(keyPath: "transform.scale")
        haloScale.fromValue = 0.98
        haloScale.toValue = 1.32
        haloScale.duration = 1.35

        let haloFade = CABasicAnimation(keyPath: "opacity")
        haloFade.fromValue = 0.78
        haloFade.toValue = 0.0
        haloFade.duration = 1.35

        let haloGroup = CAAnimationGroup()
        haloGroup.animations = [haloScale, haloFade]
        haloGroup.duration = 1.35
        haloGroup.repeatCount = .infinity
        haloGroup.timingFunction = CAMediaTimingFunction(name: .easeOut)
        haloLayer.add(haloGroup, forKey: "workingHalo")
    }

    private func stopWorkingGlow() {
        badgeLayer.removeAnimation(forKey: "workingShadowRadius")
        badgeLayer.removeAnimation(forKey: "workingShadowOpacity")
        haloLayer.removeAnimation(forKey: "workingHalo")

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        if borderlessIdleStyle {
            badgeLayer.backgroundColor = NSColor.clear.cgColor
            badgeLayer.borderColor = NSColor.clear.cgColor
            badgeLayer.borderWidth = 0.0
        } else {
            badgeLayer.backgroundColor = NSColor(srgbRed: 0.10, green: 0.11, blue: 0.15, alpha: 1.0).cgColor
            badgeLayer.borderColor = iconAccentColor.withAlphaComponent(0.35).cgColor
            badgeLayer.borderWidth = 0.85
        }
        badgeLayer.shadowRadius = 0.0
        badgeLayer.shadowOpacity = 0.0
        haloLayer.opacity = 0.0
        CATransaction.commit()
    }

    private func presentStopCheckmark() {
        checkmarkBadgeLayer.removeAllAnimations()
        checkmarkStrokeLayer.removeAllAnimations()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        checkmarkBadgeLayer.opacity = 1.0
        checkmarkStrokeLayer.strokeEnd = 1.0
        CATransaction.commit()

        let scaleIn = CABasicAnimation(keyPath: "transform.scale")
        scaleIn.fromValue = 0.72
        scaleIn.toValue = 1.0
        scaleIn.duration = 0.18
        scaleIn.timingFunction = CAMediaTimingFunction(name: .easeOut)
        checkmarkBadgeLayer.add(scaleIn, forKey: "checkScaleIn")

        let fadeIn = CABasicAnimation(keyPath: "opacity")
        fadeIn.fromValue = 0.0
        fadeIn.toValue = 1.0
        fadeIn.duration = 0.16
        checkmarkBadgeLayer.add(fadeIn, forKey: "checkFadeIn")

        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0.0
        draw.toValue = 1.0
        draw.duration = 0.24
        draw.timingFunction = CAMediaTimingFunction(name: .easeOut)
        checkmarkStrokeLayer.add(draw, forKey: "checkDraw")
    }

    private func dismissStopCheckmark() {
        let fadeOut = CABasicAnimation(keyPath: "opacity")
        fadeOut.fromValue = checkmarkBadgeLayer.presentation()?.opacity ?? checkmarkBadgeLayer.opacity
        fadeOut.toValue = 0.0
        fadeOut.duration = 0.22
        fadeOut.timingFunction = CAMediaTimingFunction(name: .easeIn)
        checkmarkBadgeLayer.add(fadeOut, forKey: "checkFadeOut")

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        checkmarkBadgeLayer.opacity = 0.0
        checkmarkStrokeLayer.strokeEnd = 0.0
        CATransaction.commit()
    }
}

// MARK: - Compact LIVE / SIM / OFFLINE Badge Pill

@MainActor
final class ModeBadgeView: NSView {
    private let label = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        layer?.cornerRadius = 3.0
        layer?.borderWidth = 0.6

        label.font = NSFont.systemFont(ofSize: 6.5, weight: .bold)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 0.5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -0.5),
        ])
    }

    func apply(mode: QuotaSourceMode) {
        label.stringValue = mode.rawValue
        switch mode {
        case .live:
            // LIVE — green
            label.textColor = NSColor(srgbRed: 0.24, green: 0.88, blue: 0.56, alpha: 1.0)
            layer?.backgroundColor = NSColor(srgbRed: 0.08, green: 0.32, blue: 0.20, alpha: 0.58).cgColor
            layer?.borderColor = NSColor(srgbRed: 0.24, green: 0.88, blue: 0.56, alpha: 0.42).cgColor
        case .sim:
            // SIM — blue
            label.textColor = NSColor(srgbRed: 0.35, green: 0.74, blue: 1.00, alpha: 1.0)
            layer?.backgroundColor = NSColor(srgbRed: 0.07, green: 0.22, blue: 0.40, alpha: 0.62).cgColor
            layer?.borderColor = NSColor(srgbRed: 0.35, green: 0.74, blue: 1.00, alpha: 0.45).cgColor
        case .off:
            // OFF — gray
            label.textColor = NSColor(white: 0.64, alpha: 1.0)
            layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.10).cgColor
            layer?.borderColor = NSColor(white: 1.0, alpha: 0.22).cgColor
        case .err:
            // ERR — red
            label.textColor = NSColor(srgbRed: 1.00, green: 0.36, blue: 0.34, alpha: 1.0)
            layer?.backgroundColor = NSColor(srgbRed: 0.38, green: 0.08, blue: 0.10, alpha: 0.62).cgColor
            layer?.borderColor = NSColor(srgbRed: 1.00, green: 0.36, blue: 0.34, alpha: 0.48).cgColor
        }
    }
}

// MARK: - Touch Bar Agent Card (194pt x 30pt Dark OLED)

@MainActor
final class AgentTouchBarView: NSView {
    let kind: AgentKind
    private let iconButtonView: AgentIconButtonView
    private let nameLabel = NSTextField(labelWithString: "")
    private let modeBadge = ModeBadgeView(frame: .zero)
    private let lowQuotaIndicator = LowQuotaIndicatorView(frame: .zero)
    private let percentLabel = NSTextField(labelWithString: "")
    private let progressBar: QuotaProgressBarView
    private let weeklyLabel = NSTextField(labelWithString: "")
    private let countdownLabel = NSTextField(labelWithString: "")

    private var isWorking: Bool = false
    private var cardAlertLevel: QuotaAlertLevel = .normal
    private var currentMode: QuotaSourceMode = .sim
    private var lastResetGeneration: Int?
    private var cardWidth: CGFloat = AgentTouchBarView.regularWidth
    private var widthConstraint: NSLayoutConstraint?
    static let regularWidth: CGFloat = 162
    static let compactWidth: CGFloat = 150

    init(kind: AgentKind, onToggle: @escaping () -> Void, onReset: @escaping () -> Void) {
        self.kind = kind
        self.iconButtonView = AgentIconButtonView(kind: kind, badgeDiameter: 21.0)
        self.progressBar = QuotaProgressBarView(
            accentColor: kind.accentColor,
            accentBrightColor: kind.accentBrightColor
        )
        super.init(frame: NSRect(x: 0, y: 0, width: AgentTouchBarView.regularWidth, height: 30))
        wantsLayer = true
        iconButtonView.onTap = onToggle
        iconButtonView.onLongPress = onReset
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: cardWidth, height: 30)
    }

    /// Adapts the card width to the space the Touch Bar group grants (percentages and bars stay visible).
    func setCompact(_ compact: Bool) {
        let width = compact ? Self.compactWidth : Self.regularWidth
        guard width != cardWidth else { return }
        cardWidth = width
        widthConstraint?.constant = width
        invalidateIntrinsicContentSize()
    }

    private func setupUI() {
        if let root = layer {
            root.backgroundColor = NSColor(srgbRed: 0.075, green: 0.082, blue: 0.105, alpha: 1.0).cgColor
            root.cornerRadius = 7.5
            root.borderWidth = 0.75
            root.borderColor = NSColor(white: 1.0, alpha: 0.11).cgColor
            root.masksToBounds = false
        }

        iconButtonView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconButtonView)

        nameLabel.stringValue = kind.displayName
        nameLabel.font = NSFont.systemFont(ofSize: 9.0, weight: .semibold)
        nameLabel.textColor = NSColor(white: 1.0, alpha: 0.92)
        nameLabel.lineBreakMode = .byClipping
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(nameLabel)

        modeBadge.translatesAutoresizingMaskIntoConstraints = false
        addSubview(modeBadge)

        lowQuotaIndicator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(lowQuotaIndicator)

        percentLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .bold)
        percentLabel.textColor = NSColor.white
        percentLabel.alignment = .right
        percentLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(percentLabel)

        progressBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(progressBar)

        weeklyLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 7.5, weight: .semibold)
        weeklyLabel.textColor = NSColor(white: 1.0, alpha: 0.62)
        weeklyLabel.alignment = .right
        weeklyLabel.setContentHuggingPriority(.required, for: .horizontal)
        weeklyLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        weeklyLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(weeklyLabel)

        countdownLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 8.0, weight: .medium)
        countdownLabel.textColor = NSColor(white: 1.0, alpha: 0.48)
        countdownLabel.alignment = .right
        countdownLabel.setContentHuggingPriority(.required, for: .horizontal)
        countdownLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        countdownLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(countdownLabel)

        let width = widthAnchor.constraint(equalToConstant: cardWidth)
        widthConstraint = width
        NSLayoutConstraint.activate([
            width,
            heightAnchor.constraint(equalToConstant: 30),

            iconButtonView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            iconButtonView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconButtonView.widthAnchor.constraint(equalToConstant: 32),
            iconButtonView.heightAnchor.constraint(equalToConstant: 30),

            // Top row: Name + [LIVE/SIM/OFFLINE] on left, [Red dot] + Percentage on right
            nameLabel.leadingAnchor.constraint(equalTo: iconButtonView.trailingAnchor, constant: 2),
            nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 3),

            modeBadge.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 4),
            modeBadge.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),

            percentLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            percentLabel.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            percentLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 24),

            // Notification-style dot on the icon's top-trailing corner: never overlaps the LIVE/SIM/OFF badge row.
            lowQuotaIndicator.centerXAnchor.constraint(equalTo: iconButtonView.trailingAnchor, constant: -5),
            lowQuotaIndicator.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            lowQuotaIndicator.widthAnchor.constraint(equalToConstant: 8),
            lowQuotaIndicator.heightAnchor.constraint(equalToConstant: 8),

            // Bottom row: Progress bar + optional weekly quota + reset countdown
            progressBar.leadingAnchor.constraint(equalTo: iconButtonView.trailingAnchor, constant: 2),
            progressBar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            progressBar.heightAnchor.constraint(equalToConstant: 5),

            weeklyLabel.leadingAnchor.constraint(equalTo: progressBar.trailingAnchor, constant: 4),
            weeklyLabel.centerYAnchor.constraint(equalTo: progressBar.centerYAnchor),

            countdownLabel.leadingAnchor.constraint(equalTo: weeklyLabel.trailingAnchor, constant: 4),
            countdownLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            countdownLabel.centerYAnchor.constraint(equalTo: progressBar.centerYAnchor),
            countdownLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 34),
        ])
    }

    func apply(_ snapshot: AgentSnapshot) {
        percentLabel.stringValue = snapshot.displayPercentageText
        countdownLabel.stringValue = snapshot.formattedCountdown
        modeBadge.apply(mode: snapshot.mode)

        if let weekly = snapshot.weeklyBadgeText {
            weeklyLabel.stringValue = weekly
            weeklyLabel.isHidden = false
            weeklyLabel.textColor = snapshot.weeklyAlertLevel.percentColor ?? NSColor(white: 1.0, alpha: 0.62)
        } else {
            weeklyLabel.stringValue = ""
            weeklyLabel.isHidden = true
        }

        iconButtonView.update(
            isWorking: snapshot.isWorking,
            showCheckmark: snapshot.showStopCheckmark
        )
        progressBar.update(
            fraction: snapshot.progressFraction,
            isWorking: snapshot.isWorking,
            alertLevel: snapshot.sessionAlertLevel,
            isOffline: snapshot.mode.isUnavailable
        )
        lowQuotaIndicator.setLevel(snapshot.cardAlertLevel)

        if snapshot.mode == .err {
            percentLabel.textColor = NSColor(srgbRed: 1.0, green: 0.42, blue: 0.40, alpha: 0.75)
        } else if snapshot.mode == .off {
            percentLabel.textColor = NSColor(white: 1.0, alpha: 0.42)
        } else if let alertColor = snapshot.sessionAlertLevel.percentColor {
            percentLabel.textColor = alertColor
        } else if snapshot.isWorking {
            percentLabel.textColor = kind.accentBrightColor
        } else {
            percentLabel.textColor = NSColor.white
        }

        if isWorking != snapshot.isWorking || cardAlertLevel != snapshot.cardAlertLevel || currentMode != snapshot.mode {
            isWorking = snapshot.isWorking
            cardAlertLevel = snapshot.cardAlertLevel
            currentMode = snapshot.mode
            updateCardBorder()
        }

        if let prev = lastResetGeneration, prev != snapshot.resetGeneration {
            playResetFeedback(targetFraction: snapshot.progressFraction)
        }
        lastResetGeneration = snapshot.resetGeneration
    }

    private func playResetFeedback(targetFraction: Double) {
        iconButtonView.playResetFeedback()
        progressBar.playResetFlash(toFraction: targetFraction)

        if let root = layer {
            root.removeAnimation(forKey: "resetCardBorderFlash")
            let borderFlash = CABasicAnimation(keyPath: "borderColor")
            borderFlash.fromValue = NSColor.white.withAlphaComponent(0.75).cgColor
            borderFlash.toValue = root.borderColor
            borderFlash.duration = 0.45
            borderFlash.timingFunction = CAMediaTimingFunction(name: .easeOut)
            root.add(borderFlash, forKey: "resetCardBorderFlash")
        }
    }

    private func updateCardBorder() {
        guard let root = layer else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        // 1 px luminous outline on the active card (matches the Windows version).
        let isActive = isWorking && !currentMode.isUnavailable
        root.borderWidth = isActive ? 1.0 : 0.75
        root.shadowColor = (isActive ? kind.accentBrightColor : NSColor.clear).cgColor
        root.shadowOpacity = isActive ? 0.9 : 0
        root.shadowRadius = 2
        root.shadowOffset = .zero
        if currentMode == .err {
            root.borderColor = NSColor(srgbRed: 1.00, green: 0.34, blue: 0.32, alpha: 0.45).cgColor
            root.backgroundColor = NSColor(srgbRed: 0.11, green: 0.065, blue: 0.072, alpha: 1.0).cgColor
        } else if currentMode == .off {
            root.borderColor = NSColor(white: 1.0, alpha: 0.09).cgColor
            root.backgroundColor = NSColor(srgbRed: 0.065, green: 0.070, blue: 0.085, alpha: 1.0).cgColor
        } else if let border = cardAlertLevel.borderColor, let fill = cardAlertLevel.fillColor {
            root.borderColor = border.cgColor
            root.backgroundColor = fill.cgColor
        } else if isWorking {
            root.borderColor = kind.accentColor.withAlphaComponent(0.55).cgColor
            root.backgroundColor = NSColor(srgbRed: 0.095, green: 0.102, blue: 0.135, alpha: 1.0).cgColor
        } else {
            root.borderColor = NSColor(white: 1.0, alpha: 0.11).cgColor
            root.backgroundColor = NSColor(srgbRed: 0.075, green: 0.082, blue: 0.105, alpha: 1.0).cgColor
        }
        CATransaction.commit()
    }
}

extension AgentTouchBarView: @preconcurrency NSUserInterfaceCompression {
    var activeCompressionOptions: NSUserInterfaceCompressionOptions {
        cardWidth == Self.compactWidth ? .reduceMetrics : NSUserInterfaceCompressionOptions()
    }

    func compress(withPrioritizedCompressionOptions prioritizedOptions: [NSUserInterfaceCompressionOptions]) {
        setCompact(prioritizedOptions.contains { $0.contains(.reduceMetrics) })
    }

    func minimumSize(withPrioritizedCompressionOptions prioritizedOptions: [NSUserInterfaceCompressionOptions]) -> NSSize {
        let compact = prioritizedOptions.contains { $0.contains(.reduceMetrics) }
        return NSSize(width: compact ? Self.compactWidth : Self.regularWidth, height: 30)
    }
}

// MARK: - Touch Bar Exit Pill Button

@MainActor
final class ExitTouchBarButton: NSView {
    private let button = NSButton(frame: .zero)
    private let label = NSTextField(labelWithString: "✕ Exit")
    private let onExit: () -> Void

    init(onExit: @escaping () -> Void) {
        self.onExit = onExit
        super.init(frame: NSRect(x: 0, y: 0, width: 50, height: 30))
        wantsLayer = true
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 50, height: 30)
    }

    private func setupUI() {
        if let root = layer {
            root.backgroundColor = NSColor(srgbRed: 0.15, green: 0.085, blue: 0.095, alpha: 1.0).cgColor
            root.cornerRadius = 7.5
            root.borderWidth = 0.75
            root.borderColor = NSColor(srgbRed: 1.0, green: 0.36, blue: 0.33, alpha: 0.42).cgColor
        }

        label.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        label.textColor = NSColor(srgbRed: 1.0, green: 0.56, blue: 0.54, alpha: 1.0)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        button.title = ""
        button.isBordered = false
        button.isTransparent = true
        button.target = self
        button.action = #selector(handleExit)
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 50),
            heightAnchor.constraint(equalToConstant: 30),

            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),

            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @objc private func handleExit() {
        onExit()
    }
}
