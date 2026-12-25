import AppKit
import SwiftUI

@MainActor
func render(_ name: String, _ count: Int, setup: (Model) -> Void = { _ in }) {
    let titles = [("Check backup", "Homelab", -90.0), ("Tea", "", 4), ("Answer mails", "Work", 25),
                  ("A longer reminder title that needs to wrap onto a second line", "Work", 3000), ("Slides", "Work", 40000)]
    let items = (0..<count).map { i -> [String: Any] in
        let t = titles[i % titles.count]
        return ["id": "\(i)", "title": t.0, "category": t.1, "date": (Date().timeIntervalSince1970 + t.2 * 60) * 1000,
                "mode": "once", "done": false, "doneAt": 0, "note": true]
    } + (0..<min(count, 3)).map { ["id": "n\($0)", "title": ["GRC next semester", "Agreed dates", "Call the bank"][$0], "category": "",
        "date": 0, "mode": "none", "done": false, "doneAt": 0, "note": true] }
    let model = Model()
    model.receive(try! JSONSerialization.data(withJSONObject: ["type": "state", "reminders": items, "syncing": false, "syncError": "", "lastSynced": 0]))
    model.light = AlertLight(color: .green, text: "Notifications on, 3 scheduled")
    setup(model)
    let controller = NSHostingController(rootView: ListView(model: model, editing: name == "edit" ? "1" : nil))
    controller.sizingOptions = .preferredContentSize
    let window = NSWindow(contentViewController: controller)
    window.makeKeyAndOrderFront(nil)
    RunLoop.main.run(until: Date().addingTimeInterval(1))
    let view = window.contentView!
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(CommandLine.arguments[1])/\(name).png"))
    print(name, view.bounds.size)
    window.orderOut(nil)
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    render("empty", 0)
    render("one", 1) { $0.light = AlertLight(color: .red, text: "Notifications not allowed"); $0.syncError = "fetch failed (EHOSTUNREACH)" }
    render("some", 5)
    render("many", 40)
    render("edit", 5)
}
