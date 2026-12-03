import AppKit
import Combine

enum QuotaSourceMode: String, Sendable, Equatable {
    case live = "LIVE"
    case sim = "SIM"
    case off = "OFF"
    case err = "ERR"

    var isUnavailable: Bool {
        self == .off || self == .err
    }
}

enum AgentKind: String, CaseIterable, Identifiable, Sendable {
    case claudeCode
    case codex
    case antigravity
    case grok

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        case .grok: return "Grok"
        }
    }

    var touchBarIdentifier: NSTouchBarItem.Identifier {
        NSTouchBarItem.Identifier("com.local.HelloTouchBar.agent.\(rawValue)")
    }

    var supportsLiveQuota: Bool {
        switch self {
        case .grok: return false
        case .claudeCode, .codex, .antigravity: return true
        }
    }

    /// Touch Bar accent colors (preserved from original Touch Bar design).
    var accentColor: NSColor {
        switch self {
        case .claudeCode:
            return NSColor(srgbRed: 1.00, green: 0.48, blue: 0.18, alpha: 1.0) // Orange
        case .codex:
            return NSColor(srgbRed: 0.941, green: 0.941, blue: 0.941, alpha: 1.0) // Off-white #F0F0F0
        case .antigravity:
            return NSColor(srgbRed: 0.06, green: 0.88, blue: 1.00, alpha: 1.0) // Cyan
        case .grok:
            return NSColor(srgbRed: 0.718, green: 0.580, blue: 0.965, alpha: 1.0) // #B794F6
        }
    }

    var accentBrightColor: NSColor {
        switch self {
        case .claudeCode:
            return NSColor(srgbRed: 1.00, green: 0.66, blue: 0.34, alpha: 1.0)
        case .codex:
            return NSColor(srgbRed: 0.941, green: 0.941, blue: 0.941, alpha: 1.0) // #F0F0F0
        case .antigravity:
            return NSColor(srgbRed: 0.45, green: 0.96, blue: 1.00, alpha: 1.0)
        case .grok:
            return NSColor(srgbRed: 0.82, green: 0.74, blue: 1.00, alpha: 1.0)
        }
    }

    /// Floating Windows-parity dashboard accent colors (warm orange, pure white, luminous cyan).
    var dashboardAccentColor: NSColor {
        switch self {
        case .claudeCode:
            return NSColor(srgbRed: 0.93, green: 0.60, blue: 0.37, alpha: 1.0) // Warm orange (#ED995E)
        case .codex:
            return NSColor(srgbRed: 0.95, green: 0.95, blue: 0.96, alpha: 1.0) // Crisp white (#F2F2F5)
        case .antigravity:
            return NSColor(srgbRed: 0.32, green: 0.84, blue: 0.93, alpha: 1.0) // Luminous cyan (#52D6ED)
        case .grok:
            return NSColor(srgbRed: 0.718, green: 0.580, blue: 0.965, alpha: 1.0) // #B794F6
        }
    }

    var dashboardAccentBrightColor: NSColor {
        switch self {
        case .claudeCode:
            return NSColor(srgbRed: 0.97, green: 0.70, blue: 0.48, alpha: 1.0)
        case .codex:
            return NSColor.white
        case .antigravity:
            return NSColor(srgbRed: 0.48, green: 0.91, blue: 0.98, alpha: 1.0)
        case .grok:
            return NSColor(srgbRed: 0.82, green: 0.74, blue: 1.00, alpha: 1.0)
        }
    }

    var initialSimulatedQuotaPercent: Double {
        switch self {
        case .claudeCode: return 68.0
        case .codex: return 41.0
        case .antigravity: return 83.0
        case .grok: return 100.0
        }
    }

    var initialSimulatedWeeklyQuotaPercent: Double {
        switch self {
        case .claudeCode: return 78.0
        case .codex: return 61.0
        case .antigravity: return 45.0
        case .grok: return 100.0
        }
    }

    var initialSimulatedResetSeconds: TimeInterval {
        switch self {
        case .claudeCode: return 2 * 3600 + 14 * 60 + 36 // 2:14:36
        case .codex: return 0 * 3600 + 47 * 60 + 18      // 0:47:18
        case .antigravity: return 3 * 3600 + 28 * 60 + 52 // 3:28:52
        case .grok: return 5 * 3600
        }
    }

    var initialSimulatedWeeklyResetSeconds: TimeInterval {
        switch self {
        case .claudeCode: return 6 * 86400 + 23 * 3600 + 58 * 60 + 7  // 6d 23:58:07
        case .codex: return 4 * 86400 + 2 * 3600 + 11 * 60 + 12       // 4d 02:11:12
        case .antigravity: return 4 * 86400 + 20 * 3600 + 51 * 60 + 14 // 4d 20:51:14
        case .grok: return 7 * 86400
        }
    }

    /// Simulated depletion rate (% per second) while actively working.
    var drainRatePerSecond: Double {
        switch self {
        case .claudeCode: return 1.8
        case .codex: return 2.1
        case .antigravity: return 1.6
        case .grok: return 0
        }
    }

    /// Default card subtitle when no model label is known (Windows parity).
    var defaultSubtitle: String {
        switch self {
        case .claudeCode: return "Claude subscription"
        case .codex: return "Codex quota"
        case .antigravity: return "Gemini Models"
        case .grok: return "Grok 4.2"
        }
    }
}

/// Quota alert thresholds on remaining %: 0–10 inclusive = critical (red), >10–20 inclusive = warning (orange #F59E0B).
/// Evaluated on the displayed (rounded) value so the color always matches the percentage shown.
enum QuotaAlertLevel: Int, Comparable, Sendable {
    case normal = 0
    case warning = 1
    case critical = 2

    static func < (lhs: QuotaAlertLevel, rhs: QuotaAlertLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    static func level(forRemaining percent: Double?) -> QuotaAlertLevel {
        guard let percent, percent.isFinite else { return .normal }
        let shown = percent.rounded()
        if shown <= 10.0 { return .critical }
        if shown <= 20.0 { return .warning }
        return .normal
    }

    var isAlert: Bool { self != .normal }

    /// Card border (same treatment as the original red alert).
    var borderColor: NSColor? {
        switch self {
        case .critical: return NSColor(srgbRed: 1.0, green: 0.25, blue: 0.22, alpha: 0.65)
        case .warning: return NSColor(srgbRed: 0.961, green: 0.620, blue: 0.043, alpha: 0.65)
        case .normal: return nil
        }
    }

    /// Slightly tinted card background.
    var fillColor: NSColor? {
        switch self {
        case .critical: return NSColor(srgbRed: 0.13, green: 0.065, blue: 0.075, alpha: 1.0)
        case .warning: return NSColor(srgbRed: 0.13, green: 0.095, blue: 0.055, alpha: 1.0)
        case .normal: return nil
        }
    }

    var percentColor: NSColor? {
        switch self {
        case .critical: return NSColor(srgbRed: 1.0, green: 0.30, blue: 0.26, alpha: 1.0)
        case .warning: return NSColor(srgbRed: 0.961, green: 0.620, blue: 0.043, alpha: 1.0)
        case .normal: return nil
        }
    }

    /// Gauge gradient (darker → brighter).
    var gaugeColors: [NSColor]? {
        switch self {
        case .critical:
            return [NSColor(srgbRed: 0.88, green: 0.14, blue: 0.18, alpha: 1.0),
                    NSColor(srgbRed: 1.00, green: 0.30, blue: 0.28, alpha: 1.0)]
        case .warning:
            return [NSColor(srgbRed: 0.851, green: 0.467, blue: 0.024, alpha: 1.0),
                    NSColor(srgbRed: 0.961, green: 0.620, blue: 0.043, alpha: 1.0)]
        case .normal: return nil
        }
    }

    /// Pulsing indicator dot.
    var indicatorColor: NSColor? {
        switch self {
        case .critical: return NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0)
        case .warning: return NSColor(srgbRed: 0.961, green: 0.620, blue: 0.043, alpha: 1.0)
        case .normal: return nil
        }
    }
}

struct AgentSnapshot: Sendable, Equatable {
    let kind: AgentKind
    let mode: QuotaSourceMode
    let remainingPercent: Double?            // 5-hour remaining (nil in OFF / ERR)
    let weeklyRemainingPercent: Double?      // Weekly remaining (nil in OFF / ERR)
    let resetSecondsRemaining: TimeInterval? // 5-hour reset countdown
    let weeklyResetSecondsRemaining: TimeInterval?
    let modelInfo: DetectedModelInfo
    let isWorking: Bool
    let showStopCheckmark: Bool
    let resetGeneration: Int
    let statusDetail: String?
    let isAuthenticated: Bool
    let isSimulationExplicitlyEnabled: Bool

    var displayPercentageText: String {
        guard !mode.isUnavailable, let remainingPercent else { return "--" }
        return "\(Int(remainingPercent.rounded()))%"
    }

    var weeklyPercentageText: String {
        guard !mode.isUnavailable, let weekly = weeklyRemainingPercent else { return "--" }
        return "\(Int(weekly.rounded()))%"
    }

    var weeklyBadgeText: String? {
        guard !mode.isUnavailable, let weekly = weeklyRemainingPercent else { return nil }
        return "W \(Int(weekly.rounded()))%"
    }

    var progressFraction: Double {
        guard !mode.isUnavailable, let remainingPercent else { return 0.0 }
        return min(max(remainingPercent / 100.0, 0.0), 1.0)
    }

    var weeklyProgressFraction: Double {
        guard !mode.isUnavailable, let weekly = weeklyRemainingPercent else { return 0.0 }
        return min(max(weekly / 100.0, 0.0), 1.0)
    }

    /// Session (5-hour) alert level. Unavailable values are never treated as 0 %.
    var sessionAlertLevel: QuotaAlertLevel {
        guard !mode.isUnavailable else { return .normal }
        return QuotaAlertLevel.level(forRemaining: remainingPercent)
    }

    var weeklyAlertLevel: QuotaAlertLevel {
        guard !mode.isUnavailable else { return .normal }
        return QuotaAlertLevel.level(forRemaining: weeklyRemainingPercent)
    }

    /// The card reflects the most critical of the session and weekly levels.
    var cardAlertLevel: QuotaAlertLevel { max(sessionAlertLevel, weeklyAlertLevel) }


    var displayModelText: String {
        guard let name = modelInfo.displayName, !name.isEmpty else {
            return kind.defaultSubtitle
        }
        if modelInfo.source == .configured {
            return "\(name) (cfg)"
        }
        return name
    }

    /// Compact countdown for the physical Touch Bar (preserved format).
    var formattedCountdown: String {
        guard !mode.isUnavailable, let seconds = resetSecondsRemaining else { return "--" }
        let total = max(0, Int(seconds))
        let days = total / 86400
        if days >= 1 {
            let hours = (total % 86400) / 3600
            return "\(days)d \(hours)h"
        }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }

    /// Windows dashboard parity 5-hour countdown ("4h 58m 07s" or "34m 59s" or "--").
    var formattedDashboard5hCountdown: String {
        guard !mode.isUnavailable, let seconds = resetSecondsRemaining else { return "--" }
        let total = max(0, Int(seconds))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%dh %02dm %02ds", hours, minutes, secs)
        }
        return String(format: "%dm %02ds", minutes, secs)
    }

    /// Windows dashboard parity weekly countdown ("6d 23:58:07" or "14:22:05" or "--").
    var formattedDashboardWeeklyCountdown: String {
        guard !mode.isUnavailable, let seconds = weeklyResetSecondsRemaining else { return "--" }
        let total = max(0, Int(seconds))
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if days > 0 {
            return String(format: "%dd %02d:%02d:%02d", days, hours, minutes, secs)
        }
        return String(format: "%02d:%02d:%02d", hours, minutes, secs)
    }
}

@MainActor
final class AgentState {
    let kind: AgentKind

    // Last reading (LIVE for real providers, SIM for Grok) — never fabricated.
    var status: QuotaSourceMode = .err
    var statusDetail: String
    var latestData: LiveQuotaData?
    var detectedModel: DetectedModelInfo

    // Temporary interactive simulation (20 s, click-driven) or explicit menu simulation.
    var simSession: Double?
    var simWeekly: Double?
    var simUntil: Date?
    var isSimulationExplicitlyEnabled = false

    // Animation state
    var activityActive = false
    var pulseUntil: Date?
    var resetGeneration = 0

    init(kind: AgentKind) {
        self.kind = kind
        self.statusDetail = "Waiting for \(kind.displayName)"
        self.detectedModel = kind == .codex || kind == .antigravity
            ? ProviderModelDetector.detectModel(for: kind) : .unavailable
    }

    func isSimulating(now: Date) -> Bool {
        isSimulationExplicitlyEnabled || (simUntil.map { now < $0 } ?? false)
    }

    func makeSnapshot(now: Date = Date()) -> AgentSnapshot {
        let simulating = isSimulating(now: now)
        let mode: QuotaSourceMode = simulating ? .sim : status
        let hasData = mode == .live || mode == .sim
        let data = hasData ? latestData : nil
        func countdown(_ d: Date?) -> TimeInterval? { d.map { floor(max(0, $0.timeIntervalSince(now))) } }
        let livePrimary = data.flatMap { $0.primaryRemainingPercent >= 0 ? $0.primaryRemainingPercent : nil }
        let label = latestData?.modelLabel
        let model: DetectedModelInfo = label.map { DetectedModelInfo(displayName: $0, source: .active) }
            ?? (kind == .codex || kind == .antigravity ? detectedModel : .unavailable)
        return AgentSnapshot(
            kind: kind,
            mode: mode,
            remainingPercent: simulating ? simSession : livePrimary,
            weeklyRemainingPercent: simulating ? simWeekly : data?.weeklyRemainingPercent,
            resetSecondsRemaining: countdown(data?.primaryResetsAt),
            weeklyResetSecondsRemaining: countdown(data?.weeklyResetsAt),
            modelInfo: mode == .off ? .unavailable : model,
            isWorking: activityActive || (pulseUntil.map { now < $0 } ?? false),
            showStopCheckmark: false,
            resetGeneration: resetGeneration,
            statusDetail: simulating ? "Temporary simulation" : (hasData ? data?.detail : statusDetail),
            isAuthenticated: status != .off,
            isSimulationExplicitlyEnabled: isSimulationExplicitlyEnabled
        )
    }
}

@MainActor
final class QuotaDashboardStore: NSObject, ObservableObject {
    static let shared = QuotaDashboardStore()

    @Published private(set) var snapshots: [AgentKind: AgentSnapshot] = [:]
    @Published private(set) var isRefreshingLiveQuotas: Bool = false

    private var states: [AgentKind: AgentState] = [:]
    private var observers: [UUID: (AgentSnapshot) -> Void] = [:]
    private var animationTimer: Timer?
    private var liveRefreshTimer: Timer?
    private var modelPollTimer: Timer?
    private var activeRefreshTask: Task<Void, Never>?
    private let activityMonitor = ActivityMonitor()
    private var lastActivityRescan = Date()

    private let liveRefreshInterval: TimeInterval = 5 * 60 // 5 minutes
    private let modelPollInterval: TimeInterval = 15       // Local file-only check (no API/CLI calls)
    private let simulationDuration: TimeInterval = 20
    private let pulseDuration: TimeInterval = 1.44          // 240 ms × 2 × 3

    override init() {
        super.init()
        let now = Date()
        for kind in AgentKind.allCases {
            let state = AgentState(kind: kind)
            states[kind] = state
            snapshots[kind] = state.makeSnapshot(now: now)
        }
    }

    func start() {
        ClaudeCLIProvider.prepareProbeIfNeeded()
        activityMonitor.start()
        if animationTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 4.0, target: self, selector: #selector(handleAnimationTick), userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            animationTimer = timer
        }
        if liveRefreshTimer == nil {
            let timer = Timer(timeInterval: liveRefreshInterval, target: self, selector: #selector(handleScheduledLiveRefresh), userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            liveRefreshTimer = timer
            refresh(force: false)
        }
        if modelPollTimer == nil {
            let timer = Timer(timeInterval: modelPollInterval, target: self, selector: #selector(handleLocalModelPoll), userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            modelPollTimer = timer
        }
    }

    func stop() {
        animationTimer?.invalidate(); animationTimer = nil
        liveRefreshTimer?.invalidate(); liveRefreshTimer = nil
        modelPollTimer?.invalidate(); modelPollTimer = nil
        activeRefreshTask?.cancel(); activeRefreshTask = nil
    }

    func snapshot(for kind: AgentKind) -> AgentSnapshot {
        snapshots[kind] ?? states[kind]!.makeSnapshot()
    }

    func addObserver(_ handler: @escaping (AgentSnapshot) -> Void) -> UUID {
        let id = UUID()
        observers[id] = handler
        for kind in AgentKind.allCases { handler(snapshot(for: kind)) }
        return id
    }

    func removeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
    }

    /// Explicit (menu) simulation: freezes the last real values as SIM until turned off. Never invents data.
    func setSimulationEnabled(_ enabled: Bool, for kind: AgentKind) {
        guard let state = states[kind] else { return }
        let now = Date()
        if enabled {
            guard let base = currentValues(state, now: now) else { return }
            state.simSession = base.0; state.simWeekly = base.1
        }
        state.isSimulationExplicitlyEnabled = enabled
        if !enabled { state.simUntil = nil }
        publish(for: kind, now: now)
    }

    func toggleSimulationMode(for kind: AgentKind) {
        guard let state = states[kind] else { return }
        setSimulationEnabled(!state.isSimulationExplicitlyEnabled, for: kind)
    }

    // MARK: - User Interactions (Windows parity — never sends AI prompts)

    private func currentValues(_ state: AgentState, now: Date) -> (Double?, Double?)? {
        if state.isSimulating(now: now) { return (state.simSession, state.simWeekly) }
        guard state.status == .live || state.status == .sim, let d = state.latestData else { return nil }
        let primary = d.primaryRemainingPercent >= 0 ? d.primaryRemainingPercent : nil
        guard primary != nil || d.weeklyRemainingPercent != nil else { return nil }
        return (primary, d.weeklyRemainingPercent)
    }

    /// Short click: Claude → animation only; others → SIM −7 / −2 for 20 s (restarted on each click).
    func handleShortPress(for kind: AgentKind) {
        guard let state = states[kind] else { return }
        let now = Date()
        if kind != .claudeCode {
            guard let base = currentValues(state, now: now) else { return } // ERR without windows: nothing changes
            state.simSession = base.0.map { max(0, $0 - 7) }
            state.simWeekly = base.1.map { max(0, $0 - 2) }
            state.simUntil = now.addingTimeInterval(simulationDuration)
        }
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            state.pulseUntil = now.addingTimeInterval(pulseDuration)
        }
        publish(for: kind, now: now)
    }

    /// Long press (1 s) / R: cancel simulation, restore last real values, stop animation.
    func handleLongPress(for kind: AgentKind) {
        guard let state = states[kind] else { return }
        state.simUntil = nil
        state.isSimulationExplicitlyEnabled = false
        state.simSession = nil; state.simWeekly = nil
        state.pulseUntil = nil
        state.resetGeneration += 1
        publish(for: kind)
    }

    // MARK: - Quota Refresh (load, every 5 min, manual Refresh)

    /// Manual refresh (Refresh button / menu): bypasses the Antigravity /usage cache.
    func refreshLiveQuotasNow() {
        refresh(force: true)
    }

    private func refresh(force: Bool) {
        refreshDetectedModels()
        guard activeRefreshTask == nil else { return }
        isRefreshingLiveQuotas = true
        apply(.live(GrokSimProvider.read()), for: .grok)

        activeRefreshTask = Task { @MainActor [weak self] in
            async let claude = ClaudeCLIProvider.fetch()
            async let codex = CodexAppServerProvider.fetch()
            async let antigravity = AntigravityAgyProvider.fetch(force: force)
            let (c, x, a) = await (claude, codex, antigravity)
            guard let self, !Task.isCancelled else { return }
            self.apply(c, for: .claudeCode)
            self.apply(x, for: .codex)
            self.apply(a, for: .antigravity)
            self.isRefreshingLiveQuotas = false
            self.activeRefreshTask = nil
        }
    }

    @objc private func handleScheduledLiveRefresh() {
        refresh(force: false)
    }

    @objc private func handleLocalModelPoll() {
        refreshDetectedModels()
    }

    private func refreshDetectedModels() {
        Task.detached(priority: .utility) {
            let codexModel = ProviderModelDetector.detectModel(for: .codex)
            let antigravityModel = ProviderModelDetector.detectModel(for: .antigravity)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.applyDetectedModel(codexModel, for: .codex)
                self.applyDetectedModel(antigravityModel, for: .antigravity)
            }
        }
    }

    private func applyDetectedModel(_ model: DetectedModelInfo, for kind: AgentKind) {
        guard let state = states[kind], state.detectedModel != model else { return }
        state.detectedModel = model
        publish(for: kind)
    }

    /// Readings during a simulation are stored and shown when it ends (publish compares snapshots).
    private func apply(_ result: QuotaFetchResult, for kind: AgentKind) {
        guard let state = states[kind] else { return }
        switch result {
        case .live(let data):
            state.status = kind == .grok ? .sim : .live
            state.latestData = data
        case .unauthenticated(let reason):
            state.status = .off
            state.latestData = nil
            state.statusDetail = reason
        case .error(let reason):
            state.status = .err
            state.latestData = nil
            state.statusDetail = reason
        }
        publish(for: kind)
    }

    // MARK: - Countdown / Activity / Simulation Expiry Loop

    @objc private func handleAnimationTick() {
        let now = Date()
        if now.timeIntervalSince(lastActivityRescan) >= 10 {
            lastActivityRescan = now
            activityMonitor.start()
        }
        for kind in AgentKind.allCases {
            guard let state = states[kind] else { continue }
            state.activityActive = activityMonitor.isActive(kind, now: now)
            if let until = state.simUntil, now >= until {
                state.simUntil = nil
                if !state.isSimulationExplicitlyEnabled { state.simSession = nil; state.simWeekly = nil }
            }
            if let p = state.pulseUntil, now >= p { state.pulseUntil = nil }
            publish(for: kind, now: now, onlyIfChanged: true)
        }
    }

    private func publish(for kind: AgentKind, now: Date = Date(), onlyIfChanged: Bool = false) {
        guard let state = states[kind] else { return }
        let snap = state.makeSnapshot(now: now)
        if onlyIfChanged && snapshots[kind] == snap { return }
        snapshots[kind] = snap
        for handler in observers.values {
            handler(snap)
        }
    }
}
