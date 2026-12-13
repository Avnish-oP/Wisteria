import AppKit
import SwiftUI
import Combine
import OSLog

final class EdgePanel: NSPanel {
    var takesKeyboardFocus = true
    override var canBecomeKey: Bool { takesKeyboardFocus }
    override var canBecomeMain: Bool { false }
}

final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class Desktop: NSObject, NSApplicationDelegate {
    private let store: WorkStore

    init(workspaceURL: URL?) {
        store = WorkStore(url: workspaceURL)
        super.init()
    }
    private let logger = Logger(subsystem: "local.wisteria.mac", category: "Panel")
    private let state = PanelState()
    private var tab: EdgePanel!
    private var panel: EdgePanel!
    private var menu: NSStatusItem!
    private var banner: EdgePanel!
    private var reminderTimer: Timer?
    private var bannerDismissal: DispatchWorkItem?
    private var bannerIDs: Set<UUID> = []
    private var escapeMonitor: Any?
    private var routeObserver: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = makePanel(size: NSSize(width: 440, height: 584))
        tab = makePanel(size: NSSize(width: 48, height: 72))
        banner = makePanel(size: NSSize(width: 320, height: 68))
        banner.title = "Wisteria Reminder"
        banner.takesKeyboardFocus = false
        banner.level = NSWindow.Level(rawValue: tab.level.rawValue + 2)
        tab.takesKeyboardFocus = false
        tab.title = "Wisteria Flame"
        panel.title = "Wisteria Assistant"
        panel.level = NSWindow.Level(rawValue: tab.level.rawValue + 1)
        tab.contentView = ClickThroughHostingView(rootView: EdgeTab(store: store, action: toggle))
        panel.contentView = ClickThroughHostingView(rootView: Assistant(store: store, state: state,
                                                              close: close, reposition: position))
        routeObserver = state.$route.sink { [weak self] route in
            if route == .series || route == .task || route == .project || route == .reminderEditor || route == .learningEditor {
                self?.panel.makeKey()
            }
        }
        menu = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menu.button?.image = NSImage(systemSymbolName: "flame", accessibilityDescription: "Wisteria")
        let actions = NSMenu()
        for (title, action, key) in [("Toggle Wisteria", #selector(toggle), ""),
                                      ("Reminders", #selector(openReminders), ""),
                                      ("Settings", #selector(settings), ","),
                                      ("Quit Wisteria", #selector(NSApplication.terminate(_:)), "q")] {
            let item = actions.addItem(withTitle: title, action: action, keyEquivalent: key)
            if action != #selector(NSApplication.terminate(_:)) { item.target = self }
        }
        menu.menu = actions
        NotificationCenter.default.addObserver(self, selector: #selector(position),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, self?.panel.isVisible == true {
                self?.close()
                return nil
            }
            return event
        }
        position()
        tab.orderFrontRegardless()
        checkReminders()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.checkReminders() }
        RunLoop.main.add(timer, forMode: .common)
        reminderTimer = timer
        if ProcessInfo.processInfo.arguments.contains("--show") { toggle() }
    }

    private func makePanel(size: NSSize) -> EdgePanel {
        let window = EdgePanel(contentRect: NSRect(origin: .zero, size: size),
                               styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.isMovable = false
        return window
    }

    @objc private func position() {
        guard let screen = tab.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let bounds = screen.frame
        let right = UserDefaults.standard.bool(forKey: "rightEdge")
        let fullScreen = UserDefaults.standard.bool(forKey: "fullScreen")
        let height = UserDefaults.standard.object(forKey: "edgeHeight") as? Double ?? 0.28
        let tabY = visible.minY + max(0, visible.height - tab.frame.height) * height
        let tabX = right ? bounds.maxX - tab.frame.width : bounds.minX
        for window in [tab!, panel!, banner!] {
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle,
                                         fullScreen ? .fullScreenAuxiliary : .fullScreenNone]
        }
        tab.setFrameOrigin(NSPoint(x: tabX, y: tabY))
        let panelWidth = min(440, visible.width - 64)
        let panelHeight = min(584, visible.height - 20)
        let preferredX = right ? tabX - panelWidth - 7 : tabX + tab.frame.width + 7
        let panelX = max(visible.minX + 6, min(preferredX, visible.maxX - panelWidth - 6))
        let panelY = max(visible.minY + 8, min(tabY - 90, visible.maxY - panelHeight - 8))
        panel.setFrame(NSRect(x: panelX, y: panelY, width: panelWidth, height: panelHeight),
                       display: true)
        banner.setFrameOrigin(NSPoint(x: right ? visible.maxX - banner.frame.width - 12 : visible.minX + 12,
                                      y: visible.maxY - banner.frame.height - 12))
    }

    private func checkReminders() {
        let today = Calendar.current.startOfDay(for: .now)
        if store.data.series.contains(where: {
            Calendar.current.startOfDay(for: $0.anchor) <= today &&
                ($0.generatedThrough.map { Calendar.current.startOfDay(for: $0) < today } ?? true)
        }) {
            store.update { $0.reconcileSeries(at: .now) }
        }
        store.refreshReminders()
        let due = Set(store.dueReminders)
        if banner.isVisible, bannerIDs.isDisjoint(with: due) { dismissBanner() }
        let pending = store.data.reminders.filter { due.contains($0.id) && !$0.announced }
        guard let first = pending.min(by: { $0.dueDate < $1.dueDate }) else { return }
        let ids = Set(pending.map(\.id))
        guard store.update({ data in
            for index in data.reminders.indices where ids.contains(data.reminders[index].id) {
                data.reminders[index].announced = true
            }
        }) else { return }
        let title = pending.count == 1 ? first.title : "\(pending.count) reminders due"
        bannerIDs = ids
        banner.contentView = ClickThroughHostingView(rootView: ReminderBanner(title: title,
                                                                              open: openReminders,
                                                                              dismiss: dismissBanner))
        position()
        banner.orderFrontRegardless()
        bannerDismissal?.cancel()
        let dismissal = DispatchWorkItem { [weak self] in self?.dismissBanner() }
        bannerDismissal = dismissal
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: dismissal)
    }

    private func dismissBanner() {
        bannerDismissal?.cancel()
        bannerDismissal = nil
        banner.orderOut(nil)
        bannerIDs.removeAll()
    }

    @objc private func openReminders() {
        dismissBanner()
        state.route = .reminders
        present()
    }

    @objc private func toggle() {
        logger.notice("Flame toggled. Assistant was visible: \(self.panel.isVisible)")
        if panel.isVisible { close() }
        else {
            dismissBanner()
            state.route = !store.dueReminders.isEmpty ? .reminders : (store.data.focus == nil ? .next : .focus)
            present()
        }
    }

    @objc private func settings() {
        state.route = .settings
        present()
    }

    private func present() {
        state.visit = UUID()
        position()
        let animate = !panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = animate ? 0 : 1
        panel.orderFrontRegardless()
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                panel.animator().alphaValue = 1
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--inspect-panel") { panel.makeKey() }
        logger.notice("Assistant is visible: \(self.panel.isVisible)")
    }

    private func close() {
        state.route = .hidden
        panel.orderOut(nil)
    }
}

@main struct Wisteria {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let arguments = ProcessInfo.processInfo.arguments
        let workspace = arguments.firstIndex(of: "--workspace").flatMap { index in
            arguments.indices.contains(index + 1) ? URL(fileURLWithPath: arguments[index + 1]) : nil
        }
        let desktop = Desktop(workspaceURL: workspace)
        app.delegate = desktop
        withExtendedLifetime(desktop) { app.run() }
    }
}
