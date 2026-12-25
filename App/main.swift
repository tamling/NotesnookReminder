import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = Model()
    private let rope = RopeController()
    private let timerPanel = TimerPanel()
    private let popover = NSPopover()
    private var item: NSStatusItem!
    private var watch: AnyCancellable?
    private var closedAt = Date.distantPast
    private var wasOpen = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "NotesnookReminder"
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Notesnook Reminder")
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 0, weight: .regular)
            button.target = self
            button.action = #selector(pressed)
            _ = button.sendAction(on: [.leftMouseDown])
        }
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: ListView(model: model))
        rope.onClick = { [weak self] in self?.toggleList() }
        rope.onTimer = { [weak self] minutes, point in
            guard let self = self else { return }
            self.timerPanel.ask(minutes: minutes, at: point, model: self.model)
        }
        watch = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateTitle() }
        model.onOpen = { [weak self] in self?.showList() }
        model.launch()
    }

    private func updateTitle() {
        let p = model.pomodoro
        let title = p.idle ? (model.dueCount > 0 ? " \(model.dueCount)" : "") : " \(clockText(p.remaining(model.now)))"
        if item.button?.title != title { item.button?.title = title }
    }

    @objc private func pressed() {
        guard let button = item.button, let window = button.window else { return }
        // Schon das Drücken der Maustaste schließt die Liste. Der Klick soll sie dann nicht neu öffnen.
        wasOpen = popover.isShown || Date().timeIntervalSince(closedAt) < 0.3
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        rope.begin(at: NSPoint(x: frame.midX, y: frame.minY))
    }

    func popoverDidClose(_ notification: Notification) { closedAt = Date() }

    private func toggleList() {
        if wasOpen { popover.performClose(nil) } else { showList() }
    }

    private func showList() {
        guard let button = item.button, !popover.isShown else { return }
        model.checkAlerts()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}

signal(SIGPIPE, SIG_IGN) // Ein abgestürzter Helfer darf die App nicht mitreißen.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
