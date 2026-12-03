import AppKit
import ServiceManagement
import SwiftUI

// MARK: - Display Mode & Window Preferences Persistence

enum DashboardDisplayMode: String, Sendable, Equatable {
    case compact
    case detailed

    var toggled: DashboardDisplayMode {
        self == .compact ? .detailed : .compact
    }
}

@MainActor
final class FloatingBarPreferences: ObservableObject {
    private enum Keys {
        static let isVisible = "FloatingBar.isVisible"
        static let alwaysOnTop = "FloatingBar.alwaysOnTop"
        static let touchBarEnabled = "FloatingBar.touchBarEnabled"
        static let displayMode = "FloatingBar.displayMode"
        static let launchAtLogin = "FloatingBar.launchAtLogin"
        static let originX = "FloatingBar.originX"
        static let originY = "FloatingBar.originY"
    }

    private let defaults = UserDefaults.standard

    @Published var isVisible: Bool {
        didSet { defaults.set(isVisible, forKey: Keys.isVisible) }
    }

    @Published var alwaysOnTop: Bool {
        didSet { defaults.set(alwaysOnTop, forKey: Keys.alwaysOnTop) }
    }

    @Published var touchBarEnabled: Bool {
        didSet { defaults.set(touchBarEnabled, forKey: Keys.touchBarEnabled) }
    }

    @Published var displayMode: DashboardDisplayMode {
        didSet { defaults.set(displayMode.rawValue, forKey: Keys.displayMode) }
    }

    @Published private(set) var launchAtLogin: Bool = false
    @Published private(set) var launchAtLoginRequiresApproval: Bool = false
    @Published private(set) var launchAtLoginError: String?

    /// Live foreground status of the app (macOS only displays custom NSTouchBar while active).
    @Published var isAppActive: Bool = false

    var isTouchBarActuallyActive: Bool {
        touchBarEnabled && isAppActive
    }

    init() {
        if defaults.object(forKey: Keys.isVisible) == nil {
            self.isVisible = true
        } else {
            self.isVisible = defaults.bool(forKey: Keys.isVisible)
        }

        if defaults.object(forKey: Keys.alwaysOnTop) == nil {
            self.alwaysOnTop = true
        } else {
            self.alwaysOnTop = defaults.bool(forKey: Keys.alwaysOnTop)
        }

        if defaults.object(forKey: Keys.touchBarEnabled) == nil {
            self.touchBarEnabled = true
        } else {
            self.touchBarEnabled = defaults.bool(forKey: Keys.touchBarEnabled)
        }

        if let raw = defaults.string(forKey: Keys.displayMode),
           let savedMode = DashboardDisplayMode(rawValue: raw) {
            self.displayMode = savedMode
        } else {
            self.displayMode = .compact
        }

        // Disabled by default; sync with actual macOS SMAppService status on startup.
        if defaults.object(forKey: Keys.launchAtLogin) == nil {
            defaults.set(false, forKey: Keys.launchAtLogin)
        }
        syncLaunchAtLoginStatus()
    }

    func syncLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        switch status {
        case .enabled:
            launchAtLogin = true
            launchAtLoginRequiresApproval = false
            defaults.set(true, forKey: Keys.launchAtLogin)
        case .requiresApproval:
            launchAtLogin = true
            launchAtLoginRequiresApproval = true
            defaults.set(true, forKey: Keys.launchAtLogin)
        default:
            launchAtLogin = false
            launchAtLoginRequiresApproval = false
            defaults.set(false, forKey: Keys.launchAtLogin)
        }
    }

    func toggleLaunchAtLogin() {
        setLaunchAtLogin(!launchAtLogin)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            launchAtLoginError = error.localizedDescription
        }
        syncLaunchAtLoginStatus()
    }

    var savedOrigin: NSPoint? {
        get {
            guard defaults.object(forKey: Keys.originX) != nil,
                  defaults.object(forKey: Keys.originY) != nil
            else { return nil }
            return NSPoint(
                x: defaults.double(forKey: Keys.originX),
                y: defaults.double(forKey: Keys.originY)
            )
        }
        set {
            if let point = newValue {
                defaults.set(Double(point.x), forKey: Keys.originX)
                defaults.set(Double(point.y), forKey: Keys.originY)
            } else {
                defaults.removeObject(forKey: Keys.originX)
                defaults.removeObject(forKey: Keys.originY)
            }
        }
    }
}

// MARK: - Native Floating NSPanel Hosting Original Elegant macOS Bar + Touch Bar

@MainActor
final class FloatingBarPanel: NSPanel {
    private let touchBarProvider: () -> NSTouchBar?

    init(contentRect: NSRect, touchBarProvider: @escaping () -> NSTouchBar?) {
        self.touchBarProvider = touchBarProvider
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func makeTouchBar() -> NSTouchBar? {
        touchBarProvider()
    }

    func applyAlwaysOnTop(_ enabled: Bool) {
        if enabled {
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            level = .normal
            collectionBehavior = [.moveToActiveSpace]
        }
    }
}

// MARK: - High-Resolution Transparent PNG Clipboard Capture (Excludes All Controls)

@MainActor
enum DashboardSnapshotExporter {
    @discardableResult
    static func copyDashboardPNGToClipboard(
        snapshots: [AgentKind: AgentSnapshot],
        displayMode: DashboardDisplayMode
    ) -> Bool {
        let captureView = DashboardCaptureOnlyView(snapshots: snapshots, displayMode: displayMode)
        let renderer = ImageRenderer(content: captureView)
        renderer.isOpaque = false
        renderer.scale = max(2.0, NSScreen.main?.backingScaleFactor ?? 2.0)

        guard let cgImage = renderer.cgImage else { return false }
        let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = bitmapRep.representation(using: .png, properties: [:]) else {
            return false
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(pngData, forType: .png)
        if let nsImage = NSImage(data: pngData) {
            pasteboard.writeObjects([nsImage])
        }
        return true
    }
}

/// Pure SwiftUI render of the original elegant macOS pill with ONLY the 3 individual provider cards
/// (excludes drag grip and all control buttons) for high-res PNG capture with transparent outer corners.
private struct DashboardCaptureOnlyView: View {
    let snapshots: [AgentKind: AgentSnapshot]
    let displayMode: DashboardDisplayMode

    var body: some View {
        HStack(spacing: 8) {
            ForEach(AgentKind.allCases) { kind in
                if let snap = snapshots[kind] {
                    StaticMacOSAgentCardView(snapshot: snap, displayMode: displayMode)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color(red: 0.032, green: 0.036, blue: 0.048).opacity(0.98))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.13), lineWidth: 0.9)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .background(Color.clear)
    }
}

private struct StaticMacOSAgentCardView: View {
    let snapshot: AgentSnapshot
    let displayMode: DashboardDisplayMode

    private var kind: AgentKind { snapshot.kind }
    private var accentSwiftUI: Color { Color(nsColor: kind.accentColor) }
    private var accentBrightSwiftUI: Color { Color(nsColor: kind.accentBrightColor) }
    private var cardHeight: CGFloat { displayMode == .detailed ? 70 : 50 }

    private var cardFill: Color {
        if snapshot.mode == .err {
            return Color(red: 0.11, green: 0.065, blue: 0.072)
        } else if snapshot.mode == .off {
            return Color(red: 0.065, green: 0.070, blue: 0.085)
        } else if let fill = snapshot.cardAlertLevel.fillColor {
            return Color(nsColor: fill)
        } else if snapshot.isWorking {
            return Color(red: 0.095, green: 0.102, blue: 0.135)
        } else {
            return Color(red: 0.075, green: 0.082, blue: 0.105)
        }
    }

    private var cardBorder: Color {
        if snapshot.mode == .err {
            return Color(red: 1.00, green: 0.34, blue: 0.32).opacity(0.45)
        } else if snapshot.mode == .off {
            return Color.white.opacity(0.09)
        } else if let border = snapshot.cardAlertLevel.borderColor {
            return Color(nsColor: border)
        } else if snapshot.isWorking {
            return accentSwiftUI.opacity(0.55)
        } else {
            return Color.white.opacity(0.11)
        }
    }

    private var percentageColor: Color {
        if snapshot.mode == .err {
            return Color(red: 1.0, green: 0.42, blue: 0.40).opacity(0.75)
        } else if snapshot.mode == .off {
            return Color.white.opacity(0.42)
        } else if let alertColor = snapshot.sessionAlertLevel.percentColor {
            return Color(nsColor: alertColor)
        } else if snapshot.isWorking {
            return accentBrightSwiftUI
        } else {
            return Color.white
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                Circle()
                    .fill(Color(red: 0.10, green: 0.11, blue: 0.15))
                    .overlay(
                        Circle()
                            .strokeBorder(accentSwiftUI.opacity(0.35), lineWidth: 0.85)
                    )
                    .frame(width: 26, height: 26)

                Image(nsImage: AgentIcons.iconImage(for: kind, size: 18))
                    .frame(width: 18, height: 18)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 4) {
                    Text(kind.displayName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(Color.white.opacity(0.92))
                        .lineLimit(1)

                    FloatingModeBadge(mode: snapshot.mode)

                    Spacer(minLength: 2)

                    if let dot = snapshot.cardAlertLevel.indicatorColor {
                        Circle()
                            .fill(Color(nsColor: dot))
                            .frame(width: 6, height: 6)
                    }

                    Text(snapshot.displayPercentageText)
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundColor(percentageColor)
                        .lineLimit(1)
                }

                Text(snapshot.displayModelText)
                    .font(.system(size: 8.5, weight: .regular))
                    .foregroundColor(Color.white.opacity(0.48))
                    .lineLimit(1)
                    .truncationMode(.tail)

                HStack(spacing: 5) {
                    GeometryReader { geo in
                        let w = geo.size.width
                        let f = snapshot.mode.isUnavailable ? 0.0 : snapshot.progressFraction
                        let fw = f > 0 ? max(5.5, w * f) : 0
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(snapshot.mode.isUnavailable ? 0.08 : 0.12))
                            if fw > 0 {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: snapshot.sessionAlertLevel.gaugeColors.map { $0.map { Color(nsColor: $0) } }
                                                ?? [accentSwiftUI.opacity(0.85), accentBrightSwiftUI],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: fw)
                            }
                        }
                    }
                    .frame(height: 5.5)

                    if displayMode == .compact, let weekly = snapshot.weeklyBadgeText {
                        Text(weekly)
                            .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                            .foregroundColor(snapshot.weeklyAlertLevel.percentColor.map { Color(nsColor: $0) } ?? Color.white.opacity(0.62))
                            .lineLimit(1)
                            .fixedSize()
                    }

                    Text(snapshot.formattedCountdown)
                        .font(.system(size: 9.0, weight: .medium).monospacedDigit())
                        .foregroundColor(Color.white.opacity(0.48))
                        .lineLimit(1)
                        .fixedSize()
                }
                .padding(.top, 1.5)

                if displayMode == .detailed {
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 4) {
                            Text("Weekly")
                                .font(.system(size: 8.0, weight: .medium))
                                .foregroundColor(Color.white.opacity(0.55))

                            Text(snapshot.formattedDashboardWeeklyCountdown)
                                .font(.system(size: 8.0, weight: .medium).monospacedDigit())
                                .foregroundColor(Color.white.opacity(0.42))
                                .lineLimit(1)

                            Spacer(minLength: 2)

                            Text(snapshot.weeklyPercentageText)
                                .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                                .foregroundColor(
                                    snapshot.mode == .err
                                        ? Color(red: 1.0, green: 0.42, blue: 0.40).opacity(0.75)
                                        : snapshot.mode == .off
                                            ? Color.white.opacity(0.42)
                                            : snapshot.weeklyAlertLevel.percentColor.map { Color(nsColor: $0) }
                                                ?? Color.white.opacity(0.84)
                                )
                                .lineLimit(1)
                        }

                        GeometryReader { geo in
                            let w = geo.size.width
                            let f = snapshot.mode.isUnavailable ? 0.0 : snapshot.weeklyProgressFraction
                            let fw = f > 0 ? max(4.5, w * f) : 0
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(snapshot.mode.isUnavailable ? 0.08 : 0.12))
                                if fw > 0 {
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: snapshot.weeklyAlertLevel.gaugeColors.map { $0.map { Color(nsColor: $0) } }
                                                    ?? [accentSwiftUI.opacity(0.78), accentBrightSwiftUI.opacity(0.92)],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(width: fw)
                                }
                            }
                        }
                        .frame(height: 4.5)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.trailing, 8)
        }
        .padding(.leading, 3)
        .frame(width: 224, height: cardHeight)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(cardFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(cardBorder, lineWidth: 0.85)
                )
        )
    }
}

// MARK: - NSViewRepresentable Bridges (Original Native Animations & Gestures)

private struct AgentIconRepresentable: NSViewRepresentable {
    let kind: AgentKind
    let isWorking: Bool
    let showStopCheckmark: Bool
    let resetGeneration: Int
    let onShortPress: () -> Void
    let onLongPress: () -> Void

    final class Coordinator {
        var lastResetGeneration: Int?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AgentIconButtonView {
        let view = AgentIconButtonView(kind: kind, badgeDiameter: 26.0)
        view.onTap = onShortPress
        view.onLongPress = onLongPress
        context.coordinator.lastResetGeneration = resetGeneration
        return view
    }

    func updateNSView(_ nsView: AgentIconButtonView, context: Context) {
        nsView.onTap = onShortPress
        nsView.onLongPress = onLongPress
        nsView.update(isWorking: isWorking, showCheckmark: showStopCheckmark)

        if let prev = context.coordinator.lastResetGeneration, prev != resetGeneration {
            nsView.playResetFeedback()
        }
        context.coordinator.lastResetGeneration = resetGeneration
    }
}

private struct QuotaProgressBarRepresentable: NSViewRepresentable {
    let kind: AgentKind
    let fraction: Double
    let isWorking: Bool
    let alertLevel: QuotaAlertLevel
    let isOffline: Bool
    let resetGeneration: Int

    final class Coordinator {
        var lastResetGeneration: Int?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> QuotaProgressBarView {
        let view = QuotaProgressBarView(
            accentColor: kind.accentColor,
            accentBrightColor: kind.accentBrightColor
        )
        context.coordinator.lastResetGeneration = resetGeneration
        return view
    }

    func updateNSView(_ nsView: QuotaProgressBarView, context: Context) {
        nsView.update(
            fraction: fraction,
            isWorking: isWorking,
            alertLevel: alertLevel,
            isOffline: isOffline
        )
        if let prev = context.coordinator.lastResetGeneration, prev != resetGeneration {
            nsView.playResetFlash(toFraction: fraction)
        }
        context.coordinator.lastResetGeneration = resetGeneration
    }
}

private struct LowQuotaIndicatorRepresentable: NSViewRepresentable {
    let level: QuotaAlertLevel

    func makeNSView(context: Context) -> LowQuotaIndicatorView {
        LowQuotaIndicatorView(frame: .zero)
    }

    func updateNSView(_ nsView: LowQuotaIndicatorView, context: Context) {
        nsView.setLevel(level)
    }
}

// MARK: - Original Refined macOS Floating Dashboard Pill

struct FloatingDashboardView: View {
    @ObservedObject var store: QuotaDashboardStore
    @ObservedObject var preferences: FloatingBarPreferences
    let onRefresh: () -> Void
    let onToggleTouchBar: () -> Void
    let onHide: () -> Void

    @State private var didCopySnapshot: Bool = false

    private var cardHeight: CGFloat {
        preferences.displayMode == .detailed ? 70 : 50
    }

    var body: some View {
        HStack(spacing: 8) {
            // Subtle drag-grip affordance
            VStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 2.5) {
                        Circle().fill(Color.white.opacity(0.24)).frame(width: 2.5, height: 2.5)
                        Circle().fill(Color.white.opacity(0.24)).frame(width: 2.5, height: 2.5)
                    }
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, 1)

            // Original horizontal strip of 3 individual dark OLED provider cards
            ForEach(AgentKind.allCases) { kind in
                FloatingAgentCardView(
                    snapshot: store.snapshot(for: kind),
                    displayMode: preferences.displayMode,
                    onShortPress: { store.handleShortPress(for: kind) },
                    onLongPress: { store.handleLongPress(for: kind) }
                )
            }

            // Discreet Compact / Detailed mode toggle button
            Button {
                preferences.displayMode = preferences.displayMode.toggled
            } label: {
                Image(
                    systemName: preferences.displayMode == .compact
                        ? "rectangle.expand.vertical"
                        : "rectangle.compress.vertical"
                )
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(
                    preferences.displayMode == .detailed
                        ? Color(red: 0.45, green: 0.92, blue: 1.0)
                        : Color.white.opacity(0.55)
                )
                .frame(width: 22, height: cardHeight)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(preferences.displayMode == .detailed ? 0.10 : 0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(
                                    preferences.displayMode == .detailed
                                        ? Color(red: 0.45, green: 0.92, blue: 1.0).opacity(0.32)
                                        : Color.white.opacity(0.09),
                                    lineWidth: 0.75
                                )
                        )
                )
            }
            .buttonStyle(.plain)
            .help(
                preferences.displayMode == .compact
                    ? "Switch to Detailed mode (show weekly bar & countdown)"
                    : "Switch to Compact mode"
            )

            // Preserved compact Touch Bar ON / FOCUS / OFF pill
            FloatingTouchBarToggleButton(
                touchBarEnabled: preferences.touchBarEnabled,
                isAppActive: preferences.isAppActive,
                height: cardHeight,
                action: onToggleTouchBar
            )

            // Compact 2x2 macOS utility controls (Refresh, Camera, Pin, Hide)
            let buttonHeight: CGFloat = (cardHeight - 4) * 0.5
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    // Refresh real quotas
                    Button(action: onRefresh) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(
                                store.isRefreshingLiveQuotas
                                    ? Color(red: 0.35, green: 0.78, blue: 1.0)
                                    : Color.white.opacity(0.58)
                            )
                            .frame(width: 22, height: buttonHeight)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isRefreshingLiveQuotas)
                    .help("Refresh real quotas (no AI prompts)")

                    // Camera: high-res transparent PNG of cards only -> clipboard
                    Button {
                        if DashboardSnapshotExporter.copyDashboardPNGToClipboard(
                            snapshots: store.snapshots,
                            displayMode: preferences.displayMode
                        ) {
                            didCopySnapshot = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) {
                                didCopySnapshot = false
                            }
                        }
                    } label: {
                        Image(systemName: didCopySnapshot ? "checkmark" : "camera")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(
                                didCopySnapshot
                                    ? Color(red: 0.24, green: 0.88, blue: 0.56)
                                    : Color.white.opacity(0.58)
                            )
                            .frame(width: 22, height: buttonHeight)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(
                                        didCopySnapshot
                                            ? Color(red: 0.08, green: 0.28, blue: 0.18).opacity(0.75)
                                            : Color.white.opacity(0.06)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Copy clean high-res PNG snapshot to clipboard")

                    // Clash Your Quotas (between Capture and Pin)
                    Button(action: AgentIcons.openClashYourQuotas) {
                        Image(nsImage: AgentIcons.boxingGloveImage(size: 11))
                            .frame(width: 22, height: buttonHeight)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Open Clash Your Quotas")
                    .accessibilityLabel("Open Clash Your Quotas")
                }

                HStack(spacing: 4) {
                    // Pin (Always on Top)
                    Button {
                        preferences.alwaysOnTop.toggle()
                    } label: {
                        Image(systemName: preferences.alwaysOnTop ? "pin.fill" : "pin.slash")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(
                                preferences.alwaysOnTop
                                    ? Color(red: 0.45, green: 0.92, blue: 1.0)
                                    : Color.white.opacity(0.45)
                            )
                            .frame(width: 22, height: buttonHeight)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.white.opacity(preferences.alwaysOnTop ? 0.12 : 0.05))
                            )
                    }
                    .buttonStyle(.plain)
                    .help(preferences.alwaysOnTop ? "Always on Top: On" : "Always on Top: Off")

                    // Hide floating bar (restorable from Dock or menu bar)
                    Button(action: onHide) {
                        Image(systemName: "minus")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(Color.white.opacity(0.55))
                            .frame(width: 22, height: buttonHeight)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Hide Dashboard (restore from Dock or menu bar)")
                }
            }
            .padding(.trailing, 2)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color(red: 0.032, green: 0.036, blue: 0.048).opacity(0.97))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.13), lineWidth: 0.9)
                )
        )
        .padding(4)
    }
}

private struct FloatingAgentCardView: View {
    let snapshot: AgentSnapshot
    let displayMode: DashboardDisplayMode
    let onShortPress: () -> Void
    let onLongPress: () -> Void

    @State private var flashBorder: Bool = false

    private var kind: AgentKind { snapshot.kind }
    private var accentSwiftUI: Color { Color(nsColor: kind.accentColor) }
    private var accentBrightSwiftUI: Color { Color(nsColor: kind.accentBrightColor) }
    private var cardHeight: CGFloat { displayMode == .detailed ? 70 : 50 }

    private var cardFill: Color {
        if snapshot.mode == .err {
            return Color(red: 0.11, green: 0.065, blue: 0.072)
        } else if snapshot.mode == .off {
            return Color(red: 0.065, green: 0.070, blue: 0.085)
        } else if let fill = snapshot.cardAlertLevel.fillColor {
            return Color(nsColor: fill)
        } else if snapshot.isWorking {
            return Color(red: 0.095, green: 0.102, blue: 0.135)
        } else {
            return Color(red: 0.075, green: 0.082, blue: 0.105)
        }
    }

    private var cardBorder: Color {
        if flashBorder {
            return Color.white.opacity(0.80)
        } else if snapshot.mode == .err {
            return Color(red: 1.00, green: 0.34, blue: 0.32).opacity(0.45)
        } else if snapshot.mode == .off {
            return Color.white.opacity(0.09)
        } else if let border = snapshot.cardAlertLevel.borderColor {
            return Color(nsColor: border)
        } else if snapshot.isWorking {
            return accentSwiftUI.opacity(0.85)
        } else {
            return Color.white.opacity(0.11)
        }
    }

    /// Active (working) highlight: never shown for OFF / ERR cards.
    private var isActiveHighlight: Bool { snapshot.isWorking && !snapshot.mode.isUnavailable }

    private var percentageColor: Color {
        if snapshot.mode == .err {
            return Color(red: 1.0, green: 0.42, blue: 0.40).opacity(0.75)
        } else if snapshot.mode == .off {
            return Color.white.opacity(0.42)
        } else if let alertColor = snapshot.sessionAlertLevel.percentColor {
            return Color(nsColor: alertColor)
        } else if snapshot.isWorking {
            return accentBrightSwiftUI
        } else {
            return Color.white
        }
    }

    private var iconTooltip: String {
        switch snapshot.mode {
        case .live:
            return "Click: simulate consumption · Hold 1s: restore real quota"
        case .sim:
            return kind.supportsLiveQuota
                ? "Click: toggle simulation · Hold 1s: exit simulation & restore real quota"
                : "Click: toggle simulation · Hold 1s: reset to 100%"
        case .off:
            return "OFF: \(snapshot.statusDetail ?? "No authenticated account")"
        case .err:
            return "ERR: \(snapshot.statusDetail ?? "Quota retrieval failed") · Refresh to retry"
        }
    }

    private var modelTooltip: String {
        switch snapshot.modelInfo.source {
        case .active: return "Active session model"
        case .configured: return "Configured model (no active session found)"
        case .simulated: return "Simulated model"
        case .unavailable: return "Model unavailable"
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            AgentIconRepresentable(
                kind: kind,
                isWorking: snapshot.isWorking,
                showStopCheckmark: snapshot.showStopCheckmark,
                resetGeneration: snapshot.resetGeneration,
                onShortPress: onShortPress,
                onLongPress: onLongPress
            )
            .frame(width: 34, height: 34)
            .help(iconTooltip)

            VStack(alignment: .leading, spacing: 2.5) {
                // Row 1: Provider name + [LIVE/SIM/OFF/ERR] + [Red dot] + Percentage
                HStack(spacing: 4) {
                    Text(kind.displayName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(Color.white.opacity(0.92))
                        .lineLimit(1)

                    FloatingModeBadge(mode: snapshot.mode)

                    Spacer(minLength: 2)

                    if snapshot.cardAlertLevel.isAlert {
                        LowQuotaIndicatorRepresentable(level: snapshot.cardAlertLevel)
                            .frame(width: 9, height: 9)
                    }

                    Text(snapshot.displayPercentageText)
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundColor(percentageColor)
                        .lineLimit(1)
                }

                // Row 2: Discreet model name & reasoning level
                Text(snapshot.displayModelText)
                    .font(.system(size: 8.5, weight: .regular))
                    .foregroundColor(Color.white.opacity(0.48))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(modelTooltip)

                // Row 3: Animated progress bar + Weekly % + Reset countdown
                HStack(spacing: 5) {
                    QuotaProgressBarRepresentable(
                        kind: kind,
                        fraction: snapshot.progressFraction,
                        isWorking: snapshot.isWorking,
                        alertLevel: snapshot.sessionAlertLevel,
                        isOffline: snapshot.mode.isUnavailable,
                        resetGeneration: snapshot.resetGeneration
                    )
                    .frame(height: 5.5)

                    if displayMode == .compact, let weekly = snapshot.weeklyBadgeText {
                        Text(weekly)
                            .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                            .foregroundColor(snapshot.weeklyAlertLevel.percentColor.map { Color(nsColor: $0) } ?? Color.white.opacity(0.62))
                            .lineLimit(1)
                            .fixedSize()
                    }

                    Text(snapshot.formattedCountdown)
                        .font(.system(size: 9.0, weight: .medium).monospacedDigit())
                        .foregroundColor(Color.white.opacity(0.48))
                        .lineLimit(1)
                        .fixedSize()
                }
                .padding(.top, 1.5)

                if displayMode == .detailed {
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 4) {
                            Text("Weekly")
                                .font(.system(size: 8.0, weight: .medium))
                                .foregroundColor(Color.white.opacity(0.55))

                            Text(snapshot.formattedDashboardWeeklyCountdown)
                                .font(.system(size: 8.0, weight: .medium).monospacedDigit())
                                .foregroundColor(Color.white.opacity(0.42))
                                .lineLimit(1)

                            Spacer(minLength: 2)

                            Text(snapshot.weeklyPercentageText)
                                .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                                .foregroundColor(
                                    snapshot.mode == .err
                                        ? Color(red: 1.0, green: 0.42, blue: 0.40).opacity(0.75)
                                        : snapshot.mode == .off
                                            ? Color.white.opacity(0.42)
                                            : snapshot.weeklyAlertLevel.percentColor.map { Color(nsColor: $0) }
                                                ?? Color.white.opacity(0.84)
                                )
                                .lineLimit(1)
                        }

                        QuotaProgressBarRepresentable(
                            kind: kind,
                            fraction: snapshot.weeklyProgressFraction,
                            isWorking: snapshot.isWorking && !kind.supportsLiveQuota,
                            alertLevel: snapshot.weeklyAlertLevel,
                            isOffline: snapshot.mode.isUnavailable,
                            resetGeneration: snapshot.resetGeneration
                        )
                        .frame(height: 4.5)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.trailing, 8)
        }
        .padding(.leading, 3)
        .frame(width: 224, height: cardHeight)
        .background(
            ZStack {
                if isActiveHighlight {
                    ActiveCardHalo(color: accentSwiftUI)
                }
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(cardFill)
                if isActiveHighlight {
                    // Very subtle agent-colored tint of the active card.
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(accentSwiftUI.opacity(0.07))
                }
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(cardBorder, lineWidth: isActiveHighlight ? 1 : 0.85)
                    // 1 px luminous outline on the active card (matches the Windows version).
                    .shadow(color: isActiveHighlight ? cardBorder : .clear, radius: isActiveHighlight ? 2 : 0)
            }
        )
        // Fade in on activation, stop immediately on deactivation.
        .animation(snapshot.isWorking ? .easeOut(duration: 0.25) : nil, value: snapshot.isWorking)
        .animation(.easeOut(duration: 0.25), value: snapshot.mode)
        .animation(.easeOut(duration: 0.35), value: flashBorder)
        .modifier(ResetGenerationObserver(generation: snapshot.resetGeneration) {
            flashBorder = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) {
                flashBorder = false
            }
        })
    }
}

private struct ResetGenerationObserver: ViewModifier {
    let generation: Int
    let onChange: () -> Void

    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.onChange(of: generation) { _, _ in
                onChange()
            }
        } else {
            content.onChange(of: generation) { _ in
                onChange()
            }
        }
    }
}

private struct FloatingTouchBarToggleButton: View {
    let touchBarEnabled: Bool
    let isAppActive: Bool
    let height: CGFloat
    let action: () -> Void

    private var isLiveOnHardware: Bool { touchBarEnabled && isAppActive }
    private var isWaitingForFocus: Bool { touchBarEnabled && !isAppActive }

    private var statusLabel: String {
        if isLiveOnHardware { return "ON" }
        if isWaitingForFocus { return "FOCUS" }
        return "OFF"
    }

    private var accentColor: Color {
        if isLiveOnHardware {
            return Color(red: 0.24, green: 0.88, blue: 0.56)
        } else if isWaitingForFocus {
            return Color(red: 0.98, green: 0.78, blue: 0.28)
        } else {
            return Color.white.opacity(0.45)
        }
    }

    private var fillColor: Color {
        if isLiveOnHardware {
            return Color(red: 0.08, green: 0.26, blue: 0.18).opacity(0.75)
        } else if isWaitingForFocus {
            return Color(red: 0.28, green: 0.20, blue: 0.05).opacity(0.65)
        } else {
            return Color(red: 0.085, green: 0.092, blue: 0.115)
        }
    }

    private var borderColor: Color {
        if isLiveOnHardware {
            return accentColor.opacity(0.55)
        } else if isWaitingForFocus {
            return accentColor.opacity(0.45)
        } else {
            return Color.white.opacity(0.11)
        }
    }

    private var tooltip: String {
        if isLiveOnHardware {
            return "Touch Bar: ON (active on hardware) — click to restore standard macOS Touch Bar"
        } else if isWaitingForFocus {
            return "Touch Bar: Enabled, paused while another app has focus — click to activate on Touch Bar"
        } else {
            return "Touch Bar: OFF (standard macOS Touch Bar) — click to enable custom Touch Bar"
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3.5) {
                HStack(spacing: 3.5) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 5, height: 5)
                        .shadow(color: isLiveOnHardware ? accentColor.opacity(0.85) : .clear, radius: 3)

                    Text("TB")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(Color.white.opacity(0.88))
                }

                Text(statusLabel)
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundColor(accentColor)
                    .lineLimit(1)
            }
            .frame(width: 44, height: height)
            .background(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .fill(fillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .strokeBorder(borderColor, lineWidth: 0.85)
                    )
            )
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.2), value: isLiveOnHardware)
        .animation(.easeOut(duration: 0.2), value: touchBarEnabled)
        .help(tooltip)
    }
}

private struct FloatingModeBadge: View {
    let mode: QuotaSourceMode

    private var textColor: Color {
        switch mode {
        case .live: return Color(red: 0.24, green: 0.88, blue: 0.56) // Green
        case .sim: return Color(red: 0.35, green: 0.74, blue: 1.00)  // Blue
        case .off: return Color(white: 0.64)                         // Gray
        case .err: return Color(red: 1.00, green: 0.36, blue: 0.34) // Red
        }
    }

    private var fillColor: Color {
        switch mode {
        case .live: return Color(red: 0.08, green: 0.32, blue: 0.20).opacity(0.62)
        case .sim: return Color(red: 0.07, green: 0.22, blue: 0.40).opacity(0.65)
        case .off: return Color.white.opacity(0.10)
        case .err: return Color(red: 0.38, green: 0.08, blue: 0.10).opacity(0.65)
        }
    }

    private var borderColor: Color {
        switch mode {
        case .live: return textColor.opacity(0.42)
        case .sim: return textColor.opacity(0.45)
        case .off: return Color.white.opacity(0.22)
        case .err: return textColor.opacity(0.48)
        }
    }

    var body: some View {
        Text(mode.rawValue)
            .font(.system(size: 7.0, weight: .bold))
            .foregroundColor(textColor)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(fillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .strokeBorder(borderColor, lineWidth: 0.6)
                    )
            )
            .fixedSize()
    }
}


/// Soft outer halo in the agent color, gently pulsing (2.4 s cycle). Exists only while the
/// card is active, so it disappears instantly when the agent becomes idle. Fixed layout:
/// drawn behind the card, never changes the card's size or position.
private struct ActiveCardHalo: View {
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let phase = 0.5 - 0.5 * cos(t * 2 * .pi / 2.4) // 0 → 1 → 0, smooth
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(color) // hidden behind the opaque card; only the shadow shows
                .shadow(color: color.opacity(0.30 + 0.25 * phase), radius: 4 + 3 * phase)
        }
        .allowsHitTesting(false)
    }
}
