import AppKit
import ServiceManagement
import UserNotifications

@MainActor
final class Model: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    enum Status: Equatable { case starting, login, ready, failed(String) }
    private struct Message: Decodable {
        let type: String
        var message: String?
        var reminders: [Entry]?
        var syncing: Bool?
        var syncError: String?
        var lastSynced: Double?
        var notebooks: [Notebook]?
        var notebook: String?
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var notebooks: [Notebook] = []
    @Published private(set) var notebook = "none"
    @Published private(set) var status = Status.starting
    @Published private(set) var syncing = false
    @Published private(set) var syncError = ""
    @Published private(set) var lastSynced: Date?
    @Published var notice = ""
    @Published private(set) var pomodoro = Pomodoro()
    @Published private(set) var now = Date()

    @Published private(set) var light: AlertLight?

    var onOpen: (() -> Void)?
    private let helper = Helper()
    private var pending: [[String: Any]] = []
    private var ringer: Ringer
    private let center = UNUserNotificationCenter.current()

    override init() {
        let store = UserDefaults.standard
        let since = store.object(forKey: "since") as? Date ?? Date()
        store.set(since, forKey: "since")
        ringer = Ringer(since: since, seen: Set(store.stringArray(forKey: "seen") ?? []))
        super.init()
    }

    var active: [Entry] { entries.filter { !$0.done } }
    var done: [Entry] { entries.filter { $0.done }.sorted { $0.doneAt > $1.doneAt } }
    var categories: [String] { Set(entries.map(\.category)).subtracting([""]).sorted() }
    /// Recurring reminders do not count because they cannot be marked as done.
    var dueCount: Int { active.filter { $0.canComplete && [.overdue, .today].contains(DaySection.of($0, now: now)) }.count }

    func launch() {
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in
            DispatchQueue.main.async { [weak self] in self?.checkAlerts() }
        }
        let done = UNNotificationAction(identifier: "done", title: "Done")
        let later = UNNotificationAction(identifier: "later", title: "In 10 min")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "once", actions: [done, later], intentIdentifiers: []),
            UNNotificationCategory(identifier: "series", actions: [later], intentIdentifiers: [])
        ])
        startAtLogin()
        helper.onLine = { [weak self] in self?.receive($0) }
        helper.onExit = { [weak self] in self?.helperEnded() }
        connect()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(timer, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sync() }
            }
    }

    /// Register only once, so turning it off in System Settings is respected.
    private func startAtLogin() {
        guard !UserDefaults.standard.bool(forKey: "loginItem") else { return }
        if (try? SMAppService.mainApp.register()) != nil { UserDefaults.standard.set(true, forKey: "loginItem") }
    }

    func connect() {
        status = .starting
        do { try helper.start(notebook: UserDefaults.standard.string(forKey: "notebook") ?? "") } catch { status = .failed(error.localizedDescription) }
    }

    func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    func quit() { helper.stop(); NSApp.terminate(nil) }

    // MARK: Reminders

    func add(title: String, date: Date?, category: String, timer: Bool = false) {
        var command: [String: Any] = ["cmd": "add", "title": title, "category": category, "timer": timer]
        if let date = date { command["date"] = date.timeIntervalSince1970 * 1000 }
        send(command)
    }
    enum TimeChange { case keep, remove, set(Date) }

    func edit(_ entry: Entry, title: String, category: String, time: TimeChange) {
        var command: [String: Any] = ["cmd": "edit", "id": entry.id, "title": title, "category": category]
        switch time {
        case .keep: break
        case .remove: command["date"] = NSNull()
        case .set(let date): command["date"] = date.timeIntervalSince1970 * 1000
        }
        send(command)
    }
    func setDone(_ entry: Entry, _ value: Bool) {
        if !value { ringer.skip(entry); saveSeen() }
        send(["cmd": "done", "id": entry.id, "done": value])
    }
    /// Only the ID is stored on this Mac, not the title.
    func choose(notebook id: String) {
        UserDefaults.standard.set(id, forKey: "notebook")
        send(["cmd": "notebook", "id": id])
    }
    /// Starts with a new connection, because the old one may be dead after sleep.
    func sync() { if status == .ready { send(["cmd": "sync", "fresh": true]) } }

    /// If the helper is not ready yet, the command waits instead of getting lost.
    private func send(_ command: [String: Any]) {
        if status != .ready || !helper.send(command) { pending.append(command) }
    }

    private func receive(_ line: Data) {
        guard let m = try? JSONDecoder().decode(Message.self, from: line) else { return }
        switch m.type {
        case "state":
            entries = m.reminders ?? []
            ringer.prune(entries)
            notebooks = m.notebooks ?? []
            notebook = m.notebook ?? "none"
            syncing = m.syncing ?? false
            syncError = m.syncError ?? ""
            lastSynced = (m.lastSynced ?? 0) > 0 ? Date(timeIntervalSince1970: m.lastSynced! / 1000) : nil
            status = .ready
            let waiting = pending
            pending = []
            waiting.forEach(send)
            scheduleReminders()
            ringMissed()
            // macOS registers new notifications with a delay, so count them a moment later.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                MainActor.assumeIsolated { self?.checkAlerts() }
            }
        case "login": status = .login
        case "fatal": status = .failed(m.message ?? "Unknown error")
        case "error": notice = m.message ?? ""
        default: break
        }
    }

    private func helperEnded() {
        switch status {
        case .login: return // Restart only on click, otherwise the app would block signing in from Terminal.
        case .failed: break
        default: status = .failed("The sync helper has stopped.")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            MainActor.assumeIsolated { if case .failed = self?.status { self?.connect() } }
        }
    }

    // MARK: Notifications

    /// For everything that could not be scheduled ahead: synced late or the Mac was off.
    private func ringMissed() {
        for entry in ringer.due(entries, now: Date()) { Model.notify(center, entry: entry, at: Date()) }
        saveSeen()
    }

    /// Asks macOS for permission, style and sound, and checks that every reminder is scheduled.
    func checkAlerts() {
        let wanted = Set(planned.filter { $0.due > Date().addingTimeInterval(5) }.map(Model.requestID))
        center.getNotificationSettings { [center] settings in
            let allowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            let style = settings.alertStyle
            let sound = settings.soundSetting == .enabled
            center.getPendingNotificationRequests { requests in
                let missing = wanted.subtracting(requests.map(\.identifier)).count
                let light = AlertLight.of(allowed: allowed, visible: style != .none, persistent: style == .alert,
                                          sound: sound, planned: wanted.count, missing: missing)
                DispatchQueue.main.async { [weak self] in if self?.light != light { self?.light = light } }
            }
        }
    }

    func openAlertSettings() {
        // Not asked yet: show the system prompt. Otherwise only System Settings can change it.
        center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
            DispatchQueue.main.async { [weak self] in
                self?.checkAlerts()
                let page = "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=no.timoamling.notesnookreminder"
                if !allowed || self?.light?.color == .yellow, let url = URL(string: page) { NSWorkspace.shared.open(url) }
            }
        }
    }

    private var planned: [Entry] {
        Array(active.filter { $0.hasTime && $0.due > Date() }.prefix(50)) // macOS allows 64 scheduled notifications.
    }

    private func saveSeen() { UserDefaults.standard.set(Array(ringer.seen), forKey: "seen") }

    private func scheduleReminders() {
        let upcoming = planned
        upcoming.forEach { ringer.skip($0) }
        let wanted = Dictionary(upcoming.map { (Model.requestID($0), $0) }, uniquingKeysWith: { a, _ in a })
        // Keep those due right now, otherwise a sync could remove them just before they fire.
        let valid = Set(active.map(Model.requestID))
        center.getPendingNotificationRequests { [center] requests in
            let known = Set(requests.map(\.identifier).filter { $0.hasPrefix("r|") })
            center.removePendingNotificationRequests(withIdentifiers: Array(known.subtracting(valid)))
            for (id, entry) in wanted where !known.contains(id) {
                Model.notify(center, entry: entry, at: entry.due)
            }
        }
    }

    private nonisolated static func requestID(_ e: Entry) -> String { "r|\(e.id)|\(Int(e.date))|\(e.title)|\(e.category)" }

    private nonisolated static func notify(_ center: UNUserNotificationCenter, entry: Entry, at date: Date) {
        notify(center, id: requestID(entry), title: entry.title, body: entry.category, at: date,
               actions: entry.canComplete ? "once" : "series", reminder: entry.id)
    }

    private nonisolated static func notify(_ center: UNUserNotificationCenter, id: String, title: String, body: String, at date: Date,
                                           actions: String = "", reminder: String = "") {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = actions
        content.userInfo = ["id": reminder]
        // Scheduled by clock time, not duration, so sleep does not shift it. Overdue ones go out at once.
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let trigger = date.timeIntervalSinceNow > 2 ? UNCalendarNotificationTrigger(dateMatching: parts, repeats: false) : nil
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler handler: @escaping (UNNotificationPresentationOptions) -> Void) {
        handler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler handler: @escaping () -> Void) {
        let id = response.notification.request.content.userInfo["id"] as? String ?? ""
        let action = response.actionIdentifier
        DispatchQueue.main.async { [weak self] in self?.answer(action, id: id) }
        handler()
    }

    private func answer(_ action: String, id: String) {
        switch action {
        case "done": send(["cmd": "done", "id": id, "done": true])
        case "later": send(["cmd": "snooze", "id": id, "until": (Date().addingTimeInterval(600).timeIntervalSince1970 * 1000).rounded()])
        case UNNotificationDefaultActionIdentifier: onOpen?()
        default: break
        }
    }

    // MARK: Pomodoro

    func togglePomodoro() {
        if pomodoro.running { pomodoro.pause(Date()) } else { pomodoro.start(Date()) }
        schedulePomodoro()
    }
    func stopPomodoro() { pomodoro.stop(); schedulePomodoro() }

    private func tick() {
        now = Date()
        if pomodoro.tick(now) { schedulePomodoro() }
    }

    /// Scheduled ahead so the notification arrives even if macOS throttles the app.
    private func schedulePomodoro() {
        guard let end = pomodoro.end else {
            return center.removePendingNotificationRequests(withIdentifiers: ["pomodoro"])
        }
        let focus = pomodoro.phase == .focus
        Model.notify(center, id: "pomodoro", title: focus ? "Focus finished" : "Break finished",
                     body: focus ? "Time for a break." : "Ready for the next round?", at: end)
    }
}
