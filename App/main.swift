import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = Model()
    private let rope = RopeController()
    private let timerPanel = TimerPanel()
    private lazy var list = ListPanel(model: model)
    private var item: NSStatusItem!
    private var watch: AnyCancellable?
    private var wasOpen = false
    private var window: NSWindow?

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
        rope.onClick = { [weak self] in self?.toggleList() }
        rope.onTimer = { [weak self] minutes, point in
            guard let self = self else { return }
            self.timerPanel.ask(minutes: minutes, at: point, model: self.model)
        }
        watch = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateTitle() }
        model.onOpen = { [weak self] in self?.showWindow() }
        model.launch()
        if !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            showWindow()
        }
    }

    /// Opening the app again shows the list in a window, even if the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return false
    }

    /// The window follows the size of the list.
    private func listController() -> NSViewController {
        let controller = NSHostingController(rootView: ListView(model: model))
        controller.sizingOptions = .preferredContentSize
        return controller
    }

    private func showWindow() {
        let w = window ?? NSWindow(contentViewController: listController())
        if window == nil {
            w.title = "NotesnookReminder"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        model.checkAlerts()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    private func updateTitle() {
        let p = model.pomodoro
        let title = p.idle ? (model.dueCount > 0 ? " \(model.dueCount)" : "") : " \(clockText(p.remaining(model.now)))"
        if item.button?.title != title { item.button?.title = title }
    }

    @objc private func pressed() {
        guard let button = item.button, let window = button.window else { return }
        wasOpen = list.wasOpen
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        rope.begin(at: NSPoint(x: frame.midX, y: frame.minY))
    }

    private func toggleList() {
        if wasOpen { return list.close() }
        model.checkAlerts()
        list.open(below: NSEvent.mouseLocation)
    }
}

signal(SIGPIPE, SIG_IGN) // A crashed helper must not take the app down.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
