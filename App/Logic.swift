import Foundation

struct Entry: Decodable, Identifiable, Equatable {
    let id: String
    let title: String
    let category: String
    let date: Double
    let mode: String
    let done: Bool
    let doneAt: Double

    var due: Date { Date(timeIntervalSince1970: date / 1000) }
    var repeats: Bool { mode == "repeat" }
    var hasTime: Bool { mode != "permanent" }
}

enum DaySection: String, CaseIterable {
    case overdue = "Überfällig", today = "Heute", later = "Später"

    static func of(_ e: Entry, now: Date, calendar: Calendar = .current) -> DaySection {
        if !e.hasTime { return .later }
        if e.due <= now { return .overdue }
        return calendar.isDate(e.due, inSameDayAs: now) ? .today : .later
    }
}

/// Ampel: Kann macOS wirklich an alles erinnern?
struct AlertLight: Equatable {
    enum Color { case green, yellow, red }
    let color: Color
    let text: String

    static func of(allowed: Bool, visible: Bool, persistent: Bool, sound: Bool, planned: Int, missing: Int) -> AlertLight {
        if !allowed { return AlertLight(color: .red, text: "Mitteilungen nicht erlaubt") }
        if !visible { return AlertLight(color: .red, text: "Mitteilungen werden nicht angezeigt") }
        if missing > 0 { return AlertLight(color: .red, text: "\(missing) Reminder nicht eingeplant") }
        if !sound { return AlertLight(color: .yellow, text: "Mitteilungen ohne Ton") }
        if !persistent { return AlertLight(color: .yellow, text: "Mitteilungen verschwinden von selbst") }
        return AlertLight(color: .green, text: "Mitteilungen aktiv, \(planned) eingeplant")
    }
}

/// Merkt sich, woran schon erinnert wurde (nur IDs und Zeiten, keine Inhalte).
struct Ringer {
    let since: Date
    private(set) var seen: Set<String>

    init(since: Date, seen: Set<String> = []) { (self.since, self.seen) = (since, seen) }

    static func key(_ e: Entry) -> String { "\(e.id)|\(Int(e.date))" }
    mutating func skip(_ e: Entry) { seen.insert(Ringer.key(e)) }

    /// Neu fällige Reminder, auch verpasste und verspätet synchronisierte.
    /// Was vor der Einrichtung fällig war, bleibt still.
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

enum Rope {
    /// Bis hierhin gilt eine Bewegung als Klick, und Zurückziehen bricht ab.
    static let deadZone = 28.0
    /// (Schrittweite in Minuten, Anzahl Schritte, Punkte pro Schritt)
    private static let gears: [(minutes: Int, steps: Int, points: Double)] = [
        (1, 15, 10), (5, 9, 13), (15, 12, 14), (30, 40, 14)
    ]

    /// Kurz gezogen minutengenau, weiter draußen immer gröber. Höchstens 24 Stunden.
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
        // Ab der ersten 5er-Stufe glatte Werte: 15, 20, 25 statt 16, 21, 26.
        return min(total > 15 ? total - 1 : total, 24 * 60)
    }

    static func label(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }
}

struct Pomodoro: Equatable {
    enum Phase: String { case focus = "Fokus", short = "Pause", long = "Lange Pause" }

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

    /// Nach dem Fokus läuft die Pause sofort los. Die nächste Fokusphase startet erst per Klick.
    /// Liefert true, wenn eine Phase zu Ende ging.
    mutating func tick(_ now: Date) -> Bool {
        guard let over = end, now >= over else { return false }
        if phase == .focus {
            finished += 1
            phase = finished % 4 == 0 ? .long : .short
            left = Pomodoro.length(phase)
            end = over.addingTimeInterval(left)
            _ = tick(now) // Mac war im Ruhezustand: Pause kann schon vorbei sein.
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
