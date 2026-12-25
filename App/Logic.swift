import Foundation

struct Entry: Decodable, Identifiable, Equatable {
    let id: String
    let title: String
    let category: String
    let date: Double
    let mode: String
    let done: Bool
    let doneAt: Double
    let note: Bool

    var due: Date { Date(timeIntervalSince1970: date / 1000) }
    var repeats: Bool { mode == "repeat" }
    var hasTime: Bool { mode != "permanent" && mode != "none" }
    /// The schedule of recurring reminders is managed in Notesnook.
    var canEditTime: Bool { mode == "once" || (note && mode == "none") }
    /// A recurring reminder has no end. A note can be completed anyway.
    var canComplete: Bool { note || !repeats }
}

struct Notebook: Decodable, Identifiable, Equatable {
    let id: String
    let title: String
}

enum DaySection: String, CaseIterable {
    case overdue = "Overdue", today = "Today", later = "Later", undated = "No date"

    static func of(_ e: Entry, now: Date, calendar: Calendar = .current) -> DaySection {
        if !e.hasTime { return .undated }
        if e.due <= now { return .overdue }
        return calendar.isDate(e.due, inSameDayAs: now) ? .today : .later
    }
}

/// Traffic light: can macOS really deliver every reminder?
struct AlertLight: Equatable {
    enum Color { case green, yellow, red }
    let color: Color
    let text: String

    static func of(allowed: Bool, visible: Bool, persistent: Bool, sound: Bool, planned: Int, missing: Int) -> AlertLight {
        if !allowed { return AlertLight(color: .red, text: "Notifications not allowed") }
        if !visible { return AlertLight(color: .red, text: "Notifications are hidden") }
        if missing > 0 { return AlertLight(color: .red, text: "\(missing) reminder(s) not scheduled") }
        if !sound { return AlertLight(color: .yellow, text: "Notifications have no sound") }
        if !persistent { return AlertLight(color: .yellow, text: "Notifications disappear on their own") }
        return AlertLight(color: .green, text: "Notifications on, \(planned) scheduled")
    }
}

/// Remembers what has already been announced (IDs and times only, no content).
struct Ringer {
    let since: Date
    private(set) var seen: Set<String>

    init(since: Date, seen: Set<String> = []) { (self.since, self.seen) = (since, seen) }

    static func key(_ e: Entry) -> String { "\(e.id)|\(Int(e.date))" }
    mutating func skip(_ e: Entry) { seen.insert(Ringer.key(e)) }

    /// Newly due reminders, including missed and late-synced ones.
    /// Anything due before setup stays silent.
    mutating func due(_ entries: [Entry], now: Date) -> [Entry] {
        let hits = entries.filter { !$0.done && $0.hasTime && $0.due <= now && $0.due > since && !seen.contains(Ringer.key($0)) }
        hits.forEach { skip($0) }
        return hits
    }

    mutating func prune(_ entries: [Entry]) {
        let ids = Set(entries.map(\.id))
        seen = seen.filter { ids.contains(String($0.prefix { $0 != "|" })) }
    }
}

enum Placement {
    /// Centered below the icon, hanging from the menu bar, moved inwards at the screen edges.
    static func origin(size: CGSize, anchorX: CGFloat, area: CGRect) -> CGPoint {
        let margin: CGFloat = 8
        let x = min(max(anchorX - size.width / 2, area.minX + margin), area.maxX - size.width - margin)
        let y = max(area.maxY - size.height - 4, area.minY + margin)
        return CGPoint(x: x.rounded(), y: y.rounded())
    }
}

enum Rope {
    /// Movement within this radius counts as a click; pulling back into it cancels.
    static let deadZone = 28.0
    /// (step size in minutes, number of steps, points per step)
    private static let gears: [(minutes: Int, steps: Int, points: Double)] = [
        (1, 15, 10), (5, 9, 13), (15, 12, 14), (30, 40, 14)
    ]

    /// Exact minutes for short pulls, coarser further out. 24 hours at most.
    static func minutes(distance: Double) -> Int {
        var rest = distance - deadZone
        guard rest >= 0 else { return 0 }
        var total = 1
        for gear in gears {
            let steps = min(gear.steps, Int(rest / gear.points))
            total += steps * gear.minutes
            if steps < gear.steps { break }
            rest -= Double(gear.steps) * gear.points
        }
        // Round values from the first 5-minute step on: 15, 20, 25 instead of 16, 21, 26.
        return min(total > 15 ? total - 1 : total, 24 * 60)
    }

    static func label(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }
}

struct Pomodoro: Equatable {
    enum Phase: String { case focus = "Focus", short = "Break", long = "Long break" }

    private(set) var phase = Phase.focus
    private(set) var finished = 0
    private(set) var end: Date?
    private(set) var left: TimeInterval = Pomodoro.length(.focus)

    var running: Bool { end != nil }
    var idle: Bool { end == nil && finished == 0 && phase == .focus && left == Pomodoro.length(.focus) }

    static func length(_ phase: Phase) -> TimeInterval {
        switch phase {
        case .focus: return 25 * 60
        case .short: return 5 * 60
        case .long: return 15 * 60
        }
    }

    func remaining(_ now: Date) -> TimeInterval { max(0, end.map { $0.timeIntervalSince(now) } ?? left) }

    mutating func start(_ now: Date) { if end == nil { end = now.addingTimeInterval(left) } }
    mutating func pause(_ now: Date) { left = remaining(now); end = nil }
    mutating func stop() { self = Pomodoro() }

    /// The break starts right after focus. The next focus phase waits for a click.
    /// Returns true when a phase has ended.
    mutating func tick(_ now: Date) -> Bool {
        guard let over = end, now >= over else { return false }
        if phase == .focus {
            finished += 1
            phase = finished % 4 == 0 ? .long : .short
            left = Pomodoro.length(phase)
            end = over.addingTimeInterval(left)
            _ = tick(now) // The Mac was asleep: the break may be over already.
        } else {
            phase = .focus
            left = Pomodoro.length(.focus)
            end = nil
        }
        return true
    }
}

func clockText(_ seconds: TimeInterval) -> String {
    let s = Int(seconds.rounded(.up))
    return String(format: "%02d:%02d", s / 60, s % 60)
}
