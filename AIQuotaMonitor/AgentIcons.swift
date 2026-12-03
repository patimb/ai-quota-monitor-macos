import AppKit
import SwiftUI

enum AgentIcons {
    /// Renders authentic native vector product icons via CoreGraphics.
    static func iconImage(for kind: AgentKind, size: CGFloat = 15.0) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            switch kind {
            case .claudeCode:
                drawClaudeStarburst(in: rect, color: kind.accentColor, ctx: ctx)
            case .codex:
                drawOpenAIBlossom(in: rect, color: kind.accentColor, ctx: ctx)
            case .antigravity:
                drawAntigravityMulticolorLogo(in: rect, ctx: ctx)
            case .grok:
                drawGrokMark(in: rect, color: kind.accentColor, ctx: ctx)
            }

            ctx.restoreGState()
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: Clash Your Quotas shortcut

    static let clashURL = URL(string: "https://quotas.zorveo.xyz")!

    static func openClashYourQuotas() {
        NSWorkspace.shared.open(clashURL)
    }

    /// Native SF Symbol "figure.boxing" in #FACC15.
    static func boxingGloveImage(size: CGFloat = 12.0) -> NSImage {
        let yellow = NSColor(srgbRed: 0xFA / 255.0, green: 0xCC / 255.0, blue: 0x15 / 255.0, alpha: 1)
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [yellow]))
        let image = NSImage(systemSymbolName: "figure.boxing", accessibilityDescription: "Open Clash Your Quotas")?
            .withSymbolConfiguration(config) ?? NSImage()
        image.isTemplate = false
        return image
    }

    /// Claude Code: 10-ray Anthropic-style geometric starburst spark in signature orange.
    private static func drawClaudeStarburst(in rect: NSRect, color: NSColor, ctx: CGContext) {
        let cx = rect.midX
        let cy = rect.midY
        let radius = min(rect.width, rect.height) * 0.46
        let innerRadius = radius * 0.24
        let rayCount = 10

        ctx.translateBy(x: cx, y: cy)
        ctx.setFillColor(color.cgColor)

        for i in 0..<rayCount {
            let angle = (CGFloat(i) / CGFloat(rayCount)) * (.pi * 2.0) + (.pi / 10.0)
            let rayLength = (i % 2 == 0) ? radius : radius * 0.78
            let rayWidth = (i % 2 == 0) ? radius * 0.20 : radius * 0.16

            ctx.saveGState()
            ctx.rotate(by: angle)
            let capsule = CGRect(
                x: -rayWidth * 0.5,
                y: innerRadius * 0.35,
                width: rayWidth,
                height: rayLength - innerRadius * 0.35
            )
            let path = CGPath(
                roundedRect: capsule,
                cornerWidth: rayWidth * 0.5,
                cornerHeight: rayWidth * 0.5,
                transform: nil
            )
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }

        let coreRect = CGRect(
            x: -innerRadius * 0.9,
            y: -innerRadius * 0.9,
            width: innerRadius * 1.8,
            height: innerRadius * 1.8
        )
        ctx.fillEllipse(in: coreRect)
    }

    /// Codex: official white OpenAI Blossom (6-fold interlocking hexagonal knot).
    private static func drawOpenAIBlossom(in rect: NSRect, color: NSColor, ctx: CGContext) {
        let cx = rect.midX
        let cy = rect.midY
        let s = min(rect.width, rect.height)
        let strokeWidth = max(1.15, s * 0.082)
        let petalRadius = s * 0.215
        let orbitRadius = s * 0.245
        let innerHexRadius = s * 0.165

        ctx.translateBy(x: cx, y: cy)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        for i in 0..<6 {
            let theta = CGFloat(i) * (.pi / 3.0)
            ctx.saveGState()
            ctx.rotate(by: theta)

            let lobeCenter = CGPoint(x: 0, y: orbitRadius)
            let path = CGMutablePath()

            let hexStart = CGPoint(
                x: -innerHexRadius * sin(.pi / 6.0),
                y: innerHexRadius * cos(.pi / 6.0)
            )
            let arcStartAngle: CGFloat = .pi * 1.06
            let arcEndAngle: CGFloat = -.pi * 0.16
            let arcStartPt = CGPoint(
                x: lobeCenter.x + petalRadius * cos(arcStartAngle),
                y: lobeCenter.y + petalRadius * sin(arcStartAngle)
            )
            let arcEndPt = CGPoint(
                x: lobeCenter.x + petalRadius * cos(arcEndAngle),
                y: lobeCenter.y + petalRadius * sin(arcEndAngle)
            )
            let innerTarget = CGPoint(
                x: innerHexRadius * cos(.pi / 6.0),
                y: -innerHexRadius * sin(.pi / 6.0)
            )

            path.move(to: hexStart)
            path.addLine(to: arcStartPt)
            path.addArc(
                center: lobeCenter,
                radius: petalRadius,
                startAngle: arcStartAngle,
                endAngle: arcEndAngle,
                clockwise: true
            )
            path.addLine(to: CGPoint(
                x: (arcEndPt.x + innerTarget.x) * 0.52,
                y: (arcEndPt.y + innerTarget.y) * 0.52
            ))

            ctx.addPath(path)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    /// Antigravity: official multicolor soaring rounded 'A' arch (blue -> cyan/green -> yellow/amber).
    /// Grok: official xAI Grok mark (24×24 SVG path, even-odd fill) in #B794F6.
    private static func drawGrokMark(in rect: NSRect, color: NSColor, ctx: CGContext) {
        let s = min(rect.width, rect.height) / 24.0
        let ox = rect.midX - 12 * s, oy = rect.midY - 12 * s
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + (24 - y) * s) }
        let p = CGMutablePath()
        p.move(to: P(9.27, 15.29))
        p.addLine(to: P(17.248, 9.393))
        p.addCurve(to: P(18.385, 9.665), control1: P(17.639, 9.103), control2: P(18.198, 9.216))
        p.addCurve(to: P(16.975, 16.834), control1: P(19.365, 12.034), control2: P(18.927, 14.88))
        p.addCurve(to: P(9.826, 18.24), control1: P(15.024, 18.788), control2: P(12.308, 19.216))
        p.addLine(to: P(7.115, 19.497))
        p.addCurve(to: P(18.677, 18.544), control1: P(11.004, 22.158), control2: P(15.726, 21.5))
        p.addCurve(to: P(21.065, 10.124), control1: P(21.018, 16.2), control2: P(21.743, 13.005))
        p.addLine(to: P(21.071, 10.131))
        p.addCurve(to: P(23.821, 0.748), control1: P(20.088, 5.899), control2: P(21.313, 4.207))
        p.addCurve(to: P(24, 0.5), control1: P(23.881, 0.666), control2: P(23.941, 0.584))
        p.addLine(to: P(20.699, 3.805))
        p.addLine(to: P(20.699, 3.795))
        p.addLine(to: P(9.267, 15.292))
        p.move(to: P(7.623, 16.723))
        p.addCurve(to: P(7.694, 7.539), control1: P(4.831, 14.053), control2: P(5.313, 9.922))
        p.addCurve(to: P(14.86, 6.114), control1: P(9.455, 5.776), control2: P(12.341, 5.056))
        p.addLine(to: P(17.565, 4.864))
        p.addCurve(to: P(15.736, 3.864), control1: P(17.003, 4.45), control2: P(16.388, 4.114))
        p.addCurve(to: P(5.984, 5.83), control1: P(12.386, 2.493), control2: P(8.541, 3.268))
        p.addCurve(to: P(4.022, 15.594), control1: P(3.451, 8.366), control2: P(2.654, 12.266))
        p.addCurve(to: P(1.682, 21.616), control1: P(5.044, 18.081), control2: P(3.369, 19.84))
        p.addCurve(to: P(0, 23.541), control1: P(1.083, 22.246), control2: P(0.483, 22.875))
        p.addLine(to: P(7.62, 16.726))
        ctx.addPath(p)
        ctx.setFillColor(color.cgColor)
        ctx.fillPath(using: .evenOdd)
    }

    private static func drawAntigravityMulticolorLogo(in rect: NSRect, ctx: CGContext) {
        let w = rect.width
        let h = rect.height
        let strokeWidth = max(2.1, min(w, h) * 0.21)

        // Smooth organic rounded A-arch matching the official Antigravity emblem.
        let leftFoot = CGPoint(x: rect.minX + w * 0.16, y: rect.minY + h * 0.17)
        let apex = CGPoint(x: rect.midX, y: rect.minY + h * 0.84)
        let rightFoot = CGPoint(x: rect.maxX - w * 0.16, y: rect.minY + h * 0.17)

        let arch = CGMutablePath()
        arch.move(to: leftFoot)
        arch.addCurve(
            to: apex,
            control1: CGPoint(x: rect.minX + w * 0.26, y: rect.minY + h * 0.48),
            control2: CGPoint(x: rect.minX + w * 0.38, y: rect.minY + h * 0.84)
        )
        arch.addCurve(
            to: rightFoot,
            control1: CGPoint(x: rect.maxX - w * 0.38, y: rect.minY + h * 0.84),
            control2: CGPoint(x: rect.maxX - w * 0.26, y: rect.minY + h * 0.48)
        )

        let stroked = arch.copy(
            strokingWithWidth: strokeWidth,
            lineCap: .round,
            lineJoin: .round,
            miterLimit: 2.0
        )

        ctx.saveGState()
        ctx.addPath(stroked)
        ctx.clip()

        let colors = [
            NSColor(srgbRed: 0.26, green: 0.52, blue: 0.96, alpha: 1.0).cgColor, // Google Blue
            NSColor(srgbRed: 0.16, green: 0.80, blue: 0.90, alpha: 1.0).cgColor, // Luminous Cyan
            NSColor(srgbRed: 0.20, green: 0.74, blue: 0.42, alpha: 1.0).cgColor, // Google Green
            NSColor(srgbRed: 0.98, green: 0.74, blue: 0.04, alpha: 1.0).cgColor, // Google Yellow
            NSColor(srgbRed: 0.92, green: 0.36, blue: 0.24, alpha: 1.0).cgColor, // Google Coral/Red
        ] as CFArray
        let locations: [CGFloat] = [0.0, 0.28, 0.55, 0.82, 1.0]

        if let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors,
            locations: locations
        ) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.minX + w * 0.10, y: rect.minY + h * 0.20),
                end: CGPoint(x: rect.maxX - w * 0.10, y: rect.minY + h * 0.22),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        ctx.restoreGState()
    }
}

// MARK: - App links (single source of truth, mirrored in MACOS_UI_REFERENCE.md for Windows)

enum AppLinks {
    struct Social: Identifiable {
        let id: String        // stable key, also used by Windows
        let title: String     // tooltip
        let url: URL
        let glyph: BrandGlyph
    }

    static let website = URL(string: "https://zorveo.xyz")!
    static let websiteLabel = "zorveo.xyz"
    static let socials: [Social] = [
        Social(id: "email", title: "Email", url: URL(string: "mailto:patrick.imbault@gmail.com")!, glyph: .email),
        Social(id: "github", title: "GitHub", url: URL(string: "https://github.com/patimb")!, glyph: .github),
        Social(id: "x", title: "X", url: URL(string: "https://x.com/octave_75")!, glyph: .x),
        Social(id: "linkedin", title: "LinkedIn", url: URL(string: "https://www.linkedin.com/in/patrick-imbault/")!, glyph: .linkedin),
        Social(id: "reddit", title: "Reddit", url: URL(string: "https://www.reddit.com/user/patimb/")!, glyph: .reddit),
    ]
}

/// Official monochrome brand marks (Simple Icons, 24×24 viewBox, converted to absolute M/L/C/Z).
enum BrandGlyph {
    case email, github, x, linkedin, reddit

    var pathData: String? {
        switch self {
        case .email: return nil // SF Symbol envelope.fill
        case .github: return "M 12 0.297 C 5.37 0.297 0 5.67 0 12.297 C 0 17.6 3.438 22.097 8.205 23.682 C 8.805 23.795 9.025 23.424 9.025 23.105 C 9.025 22.82 9.015 22.065 9.01 21.065 C 5.672 21.789 4.968 19.455 4.968 19.455 C 4.422 18.07 3.633 17.7 3.633 17.7 C 2.546 16.956 3.717 16.971 3.717 16.971 C 4.922 17.055 5.555 18.207 5.555 18.207 C 6.625 20.042 8.364 19.512 9.05 19.205 C 9.158 18.429 9.467 17.9 9.81 17.6 C 7.145 17.3 4.344 16.268 4.344 11.67 C 4.344 10.36 4.809 9.29 5.579 8.45 C 5.444 8.147 5.039 6.927 5.684 5.274 C 5.684 5.274 6.689 4.952 8.984 6.504 C 9.944 6.237 10.964 6.105 11.984 6.099 C 13.004 6.105 14.024 6.237 14.984 6.504 C 17.264 4.952 18.269 5.274 18.269 5.274 C 18.914 6.927 18.509 8.147 18.389 8.45 C 19.154 9.29 19.619 10.36 19.619 11.67 C 19.619 16.28 16.814 17.295 14.144 17.59 C 14.564 17.95 14.954 18.686 14.954 19.81 C 14.954 21.416 14.939 22.706 14.939 23.096 C 14.939 23.411 15.149 23.786 15.764 23.666 C 20.565 22.092 24 17.592 24 12.297 C 24 5.67 18.627 0.297 12 0.297"
        case .x: return "M 18.901 1.153 L 22.581 1.153 L 14.541 10.343 L 24 22.846 L 16.594 22.846 L 10.794 15.262 L 4.156 22.846 L 0.474 22.846 L 9.074 13.016 L 0 1.154 L 7.594 1.154 L 12.837 8.086 Z M 17.61 20.644 L 19.649 20.644 L 6.486 3.24 L 4.298 3.24 Z"
        case .linkedin: return "M 20.447 20.452 L 16.893 20.452 L 16.893 14.883 C 16.893 13.555 16.866 11.846 15.041 11.846 C 13.188 11.846 12.905 13.291 12.905 14.785 L 12.905 20.452 L 9.351 20.452 L 9.351 9 L 12.765 9 L 12.765 10.561 L 12.811 10.561 C 13.288 9.661 14.448 8.711 16.181 8.711 C 19.782 8.711 20.448 11.081 20.448 14.166 L 20.448 20.452 Z M 5.337 7.433 C 4.193 7.433 3.274 6.507 3.274 5.368 C 3.274 4.23 4.194 3.305 5.337 3.305 C 6.477 3.305 7.401 4.23 7.401 5.368 C 7.401 6.507 6.476 7.433 5.337 7.433 Z M 7.119 20.452 L 3.555 20.452 L 3.555 9 L 7.119 9 L 7.119 20.452 Z M 22.225 0 L 1.771 0 C 0.792 0 0 0.774 0 1.729 L 0 22.271 C 0 23.227 0.792 24 1.771 24 L 22.222 24 C 23.2 24 24 23.227 24 22.271 L 24 1.729 C 24 0.774 23.2 0 22.222 0 L 22.225 0 Z"
        case .reddit: return "M 12 0 C 5.373 0 0 5.373 0 12 C 0 15.314 1.343 18.314 3.515 20.485 L 1.229 22.771 C 0.775 23.225 1.097 24 1.738 24 L 12 24 C 18.627 24 24 18.627 24 12 C 24 5.373 18.627 0 12 0 Z M 16.388 3.199 C 17.492 3.199 18.387 4.094 18.387 5.198 C 18.387 6.303 17.492 7.198 16.388 7.198 C 15.442 7.198 14.649 6.541 14.441 5.659 L 14.441 5.661 C 13.294 5.823 12.409 6.811 12.409 8.002 L 12.409 8.009 C 14.185 8.076 15.809 8.576 17.095 9.372 C 17.568 9.009 18.159 8.792 18.802 8.792 C 20.349 8.792 21.604 10.046 21.604 11.594 C 21.604 12.711 20.949 13.675 20.003 14.125 C 19.915 17.381 16.366 20.001 12.006 20.001 C 7.645 20.001 4.101 17.384 4.008 14.131 C 3.054 13.684 2.394 12.716 2.394 11.593 C 2.394 10.045 3.649 8.791 5.197 8.791 C 5.842 8.791 6.436 9.009 6.909 9.376 C 8.184 8.586 9.79 8.085 11.549 8.011 L 11.549 8.001 C 11.549 6.338 12.812 4.967 14.429 4.794 C 14.617 3.883 15.422 3.199 16.388 3.199 Z M 8.303 11.575 C 7.519 11.575 6.844 12.355 6.797 13.372 C 6.75 14.388 7.437 14.801 8.223 14.801 C 9.009 14.801 9.594 14.432 9.641 13.416 C 9.688 12.399 9.088 11.575 8.303 11.575 Z M 15.709 11.575 C 14.923 11.575 14.324 12.399 14.371 13.416 C 14.418 14.433 15.005 14.801 15.789 14.801 C 16.574 14.801 17.262 14.388 17.215 13.372 C 17.169 12.355 16.494 11.575 15.709 11.575 Z M 12.006 15.588 C 11.032 15.588 10.099 15.636 9.236 15.723 C 9.089 15.738 8.995 15.891 9.053 16.028 C 9.536 17.182 10.675 17.992 12.006 17.992 C 13.336 17.992 14.476 17.182 14.959 16.028 C 15.016 15.891 14.922 15.738 14.775 15.723 C 13.912 15.636 12.98 15.588 12.006 15.588 Z"
        }
    }
}

struct BrandGlyphShape: Shape {
    let data: String
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let ox = rect.midX - 12 * s, oy = rect.midY - 12 * s
        var p = Path()
        let t = data.split(separator: " ")
        var i = 0
        func pt() -> CGPoint {
            let x = Double(t[i])!, y = Double(t[i + 1])!; i += 2
            return CGPoint(x: ox + x * s, y: oy + y * s)
        }
        while i < t.count {
            let c = t[i]; i += 1
            switch c {
            case "M": p.move(to: pt())
            case "L": p.addLine(to: pt())
            case "C": let a = pt(), b = pt(), e = pt(); p.addCurve(to: e, control1: a, control2: b)
            default: p.closeSubpath()
            }
        }
        return p
    }
}

private struct SocialIconButton: View {
    let social: AppLinks.Social
    @State private var hover = false

    var body: some View {
        Button { NSWorkspace.shared.open(social.url) } label: {
            Group {
                if let d = social.glyph.pathData {
                    BrandGlyphShape(data: d).fill(style: FillStyle(eoFill: true))
                } else {
                    Image(systemName: "envelope.fill").resizable().aspectRatio(contentMode: .fit).padding(.vertical, 1.5)
                }
            }
            .frame(width: 16, height: 16)
            .foregroundStyle(hover ? Color.primary : Color.secondary)
            .scaleEffect(hover ? 1.15 : 1)
            .offset(y: hover ? -1 : 0)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(social.title)
        .accessibilityLabel(social.title)
        .onHover { h in
            withAnimation(.easeOut(duration: 0.15)) { hover = h }
            if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }
}

struct AboutView: View {
    @State private var linkHover = false

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 64, height: 64)
                .padding(.bottom, 10)
            Text("AI Quota Monitor").font(.system(size: 14, weight: .bold))
                .padding(.bottom, 4)
            Text("Version 1.0.0").font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.bottom, 12)
            Button { NSWorkspace.shared.open(AppLinks.website) } label: {
                Text(AppLinks.websiteLabel).font(.system(size: 11)).underline(linkHover)
                    .foregroundStyle(Color(nsColor: .linkColor))
            }
            .buttonStyle(.plain)
            .help(AppLinks.website.absoluteString)
            .onHover { h in
                linkHover = h
                if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .padding(.bottom, 8)
            HStack(spacing: 10) {
                ForEach(AppLinks.socials) { SocialIconButton(social: $0) }
            }
            .padding(.bottom, 12)
            Text("Copyright © 2026 Patrick Imbault. Released under the MIT License.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 20)
        .frame(width: 330)
    }
}
