import AppKit
import SwiftUI

private final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }

/// Small form at the end of the rope. Return or clicking away saves, Esc discards.
@MainActor
final class TimerPanel: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var commit: (() -> Void)?

    func ask(minutes: Int, at point: NSPoint, model: Model) {
        close(save: true)
        let end = Date().addingTimeInterval(Double(minutes) * 60)
        let draft = TimerDraft()
        commit = {
            let title = draft.title.trimmingCharacters(in: .whitespaces)
            model.add(title: title.isEmpty ? "Timer \(Rope.label(minutes))" : title, date: end, category: draft.category)
        }
        let view = TimerForm(draft: draft, end: end, categories: model.categories,
                             save: { [weak self] in self?.close(save: true) },
                             cancel: { [weak self] in self?.close(save: false) })
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let area = (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let origin = NSPoint(x: max(area.minX + 8, min(point.x - size.width / 2, area.maxX - size.width - 8)),
                             y: max(area.minY + 8, min(point.y - size.height - 12, area.maxY - size.height - 8)))
        let p = KeyPanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.backgroundColor = .clear
        p.isOpaque = false
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = host
        p.delegate = self
        panel = p
        p.makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ notification: Notification) { close(save: true) }

    private func close(save: Bool) {
        guard let p = panel else { return }
        panel = nil
        p.delegate = nil
        p.orderOut(nil)
        if save { commit?() }
        commit = nil
    }
}

final class TimerDraft: ObservableObject {
    @Published var title = ""
    @Published var category = ""
}

private struct TimerForm: View {
    @ObservedObject var draft: TimerDraft
    let end: Date
    let categories: [String]
    let save: () -> Void
    let cancel: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("At \(end.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
            TextField("Remind me about …", text: $draft.title).focused($focused).onSubmit(save)
            CategoryField(text: $draft.category, known: categories).onSubmit(save)
        }
        .textFieldStyle(.roundedBorder)
        .padding(12)
        .frame(width: 260)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .onExitCommand(perform: cancel)
        .onAppear { focused = true }
    }
}
