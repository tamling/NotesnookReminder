import SwiftUI

struct CategoryField: View {
    @Binding var text: String
    let known: [String]

    var body: some View {
        HStack(spacing: 2) {
            TextField("Kategorie", text: $text)
            Menu("") { ForEach(known, id: \.self) { name in Button(name) { text = name } } }
                .menuStyle(.borderlessButton).frame(width: 18).disabled(known.isEmpty)
        }
    }
}

@MainActor
struct ListView: View {
    @ObservedObject var model: Model
    @State private var title = ""
    @State private var category = ""
    @State private var date = ListView.nextHour()
    @State private var filter = ""
    @State private var showDone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch model.status {
            case .login: login
            case .failed(let text): problem(text)
            default: EmptyView()
            }
            form
            Divider()
            list
            Divider()
            pomodoro
            Divider()
            if let light = model.light { alertStatus(light) }
            footer
        }
        .padding(14)
        .frame(width: 360)
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Noch nicht angemeldet").bold()
            Text("Im Terminal ausführen, danach hier verbinden:").font(.caption)
            Text("bash ~/NotesnookReminder/login.sh").font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Button("Verbinden") { model.connect() }
        }
    }

    private func problem(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).textSelection(.enabled)
    }

    private var form: some View {
        VStack(spacing: 6) {
            TextField("Neuer Reminder …", text: $title).onSubmit(add)
            HStack {
                DatePicker("", selection: $date, displayedComponents: [.date, .hourAndMinute]).labelsHidden()
                CategoryField(text: $category, known: model.categories).onSubmit(add)
                Button(action: add) { Image(systemName: "plus") }.disabled(cleanTitle.isEmpty).help("Reminder anlegen")
            }
            if !model.notice.isEmpty {
                Text(model.notice).font(.caption).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    private var list: some View {
        let shown = (showDone ? model.done : model.active).filter { filter.isEmpty || $0.category == filter }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if shown.isEmpty {
                    Text(showDone ? "Noch nichts erledigt" : "Nichts offen").foregroundStyle(.secondary).padding(.vertical, 20)
                        .frame(maxWidth: .infinity)
                } else if showDone {
                    ForEach(shown) { row($0) }
                } else {
                    ForEach(DaySection.allCases, id: \.self) { section in
                        let part = shown.filter { DaySection.of($0, now: model.now) == section }
                        if !part.isEmpty {
                            Text(section.rawValue).font(.caption).bold()
                                .foregroundStyle(section == .overdue ? Color.red : Color.secondary)
                            ForEach(part) { row($0) }
                        }
                    }
                }
            }
        }
        .frame(height: 260)
    }

    private func row(_ e: Entry) -> some View {
        HStack {
            if e.repeats {
                Image(systemName: "repeat").foregroundStyle(.secondary).help("Wiederkehrend, in Notesnook verwalten")
            } else {
                Button { model.setDone(e, !e.done) } label: {
                    Image(systemName: e.done ? "checkmark.circle.fill" : "circle")
                }
                .buttonStyle(.plain).help(e.done ? "Zurückholen" : "Abhaken")
            }
            Text(e.title).lineLimit(2).strikethrough(e.done)
            Spacer()
            if !e.category.isEmpty { Text(e.category).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Text(when(e)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private var pomodoro: some View {
        HStack {
            Image(systemName: "timer")
            Text(model.pomodoro.phase.rawValue)
            Text(clockText(model.pomodoro.remaining(model.now))).monospacedDigit().bold()
            if model.pomodoro.finished > 0 { Text("\(model.pomodoro.finished) geschafft").font(.caption).foregroundStyle(.secondary) }
            Spacer()
            Button(model.pomodoro.running ? "Anhalten" : "Start") { model.togglePomodoro() }
            if !model.pomodoro.idle { Button("Beenden") { model.stopPomodoro() } }
        }
        .controlSize(.small)
    }

    private func alertStatus(_ light: AlertLight) -> some View {
        HStack(spacing: 6) {
            Circle().fill(light.color == .green ? Color.green : light.color == .yellow ? Color.yellow : Color.red)
                .frame(width: 9, height: 9)
            Text(light.text).font(.caption)
            Spacer()
            if light.color != .green { Button("Einstellungen") { model.openAlertSettings() }.controlSize(.small) }
        }
    }

    private var footer: some View {
        HStack {
            Picker("", selection: $filter) {
                Text("Alle").tag("")
                ForEach(model.categories, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden().frame(width: 110)
            Toggle("Erledigt (\(model.done.count))", isOn: $showDone).toggleStyle(.button)
            Spacer()
            Button { model.sync() } label: {
                Image(systemName: model.syncing ? "arrow.triangle.2.circlepath"
                      : model.syncError.isEmpty ? "checkmark.icloud" : "exclamationmark.icloud")
                    .foregroundStyle(model.syncError.isEmpty ? Color.secondary : Color.orange)
            }
            .help(syncText)
            Menu {
                Button("Über NotesnookReminder") { model.showAbout() }
                Divider()
                Button("Beenden") { model.quit() }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .controlSize(.small)
        .onChange(of: model.categories) { _, known in if !known.contains(filter) { filter = "" } }
    }

    private var syncText: String {
        if model.syncing { return "Synchronisiert …" }
        if !model.syncError.isEmpty { return "Sync fehlgeschlagen: \(model.syncError)" }
        return model.lastSynced.map { "Zuletzt: \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Noch nicht synchronisiert"
    }

    private var cleanTitle: String { title.trimmingCharacters(in: .whitespaces) }

    private func add() {
        guard !cleanTitle.isEmpty else { return }
        guard date > Date() else { model.notice = "Die Zeit liegt in der Vergangenheit."; return }
        model.notice = ""
        let exact = Calendar.current.dateInterval(of: .minute, for: date)?.start ?? date
        model.add(title: cleanTitle, date: exact, category: category)
        title = ""
        date = ListView.nextHour()
    }

    private func when(_ e: Entry) -> String {
        if !e.hasTime { return "laufend" }
        let left = e.due.timeIntervalSince(model.now)
        if !e.done && left > 0 && left < 3600 { return "in \(Int((left / 60).rounded(.up))) min" }
        if Calendar.current.isDate(e.due, inSameDayAs: model.now) { return e.due.formatted(date: .omitted, time: .shortened) }
        return e.due.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }

    static func nextHour() -> Date {
        let later = Date().addingTimeInterval(3600)
        return Calendar.current.dateInterval(of: .hour, for: later)?.start ?? later
    }
}
