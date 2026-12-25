import SwiftUI

struct CategoryField: View {
    @Binding var text: String
    let known: [String]

    var body: some View {
        HStack(spacing: 2) {
            TextField("Category", text: $text)
            Menu("") { ForEach(known, id: \.self) { name in Button(name) { text = name } } }
                .menuStyle(.borderlessButton).frame(width: 18).disabled(known.isEmpty)
        }
    }
}

private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

@MainActor
struct ListView: View {
    @ObservedObject var model: Model
    @State private var title = ""
    @State private var category = ""
    @State private var date = ListView.nextHour()
    @State private var withTime = true
    @State var editing: String?
    @State private var draftTitle = ""
    @State private var draftCategory = ""
    @State private var draftHasTime = false
    @State private var draftTime = ListView.nextHour()
    @State private var filter = ""
    @State private var showDone = false
    @State private var listHeight: CGFloat = 60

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
            if !model.syncError.isEmpty { syncProblem }
            if let light = model.light { alertStatus(light) }
            footer
        }
        .padding(14)
        .frame(width: 360)
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Not signed in yet").bold()
            Text("Run this in Terminal, then connect here:").font(.caption)
            Text(#"bash ~/Library/Application\ Support/NotesnookReminder/install.sh"#).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Button("Connect") { model.connect() }
        }
    }

    private func problem(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).textSelection(.enabled)
    }

    private var form: some View {
        VStack(spacing: 6) {
            TextField("New reminder …", text: $title).onSubmit(add)
            HStack(spacing: 8) {
                Toggle("", isOn: $withTime).labelsHidden().toggleStyle(.checkbox).help("With or without a time")
                DatePicker("", selection: $date, displayedComponents: [.date, .hourAndMinute]).labelsHidden().fixedSize()
                    .disabled(!withTime)
                CategoryField(text: $category, known: model.categories).onSubmit(add)
                Button(action: add) { Image(systemName: "plus") }.disabled(cleanTitle.isEmpty).help("Add reminder")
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
            VStack(alignment: .leading, spacing: 8) {
                if shown.isEmpty {
                    Text(showDone ? "Nothing done yet" : "Nothing open").foregroundStyle(.secondary).padding(.vertical, 20)
                        .frame(maxWidth: .infinity)
                } else if showDone {
                    ForEach(shown.prefix(100)) { row($0) }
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
            .background(GeometryReader { Color.clear.preference(key: HeightKey.self, value: $0.size.height) })
        }
        .onPreferenceChange(HeightKey.self) { listHeight = $0 }
        .frame(height: min(max(listHeight, 24), 340)) // As tall as its content, then it scrolls.
    }

    @ViewBuilder
    private func row(_ e: Entry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if !e.canComplete {
                Image(systemName: "repeat").foregroundStyle(.secondary).help("Recurring, manage it in Notesnook")
            } else {
                Button { model.setDone(e, !e.done) } label: {
                    Image(systemName: e.done ? "checkmark.circle.fill" : "circle")
                }
                .buttonStyle(.plain).help(e.done ? "Restore" : "Mark as done")
            }
            Text(e.title).lineLimit(2).strikethrough(e.done)
                .onTapGesture { if !e.done { toggleEditor(e) } }.help(e.done ? "" : "Click to edit")
            Spacer(minLength: 8)
            if !e.category.isEmpty { Text(e.category).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            if e.done {
                time(e)
            } else {
                Button { toggleEditor(e) } label: { if when(e).isEmpty { Image(systemName: "clock") } else { time(e) } }
                    .buttonStyle(.plain).foregroundStyle(.secondary).fixedSize().help("Click to edit")
            }
        }
        if editing == e.id { editor(e) }
    }

    private func time(_ e: Entry) -> some View {
        Text(when(e)).font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
    }

    private func toggleEditor(_ e: Entry) {
        if editing == e.id { editing = nil; return }
        draftTitle = e.title
        draftCategory = e.category
        draftHasTime = e.hasTime
        draftTime = e.hasTime ? e.due : ListView.nextHour()
        editing = e.id
    }

    private func editor(_ e: Entry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Title", text: $draftTitle).onSubmit { save(e) }
            if e.canEditTime {
                HStack(spacing: 8) {
                    // A reminder without a note always needs a time.
                    if e.note { Toggle("", isOn: $draftHasTime).labelsHidden().toggleStyle(.checkbox).help("With or without a time") }
                    DatePicker("", selection: $draftTime, displayedComponents: [.date, .hourAndMinute]).labelsHidden().fixedSize()
                        .disabled(!draftHasTime)
                }
            }
            HStack(spacing: 8) {
                CategoryField(text: $draftCategory, known: model.categories).onSubmit { save(e) }
                Button("Cancel") { editing = nil }
                Button("Save") { save(e) }.disabled(!canSave(e))
            }
        }
        .textFieldStyle(.roundedBorder).controlSize(.small).padding(.leading, 22).padding(.bottom, 4)
    }

    private func timeChange(_ e: Entry) -> Model.TimeChange {
        if !e.canEditTime { return .keep }
        if !draftHasTime { return e.hasTime ? .remove : .keep }
        let minute = ListView.wholeMinute(draftTime)
        return e.hasTime && minute == ListView.wholeMinute(e.due) ? .keep : .set(minute)
    }

    private func canSave(_ e: Entry) -> Bool {
        if draftTitle.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        if case .set(let date) = timeChange(e) { return date > model.now }
        return true
    }

    private func save(_ e: Entry) {
        guard canSave(e) else { return }
        model.edit(e, title: draftTitle, category: draftCategory, time: timeChange(e))
        editing = nil
    }

    private var pomodoro: some View {
        HStack {
            Image(systemName: "timer")
            Text(model.pomodoro.phase.rawValue)
            Text(clockText(model.pomodoro.remaining(model.now))).monospacedDigit().bold()
            if model.pomodoro.finished > 0 { Text("\(model.pomodoro.finished) done").font(.caption).foregroundStyle(.secondary) }
            Spacer()
            Button(model.pomodoro.running ? "Pause" : "Start") { model.togglePomodoro() }
            if !model.pomodoro.idle { Button("Stop") { model.stopPomodoro() } }
        }
        .controlSize(.small)
    }

    private var syncProblem: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Circle().fill(Color.red).frame(width: 9, height: 9)
            Text("Sync failed: \(model.syncError)").font(.caption).lineLimit(4).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Retry") { model.sync() }.controlSize(.small).disabled(model.syncing)
        }
    }

    private func alertStatus(_ light: AlertLight) -> some View {
        HStack(spacing: 6) {
            Circle().fill(light.color == .green ? Color.green : light.color == .yellow ? Color.yellow : Color.red)
                .frame(width: 9, height: 9)
            Text(light.text).font(.caption)
            Spacer()
            if light.color != .green { Button("Settings") { model.openAlertSettings() }.controlSize(.small) }
        }
    }

    private var footer: some View {
        HStack {
            Picker("", selection: $filter) {
                Text("All").tag("")
                ForEach(model.categories, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden().fixedSize()
            Toggle("Done (\(model.done.count))", isOn: $showDone).toggleStyle(.button)
            Spacer()
            Button { model.sync() } label: {
                Image(systemName: model.syncing ? "arrow.triangle.2.circlepath"
                      : model.syncError.isEmpty ? "checkmark.icloud" : "exclamationmark.icloud")
                    .foregroundStyle(model.syncError.isEmpty ? Color.secondary : Color.orange)
            }
            .help(syncText)
            Menu {
                Picker("Notebook", selection: Binding(get: { model.notebook }, set: { model.choose(notebook: $0) })) {
                    Text("None, only reminders").tag("none")
                    Divider()
                    ForEach(model.notebooks) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.menu)
                Divider()
                Button("About NotesnookReminder") { model.showAbout() }
                Divider()
                Button("Quit") { model.quit() }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .controlSize(.small)
        .onChange(of: model.categories) { _, known in if !known.contains(filter) { filter = "" } }
    }

    private var syncText: String {
        if model.syncing { return "Syncing …" }
        if !model.syncError.isEmpty { return "Sync failed: \(model.syncError)" }
        return model.lastSynced.map { "Last sync: \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not synced yet"
    }

    private var cleanTitle: String { title.trimmingCharacters(in: .whitespaces) }

    private func add() {
        guard !cleanTitle.isEmpty else { return }
        guard !withTime || date > Date() else { model.notice = "That time is in the past."; return }
        model.notice = ""
        model.add(title: cleanTitle, date: withTime ? ListView.wholeMinute(date) : nil, category: category)
        title = ""
        date = ListView.nextHour()
    }

    private func when(_ e: Entry) -> String {
        if !e.hasTime { return e.mode == "permanent" ? "ongoing" : "" }
        let left = e.due.timeIntervalSince(model.now)
        if !e.done && left > 0 && left < 3600 { return "in \(Int((left / 60).rounded(.up))) min" }
        if Calendar.current.isDate(e.due, inSameDayAs: model.now) { return e.due.formatted(date: .omitted, time: .shortened) }
        return e.due.formatted(.dateTime.day().month(.abbreviated)) + ", " + e.due.formatted(date: .omitted, time: .shortened)
    }

    static func wholeMinute(_ date: Date) -> Date { Calendar.current.dateInterval(of: .minute, for: date)?.start ?? date }

    static func nextHour() -> Date {
        let later = Date().addingTimeInterval(3600)
        return Calendar.current.dateInterval(of: .hour, for: later)?.start ?? later
    }
}
