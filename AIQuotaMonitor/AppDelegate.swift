import AppKit
import Combine
import SwiftUI

private extension NSTouchBarItem.Identifier {
    static let exitButton = NSTouchBarItem.Identifier("com.local.HelloTouchBar.exit")
    static let clashButton = NSTouchBarItem.Identifier("com.local.HelloTouchBar.clash")
    static let agentsGroup = NSTouchBarItem.Identifier("com.local.HelloTouchBar.agents")
}

private extension Notification.Name {
    static let activateExistingInstance = Notification.Name("com.local.HelloTouchBar.activateExisting")
}

// MARK: - Shared Touch Bar Controller (Preserves Original Compact Touch Bar Design)

@MainActor
final class TouchBarController: NSObject, NSTouchBarDelegate {
    private let store: QuotaDashboardStore
    private var agentViews: [AgentKind: NSHashTable<AgentTouchBarView>] = [:]
    private var observerToken: UUID?

    init(store: QuotaDashboardStore) {
        self.store = store
        super.init()
        for kind in AgentKind.allCases {
            agentViews[kind] = NSHashTable<AgentTouchBarView>.weakObjects()
        }
        observerToken = store.addObserver { [weak self] snapshot in
            guard let views = self?.agentViews[snapshot.kind]?.allObjects else { return }
            for view in views {
                view.apply(snapshot)
            }
        }
    }

    func detach() {
        if let token = observerToken {
            store.removeObserver(token)
            observerToken = nil
        }
        for table in agentViews.values {
            table.removeAllObjects()
        }
    }

    /// Offscreen rendering of the app's Touch Bar items (no Screen Recording permission needed).
    func renderTouchBarImage() -> NSImage? {
        let w = AgentTouchBarView.regularWidth, gap: CGFloat = 8, pad: CGFloat = 6
        let kinds = AgentKind.allCases
        let width = pad * 2 + CGFloat(kinds.count) * w + CGFloat(kinds.count) * gap + 34
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 30 + pad * 2))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        for (i, kind) in kinds.enumerated() {
            let view = AgentTouchBarView(kind: kind, onToggle: {}, onReset: {})
            view.apply(store.snapshot(for: kind))
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: pad + CGFloat(i) * (w + gap)),
                view.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            ])
        }
        let clash = NSButton(image: AgentIcons.boxingGloveImage(size: 16), target: nil, action: nil)
        clash.bezelColor = NSColor(white: 0.16, alpha: 1)
        clash.frame = NSRect(x: width - pad - 34, y: pad, width: 34, height: 30)
        container.addSubview(clash)
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: container.frame.width, height: container.frame.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = container
        window.orderFrontRegardless()
        container.layoutSubtreeIfNeeded()
        container.display()
        func flush(_ l: CALayer) { l.displayIfNeeded(); l.sublayers?.forEach(flush) }
        if let l = container.layer { flush(l) }
        CATransaction.flush()
        defer { window.orderOut(nil) }
        guard let layer = container.layer else { return nil }
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(container.bounds.width * scale),
                                         pixelsHigh: Int(container.bounds.height * scale), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        ctx.cgContext.scaleBy(x: scale, y: scale)
        layer.render(in: ctx.cgContext)
        rep.size = container.bounds.size
        let image = NSImage(size: container.bounds.size)
        image.addRepresentation(rep)
        return image
    }

    @objc private func openClash() {
        AgentIcons.openClashYourQuotas()
    }

    func makeTouchBar() -> NSTouchBar {
        let touchBar = NSTouchBar()
        touchBar.delegate = self
        touchBar.defaultItemIdentifiers = [
            .agentsGroup,
            .flexibleSpace,
            .clashButton,
        ]
        return touchBar
    }

    func touchBar(
        _ touchBar: NSTouchBar,
        makeItemForIdentifier identifier: NSTouchBarItem.Identifier
    ) -> NSTouchBarItem? {
        if identifier == .agentsGroup {
            // Four equal-width provider cards; compressed together when the Touch Bar is short on space.
            let items = AgentKind.allCases.compactMap { self.touchBar(touchBar, makeItemForIdentifier: $0.touchBarIdentifier) }
            let group = NSGroupTouchBarItem(identifier: identifier, items: items)
            group.prefersEqualWidths = true
            group.preferredItemWidth = AgentTouchBarView.regularWidth
            group.prioritizedCompressionOptions = [.reduceMetrics]
            group.visibilityPriority = .high
            return group
        }

        if identifier == .exitButton {
            let item = NSCustomTouchBarItem(identifier: identifier)
            item.visibilityPriority = .low
            item.view = ExitTouchBarButton {
                NSApp.terminate(nil)
            }
            return item
        }

        if identifier == .clashButton {
            let item = NSCustomTouchBarItem(identifier: identifier)
            let button = NSButton(
                image: AgentIcons.boxingGloveImage(size: 16),
                target: self,
                action: #selector(openClash)
            )
            button.bezelColor = NSColor(white: 0.16, alpha: 1)
            button.setAccessibilityLabel("Open Clash Your Quotas")
            button.widthAnchor.constraint(equalToConstant: 34).isActive = true
            item.view = button
            item.visibilityPriority = .high
            return item
        }

        if let kind = AgentKind.allCases.first(where: { $0.touchBarIdentifier == identifier }) {
            let item = NSCustomTouchBarItem(identifier: identifier)
            let view = AgentTouchBarView(
                kind: kind,
                onToggle: { [weak self] in
                    self?.store.handleShortPress(for: kind)
                },
                onReset: { [weak self] in
                    self?.store.handleLongPress(for: kind)
                }
            )
            view.apply(store.snapshot(for: kind))
            agentViews[kind]?.add(view)
            item.view = view
            return item
        }

        return nil
    }
}

// MARK: - AppDelegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let store = QuotaDashboardStore.shared
    private let preferences = FloatingBarPreferences()
    private lazy var touchBarController = TouchBarController(store: store)

    private var floatingPanel: FloatingBarPanel?
    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()

    private var mainMenuToggleItem: NSMenuItem?
    private var mainMenuAlwaysOnTopItem: NSMenuItem?
    private var mainMenuTouchBarItem: NSMenuItem?
    private var mainMenuDetailedModeItem: NSMenuItem?
    private var mainMenuLaunchAtLoginItem: NSMenuItem?
    private var mainMenuSimItems: [AgentKind: NSMenuItem] = [:]
    private var lastBecameActiveAt: Date = .distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.applicationIconImage = makeDockAppIcon()

        setupMainMenu()
        setupStatusBarItem()
        setupFloatingPanel()
        bindPreferences()
        observeSingleInstanceActivation()

        store.start()

        if preferences.isVisible {
            showFloatingPanel(activateApp: true)
        } else {
            activateApplication()
        }
        preferences.isAppActive = NSApp.isActive
        rebindTouchBar(forceRebuild: true)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        lastBecameActiveAt = Date()
        preferences.isAppActive = true
        if preferences.isVisible, let panel = floatingPanel {
            panel.makeKeyAndOrderFront(nil)
        }
        rebindTouchBar(forceRebuild: false)
        syncMainMenuLabels()
    }

    func applicationDidResignActive(_ notification: Notification) {
        preferences.isAppActive = false
        syncMainMenuLabels()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard let panel = floatingPanel, notification.object as AnyObject? === panel else { return }
        rebindTouchBar(forceRebuild: false)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === floatingPanel {
            preferences.isVisible = false
            return false
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDashboardAndFocus()
        return true
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()

        let showItem = NSMenuItem(
            title: preferences.isVisible ? "Hide Dashboard" : "Show Dashboard",
            action: #selector(toggleDashboardVisibility),
            keyEquivalent: ""
        )
        showItem.target = self
        menu.addItem(showItem)

        let pinItem = NSMenuItem(
            title: "Always on Top",
            action: #selector(toggleAlwaysOnTop),
            keyEquivalent: ""
        )
        pinItem.target = self
        pinItem.state = preferences.alwaysOnTop ? .on : .off
        menu.addItem(pinItem)

        let modeItem = NSMenuItem(
            title: "Detailed Mode",
            action: #selector(toggleDisplayMode),
            keyEquivalent: ""
        )
        modeItem.target = self
        modeItem.state = preferences.displayMode == .detailed ? .on : .off
        menu.addItem(modeItem)

        preferences.syncLaunchAtLoginStatus()
        let loginItem = NSMenuItem(
            title: preferences.launchAtLoginRequiresApproval
                ? "Launch at Login (Approve in System Settings)"
                : "Launch at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        loginItem.target = self
        loginItem.state = launchAtLoginMenuState()
        menu.addItem(loginItem)

        let refreshItem = NSMenuItem(
            title: "Refresh Real Quotas",
            action: #selector(refreshRealQuotas),
            keyEquivalent: ""
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        let tbItem = NSMenuItem(
            title: touchBarMenuTitle(),
            action: #selector(toggleTouchBarFromMenu),
            keyEquivalent: ""
        )
        tbItem.target = self
        tbItem.state = touchBarMenuState()
        menu.addItem(tbItem)

        return menu
    }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
        cancellables.removeAll()
        touchBarController.detach()
        store.stop()

        floatingPanel?.touchBar = nil
        NSApp.touchBar = nil

        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    // MARK: - Single-Instance Activation Listener

    private func observeSingleInstanceActivation() {
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleExternalActivateRequest),
            name: .activateExistingInstance,
            object: nil
        )
    }

    @objc private func handleExternalActivateRequest() {
        showDashboardAndFocus()
    }

    // MARK: - Floating Panel Setup & Position Persistence (Single Window Guaranteed)

    private func setupFloatingPanel() {
        guard floatingPanel == nil else { return }

        let initialSize = NSSize(width: 792, height: 186)
        let panel = FloatingBarPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            touchBarProvider: { [weak self] in
                guard let self, self.preferences.touchBarEnabled else { return nil }
                return self.touchBarController.makeTouchBar()
            }
        )
        panel.delegate = self

        let rootView = FloatingDashboardView(
            store: store,
            preferences: preferences,
            onRefresh: { [weak self] in
                self?.store.refreshLiveQuotasNow()
            },
            onToggleTouchBar: { [weak self] in
                self?.toggleTouchBarFromFloatingWindow()
            },
            onHide: { [weak self] in
                self?.preferences.isVisible = false
            }
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView

        let fittingSize = hostingView.fittingSize
        panel.setContentSize(fittingSize)
        panel.applyAlwaysOnTop(preferences.alwaysOnTop)

        positionPanel(panel)
        self.floatingPanel = panel
    }

    private func positionPanel(_ panel: NSPanel) {
        if let saved = preferences.savedOrigin, isOriginOnVisibleScreen(saved, size: panel.frame.size) {
            panel.setFrameOrigin(saved)
            return
        }
        placePanelAtDefaultLocation(panel)
    }

    private func placePanelAtDefaultLocation(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            panel.center()
            return
        }
        let visible = screen.visibleFrame
        let x = visible.midX - panel.frame.width * 0.5
        let y = visible.minY + 36
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
    }

    private func isOriginOnVisibleScreen(_ origin: NSPoint, size: NSSize) -> Bool {
        let rect = NSRect(origin: origin, size: size)
        return NSScreen.screens.contains { screen in
            screen.visibleFrame.intersects(rect)
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel = floatingPanel, notification.object as AnyObject? === panel else { return }
        preferences.savedOrigin = panel.frame.origin
    }

    private func bindPreferences() {
        preferences.$isVisible
            .removeDuplicates()
            .sink { [weak self] visible in
                guard let self else { return }
                if visible {
                    self.showFloatingPanel(activateApp: false)
                } else {
                    self.floatingPanel?.orderOut(nil)
                }
                self.rebindTouchBar(forceRebuild: true)
                self.syncMainMenuLabels()
            }
            .store(in: &cancellables)

        preferences.$alwaysOnTop
            .removeDuplicates()
            .sink { [weak self] alwaysOnTop in
                guard let self else { return }
                self.floatingPanel?.applyAlwaysOnTop(alwaysOnTop)
                self.syncMainMenuLabels()
            }
            .store(in: &cancellables)

        preferences.$touchBarEnabled
            .removeDuplicates()
            .sink { [weak self] _ in
                guard let self else { return }
                self.rebindTouchBar(forceRebuild: true)
                self.syncMainMenuLabels()
            }
            .store(in: &cancellables)

        preferences.$displayMode
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in
                guard let self else { return }
                DispatchQueue.main.async {
                    self.resizeFloatingPanelToFit()
                }
                self.syncMainMenuLabels()
            }
            .store(in: &cancellables)
    }

    private func resizeFloatingPanelToFit() {
        guard let panel = floatingPanel, let contentView = panel.contentView else { return }
        contentView.layoutSubtreeIfNeeded()
        let newSize = contentView.fittingSize
        var frame = panel.frame
        frame.size = newSize

        if let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            frame.origin.x = min(max(frame.origin.x, visible.minX), max(visible.minX, visible.maxX - frame.width))
            frame.origin.y = min(max(frame.origin.y, visible.minY), max(visible.minY, visible.maxY - frame.height))
        }

        panel.setFrame(frame, display: true, animate: false)
        preferences.savedOrigin = panel.frame.origin
    }

    private func showFloatingPanel(activateApp: Bool) {
        guard let panel = floatingPanel else { return }
        panel.applyAlwaysOnTop(preferences.alwaysOnTop)
        panel.makeKeyAndOrderFront(nil)
        if activateApp {
            activateApplication()
        }
    }

    private func showDashboardAndFocus() {
        preferences.isVisible = true
        showFloatingPanel(activateApp: true)
        if preferences.touchBarEnabled {
            rebindTouchBar(forceRebuild: true)
        }
        syncMainMenuLabels()
    }

    private func activateApplication() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func rebindTouchBar(forceRebuild: Bool) {
        guard preferences.touchBarEnabled else {
            floatingPanel?.touchBar = nil
            NSApp.touchBar = nil
            return
        }

        if preferences.isVisible, let panel = floatingPanel {
            NSApp.touchBar = nil
            if forceRebuild || panel.touchBar == nil {
                panel.touchBar = nil
                panel.touchBar = touchBarController.makeTouchBar()
            }
        } else {
            floatingPanel?.touchBar = nil
            if forceRebuild || NSApp.touchBar == nil {
                NSApp.touchBar = nil
                NSApp.touchBar = touchBarController.makeTouchBar()
            }
        }
    }

    // MARK: - macOS Menu Bar Status Item

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let symbol = NSImage(
                systemSymbolName: "gauge.with.dots.needle.67percent",
                accessibilityDescription: "AI Quota Monitor"
            )
            symbol?.isTemplate = true
            button.image = symbol
            button.toolTip = "AI Quota Monitor"
        }

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
    }

    private func touchBarMenuTitle() -> String {
        if preferences.isTouchBarActuallyActive {
            return "Touch Bar: ON (Turn Off)"
        } else if preferences.touchBarEnabled {
            return "Restore Touch Bar (Focus App)"
        } else {
            return "Touch Bar: OFF (Turn On)"
        }
    }

    private func touchBarMenuState() -> NSControl.StateValue {
        if preferences.isTouchBarActuallyActive { return .on }
        if preferences.touchBarEnabled { return .mixed }
        return .off
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusItem?.menu else { return }
        menu.removeAllItems()

        let showDashboardItem = NSMenuItem(
            title: preferences.isVisible ? "Hide Dashboard" : "Show Dashboard",
            action: #selector(toggleDashboardVisibility),
            keyEquivalent: ""
        )
        showDashboardItem.target = self
        menu.addItem(showDashboardItem)

        let touchBarItem = NSMenuItem(
            title: touchBarMenuTitle(),
            action: #selector(toggleTouchBarFromMenu),
            keyEquivalent: ""
        )
        touchBarItem.target = self
        touchBarItem.state = touchBarMenuState()
        menu.addItem(touchBarItem)

        let pinItem = NSMenuItem(
            title: "Always on Top",
            action: #selector(toggleAlwaysOnTop),
            keyEquivalent: ""
        )
        pinItem.target = self
        pinItem.state = preferences.alwaysOnTop ? .on : .off
        menu.addItem(pinItem)

        let modeItem = NSMenuItem(
            title: "Detailed Mode",
            action: #selector(toggleDisplayMode),
            keyEquivalent: ""
        )
        modeItem.target = self
        modeItem.state = preferences.displayMode == .detailed ? .on : .off
        menu.addItem(modeItem)

        preferences.syncLaunchAtLoginStatus()
        let loginItem = NSMenuItem(
            title: preferences.launchAtLoginRequiresApproval
                ? "Launch at Login (Approve in System Settings)"
                : "Launch at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        loginItem.target = self
        loginItem.state = launchAtLoginMenuState()
        menu.addItem(loginItem)

        let refreshItem = NSMenuItem(
            title: store.isRefreshingLiveQuotas ? "Refreshing Quotas…" : "Refresh Real Quotas",
            action: #selector(refreshRealQuotas),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        refreshItem.isEnabled = !store.isRefreshingLiveQuotas
        menu.addItem(refreshItem)

        let snapshotItem = NSMenuItem(
            title: "Copy Snapshot PNG",
            action: #selector(copyDashboardSnapshot),
            keyEquivalent: ""
        )
        snapshotItem.target = self
        menu.addItem(snapshotItem)

        let touchBarCaptureItem = NSMenuItem(
            title: "Capture Touch Bar PNG",
            action: #selector(captureTouchBarImage),
            keyEquivalent: ""
        )
        touchBarCaptureItem.target = self
        menu.addItem(touchBarCaptureItem)

        let resetPosItem = NSMenuItem(
            title: "Reset Dashboard Position",
            action: #selector(resetFloatingBarPosition),
            keyEquivalent: ""
        )
        resetPosItem.target = self
        menu.addItem(resetPosItem)

        menu.addItem(.separator())

        let simHeader = NSMenuItem(title: "Simulation Mode", action: nil, keyEquivalent: "")
        simHeader.isEnabled = false
        menu.addItem(simHeader)

        for kind in AgentKind.allCases {
            let snap = store.snapshot(for: kind)
            let simItem = NSMenuItem(
                title: "Simulate \(kind.displayName)",
                action: #selector(toggleProviderSimulation(_:)),
                keyEquivalent: ""
            )
            simItem.target = self
            simItem.representedObject = kind.rawValue
            simItem.state = snap.isSimulationExplicitlyEnabled ? .on : .off
            menu.addItem(simItem)
        }

        menu.addItem(.separator())

        for kind in AgentKind.allCases {
            let snap = store.snapshot(for: kind)
            var parts = ["\(kind.displayName): \(snap.mode.rawValue)"]
            if snap.mode.isUnavailable {
                parts.append("-- · ↻ --")
                if let detail = snap.statusDetail {
                    parts.append("(\(detail))")
                }
            } else {
                parts.append("5h \(snap.displayPercentageText)")
                if let weekly = snap.weeklyBadgeText {
                    parts.append("· \(weekly)")
                }
                parts.append("· \(snap.displayModelText)")
            }
            let statusLine = NSMenuItem(title: parts.joined(separator: " "), action: nil, keyEquivalent: "")
            statusLine.isEnabled = false
            menu.addItem(statusLine)
        }

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit AI Quota Monitor",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)
    }

    // MARK: - About & Help

    private var aboutWindow: NSWindow?

    @objc private func showAboutPanel() {
        if aboutWindow == nil {
            let host = NSHostingView(rootView: AboutView())
            host.frame.size = host.fittingSize
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                                  styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.title = "About AI Quota Monitor"
            window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
            window.contentView = host
            window.isReleasedWhenClosed = false
            window.center()
            aboutWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        aboutWindow?.makeKeyAndOrderFront(nil)
    }

    private var userGuideWindow: NSWindow?

    @objc private func showUserGuide() {
        if userGuideWindow == nil {
            let guide = """
            AI Quota Monitor — User Guide

            Shows the remaining 5-hour and weekly quotas of Claude Code, Codex, Antigravity and Grok, in a floating dashboard and on the Touch Bar.

            Status badges
            • LIVE — real quota read from the provider's official local CLI.
            • SIM — simulated values (Grok, or a temporary click simulation).
            • OFF — no signed-in account or CLI not found.
            • ERR — the quota could not be read (hover the card for the reason).

            Data sources (no direct API calls, no AI prompts)
            • Claude Code: the local claude CLI and its /usage screen. Requires a signed-in CLI and an empty, trusted probe folder listed in ~/Library/Application Support/AI Quota Monitor/claude-probe-path.txt.
            • Codex: codex app-server with your existing ChatGPT sign-in.
            • Antigravity: agy /usage, cached for 10 minutes.
            • Grok: simulation only.
            Quotas refresh at launch, every 5 minutes, and with the Refresh button.

            Interactions
            • Click a card: temporary simulation for 20 seconds (session −7, weekly −2). Claude only plays its animation.
            • Hold 1 second: cancel the simulation and restore real values.
            • A pulsing border means the agent is working (its session files changed in the last 25 seconds).

            Clash Your Quotas 🥊
            Tired of AI quotas? Blow off some steam! Click the boxing gloves to play Clash Your Quotas.
            https://quotas.zorveo.xyz

            Dashboard controls
            Refresh · Copy PNG snapshot · Clash Your Quotas (opens quotas.zorveo.xyz) · Always on Top · Hide.
            The Dashboard menu also offers Capture Touch Bar PNG, display mode and Launch at Login.
            """
            let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 520, height: 460))
            textView.string = guide
            textView.isEditable = false
            textView.font = NSFont.systemFont(ofSize: 13)
            textView.textContainerInset = NSSize(width: 16, height: 16)
            if let storage = textView.textStorage {
                let url = AgentIcons.clashURL.absoluteString
                let range = (guide as NSString).range(of: url)
                if range.location != NSNotFound {
                    storage.addAttributes([.link: AgentIcons.clashURL, .toolTip: "Play Clash Your Quotas"], range: range)
                }
            }
            let scroll = NSScrollView(frame: textView.frame)
            scroll.hasVerticalScroller = true
            scroll.documentView = textView
            textView.autoresizingMask = [.width]
            let window = NSWindow(contentRect: textView.frame, styleMask: [.titled, .closable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "AI Quota Monitor Help"
            window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
            window.contentView = scroll
            window.isReleasedWhenClosed = false
            window.center()
            userGuideWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        userGuideWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Application Menu Bar

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        let aboutItem = NSMenuItem(title: "About AI Quota Monitor", action: #selector(showAboutPanel), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit AI Quota Monitor",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu

        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "Dashboard")

        let toggleItem = NSMenuItem(
            title: "Show Dashboard",
            action: #selector(toggleDashboardVisibility),
            keyEquivalent: "b"
        )
        toggleItem.keyEquivalentModifierMask = [.command, .shift]
        toggleItem.target = self
        viewMenu.addItem(toggleItem)
        self.mainMenuToggleItem = toggleItem

        let hideWindowItem = NSMenuItem(
            title: "Hide Window",
            action: #selector(hideDashboardWindow),
            keyEquivalent: "w"
        )
        hideWindowItem.target = self
        viewMenu.addItem(hideWindowItem)

        let restoreTouchBarItem = NSMenuItem(
            title: "Touch Bar: ON",
            action: #selector(toggleTouchBarFromMenu),
            keyEquivalent: "t"
        )
        restoreTouchBarItem.target = self
        viewMenu.addItem(restoreTouchBarItem)
        self.mainMenuTouchBarItem = restoreTouchBarItem

        let pinItem = NSMenuItem(
            title: "Always on Top",
            action: #selector(toggleAlwaysOnTop),
            keyEquivalent: "t"
        )
        pinItem.keyEquivalentModifierMask = [.command, .shift]
        pinItem.target = self
        viewMenu.addItem(pinItem)
        self.mainMenuAlwaysOnTopItem = pinItem

        let modeItem = NSMenuItem(
            title: "Detailed Mode",
            action: #selector(toggleDisplayMode),
            keyEquivalent: "d"
        )
        modeItem.target = self
        viewMenu.addItem(modeItem)
        self.mainMenuDetailedModeItem = modeItem

        let loginItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        loginItem.target = self
        viewMenu.addItem(loginItem)
        self.mainMenuLaunchAtLoginItem = loginItem

        viewMenu.addItem(.separator())

        let refreshItem = NSMenuItem(
            title: "Refresh Real Quotas",
            action: #selector(refreshRealQuotas),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        viewMenu.addItem(refreshItem)

        let snapshotItem = NSMenuItem(
            title: "Copy Snapshot PNG",
            action: #selector(copyDashboardSnapshot),
            keyEquivalent: "c"
        )
        snapshotItem.keyEquivalentModifierMask = [.command, .shift]
        snapshotItem.target = self
        viewMenu.addItem(snapshotItem)

        let touchBarCaptureItem = NSMenuItem(
            title: "Capture Touch Bar PNG",
            action: #selector(captureTouchBarImage),
            keyEquivalent: ""
        )
        touchBarCaptureItem.target = self
        viewMenu.addItem(touchBarCaptureItem)

        let resetPosItem = NSMenuItem(
            title: "Reset Dashboard Position",
            action: #selector(resetFloatingBarPosition),
            keyEquivalent: ""
        )
        resetPosItem.target = self
        viewMenu.addItem(resetPosItem)

        viewMenu.addItem(.separator())

        for kind in AgentKind.allCases {
            let simItem = NSMenuItem(
                title: "Simulate \(kind.displayName)",
                action: #selector(toggleProviderSimulation(_:)),
                keyEquivalent: ""
            )
            simItem.target = self
            simItem.representedObject = kind.rawValue
            viewMenu.addItem(simItem)
            mainMenuSimItems[kind] = simItem
        }

        viewMenuItem.submenu = viewMenu
        let helpMenuItem = NSMenuItem()
        mainMenu.addItem(helpMenuItem)
        let helpMenu = NSMenu(title: "Help")
        let guideItem = NSMenuItem(title: "Help & User Guide", action: #selector(showUserGuide), keyEquivalent: "?")
        guideItem.target = self
        helpMenu.addItem(guideItem)
        helpMenuItem.submenu = helpMenu
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = mainMenu
        syncMainMenuLabels()
    }

    private func launchAtLoginMenuState() -> NSControl.StateValue {
        if preferences.launchAtLoginRequiresApproval { return .mixed }
        return preferences.launchAtLogin ? .on : .off
    }

    private func syncMainMenuLabels() {
        preferences.syncLaunchAtLoginStatus()
        mainMenuToggleItem?.title = preferences.isVisible ? "Hide Dashboard" : "Show Dashboard"
        mainMenuAlwaysOnTopItem?.state = preferences.alwaysOnTop ? .on : .off
        mainMenuDetailedModeItem?.state = preferences.displayMode == .detailed ? .on : .off
        mainMenuLaunchAtLoginItem?.title = preferences.launchAtLoginRequiresApproval
            ? "Launch at Login (Approve in System Settings)"
            : "Launch at Login"
        mainMenuLaunchAtLoginItem?.state = launchAtLoginMenuState()
        mainMenuTouchBarItem?.title = touchBarMenuTitle()
        mainMenuTouchBarItem?.state = touchBarMenuState()
        for kind in AgentKind.allCases {
            let enabled = store.snapshot(for: kind).isSimulationExplicitlyEnabled
            mainMenuSimItems[kind]?.state = enabled ? .on : .off
        }
    }

    // MARK: - Actions

    @objc private func restoreCustomTouchBar() {
        preferences.touchBarEnabled = true
        activateApplication()
        if preferences.isVisible {
            showFloatingPanel(activateApp: true)
        }
        rebindTouchBar(forceRebuild: true)
        syncMainMenuLabels()
    }

    private func toggleTouchBarFromFloatingWindow() {
        if !preferences.touchBarEnabled {
            restoreCustomTouchBar()
            return
        }

        let justActivated = !preferences.isAppActive || Date().timeIntervalSince(lastBecameActiveAt) < 0.45
        if justActivated {
            restoreCustomTouchBar()
        } else {
            preferences.touchBarEnabled = false
            rebindTouchBar(forceRebuild: false)
            syncMainMenuLabels()
        }
    }

    @objc private func toggleTouchBarFromMenu() {
        if preferences.isTouchBarActuallyActive {
            preferences.touchBarEnabled = false
            rebindTouchBar(forceRebuild: false)
            syncMainMenuLabels()
        } else {
            restoreCustomTouchBar()
        }
    }

    @objc private func toggleProviderSimulation(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let kind = AgentKind(rawValue: raw)
        else { return }
        store.toggleSimulationMode(for: kind)
        syncMainMenuLabels()
    }

    @objc private func toggleDashboardVisibility() {
        if preferences.isVisible {
            preferences.isVisible = false
        } else {
            showDashboardAndFocus()
        }
    }

    @objc private func hideDashboardWindow() {
        preferences.isVisible = false
    }

    @objc private func toggleAlwaysOnTop() {
        preferences.alwaysOnTop.toggle()
    }

    @objc private func toggleDisplayMode() {
        preferences.displayMode = preferences.displayMode.toggled
    }

    @objc private func toggleLaunchAtLogin() {
        preferences.toggleLaunchAtLogin()
        syncMainMenuLabels()
    }

    @objc private func refreshRealQuotas() {
        store.refreshLiveQuotasNow()
    }

    /// Saves a PNG of the Touch Bar items to the Desktop and copies it to the clipboard.
    @objc private func captureTouchBarImage() {
        guard let image = touchBarController.renderTouchBarImage(),
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { NSSound.beep(); return }
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/Touch Bar \(stamp.string(from: Date())).png")
        try? png.write(to: url)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    @objc private func copyDashboardSnapshot() {
        DashboardSnapshotExporter.copyDashboardPNGToClipboard(
            snapshots: store.snapshots,
            displayMode: preferences.displayMode
        )
    }

    @objc private func resetFloatingBarPosition() {
        preferences.savedOrigin = nil
        if let panel = floatingPanel {
            placePanelAtDefaultLocation(panel)
            preferences.savedOrigin = panel.frame.origin
            showDashboardAndFocus()
        }
    }

    // MARK: - Native macOS Dock Icon (Dark OLED Squircle with 3 Quota Bars)

    private func makeDockAppIcon() -> NSImage {
        let size: CGFloat = 512
        return NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            // Standard macOS Big Sur+ squircle inset
            let inset = size * 0.088
            let iconRect = rect.insetBy(dx: inset, dy: inset)
            let cornerRadius = iconRect.width * 0.225
            let squircle = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

            // Subtle drop shadow + dark OLED gradient background
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: NSColor.black.withAlphaComponent(0.45).cgColor)
            ctx.addPath(squircle)
            ctx.setFillColor(NSColor(srgbRed: 0.075, green: 0.080, blue: 0.092, alpha: 1.0).cgColor)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(squircle)
            ctx.clip()

            let bgColors = [
                NSColor(srgbRed: 0.125, green: 0.132, blue: 0.150, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.055, green: 0.060, blue: 0.070, alpha: 1.0).cgColor,
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0.0, 1.0]) {
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: iconRect.midX, y: iconRect.maxY),
                    end: CGPoint(x: iconRect.midX, y: iconRect.minY),
                    options: []
                )
            }

            // Three clean horizontal OLED quota bars (Claude orange, Codex white, Antigravity cyan)
            let barConfigs: [(yRatio: CGFloat, fillRatio: CGFloat, color: NSColor)] = [
                (0.67, 0.90, AgentKind.claudeCode.dashboardAccentColor),
                (0.50, 0.62, AgentKind.codex.dashboardAccentColor),
                (0.33, 0.80, AgentKind.antigravity.dashboardAccentColor),
            ]
            let barX = iconRect.minX + iconRect.width * 0.16
            let barW = iconRect.width * 0.68
            let barH = iconRect.height * 0.095

            for cfg in barConfigs {
                let y = iconRect.minY + iconRect.height * cfg.yRatio - barH * 0.5
                let trackRect = CGRect(x: barX, y: y, width: barW, height: barH)
                let trackPath = CGPath(roundedRect: trackRect, cornerWidth: barH * 0.5, cornerHeight: barH * 0.5, transform: nil)
                ctx.addPath(trackPath)
                ctx.setFillColor(NSColor.white.withAlphaComponent(0.12).cgColor)
                ctx.fillPath()

                let fillRect = CGRect(x: barX, y: y, width: barW * cfg.fillRatio, height: barH)
                let fillPath = CGPath(roundedRect: fillRect, cornerWidth: barH * 0.5, cornerHeight: barH * 0.5, transform: nil)
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: 12, color: cfg.color.withAlphaComponent(0.45).cgColor)
                ctx.addPath(fillPath)
                ctx.setFillColor(cfg.color.cgColor)
                ctx.fillPath()
                ctx.restoreGState()
            }

            ctx.restoreGState()

            // Subtle specular rim highlight
            ctx.addPath(squircle)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor)
            ctx.setLineWidth(3.0)
            ctx.strokePath()

            return true
        }
    }
}
