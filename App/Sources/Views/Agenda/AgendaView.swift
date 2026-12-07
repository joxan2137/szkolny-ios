//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import SwiftUI
import QuickLook
import SzkolnyEdziennik

struct AgendaView: View {
    @Environment(AppState.self) private var app
    @State private var showPast = false
    @State private var hiddenTypes: Set<Int64> = []
    @State private var showAdd = false

    private struct DayGroup: Identifiable {
        let date: SDate
        let events: [Event]
        var id: Int { date.value }
    }

    private var days: [DayGroup] {
        let today = SDate.today
        let from = showPast ? today.adding(days: -60) : today
        let events = app.data.events.filter { $0.date >= from && !$0.blacklisted && !hiddenTypes.contains($0.type) }
        let grouped = Dictionary(grouping: events, by: \.date)
        return grouped.keys.sorted().map { d in
            DayGroup(date: d, events: grouped[d]!.sorted { ($0.time?.value ?? 0, $0.id) < ($1.time?.value ?? 0, $1.id) })
        }
    }

    var body: some View {
        NavigationStack {
            let days = self.days
            List {
                if days.isEmpty {
                    ContentUnavailableView("Brak wydarzeń", systemImage: "calendar", description: Text("Nie ma żadnych nadchodzących sprawdzianów, zadań ani wydarzeń."))
                        .listRowBackground(Color.clear)
                }
                ForEach(days) { group in
                    Section(header: Text(group.date.formattedRelative.capitalizedFirst)) {
                        ForEach(group.events) { e in
                            NavigationLink { EventDetailView(eventId: e.id) } label: { EventRow(event: e) }
                                .swipeActions(edge: .leading) {
                                    Button {
                                        toggleDone(e)
                                    } label: {
                                        Label(e.isDone ? "Niewykonane" : "Wykonane", systemImage: e.isDone ? "xmark.circle" : "checkmark.circle")
                                    }
                                    .tint(.green)
                                }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .top) { SyncProgressBanner() }
            .navigationTitle("Terminarz")
            .toolbar {
                CommonToolbar(features: [.agenda, .homework])
                ToolbarItemGroup(placement: .topBarTrailing) {
                    filterMenu
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Dodaj wydarzenie")
                }
            }
            .refreshable { await app.refresh(features: [.agenda, .homework]) }
            .sheet(isPresented: $showAdd) {
                NavigationStack { EventEditView(event: nil) }
            }
            .onDisappear { app.markAllSeen(.event) }
        }
    }

    private var filterMenu: some View {
        Menu {
            Toggle("Pokaż minione", isOn: $showPast)
            Divider()
            ForEach(app.data.eventTypes.isEmpty ? EventType.defaults(profileId: 0) : app.data.eventTypes) { t in
                Button {
                    if hiddenTypes.contains(t.id) { hiddenTypes.remove(t.id) } else { hiddenTypes.insert(t.id) }
                } label: {
                    if hiddenTypes.contains(t.id) { Text(t.name) } else { Label(t.name, systemImage: "checkmark") }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
        }
    }

    private func toggleDone(_ e: Event) {
        app.updateData { d in
            if let i = d.events.firstIndex(where: { $0.id == e.id }) { d.events[i].isDone.toggle() }
        }
    }
}

struct EventRow: View {
    @Environment(AppState.self) private var app
    let event: Event

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(argb: app.eventColor(event)))
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(app.eventTypeName(event.type).capitalizedFirst)
                        .font(.caption.bold())
                        .foregroundStyle(Color(argb: app.eventColor(event)))
                    if let t = event.time { Text(t.stringHHmm).font(.caption).foregroundStyle(.secondary) }
                    if event.addedManually { Image(systemName: "person.fill").font(.caption2).foregroundStyle(.secondary) }
                    if event.hasAttachments { Image(systemName: "paperclip").font(.caption2).foregroundStyle(.secondary) }
                }
                Text(event.topic)
                    .font(.subheadline)
                    .strikethrough(event.isDone)
                    .lineLimit(3)
                if event.subjectId > 0 || app.data.subject(event.subjectId) != nil {
                    Text(app.subjectName(event.subjectId)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if event.isDone {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            } else if !app.data.isSeen(event.isHomework ? .homework : .event, event.id) {
                UnseenDot()
            }
        }
        .padding(.vertical, 2)
    }
}

struct EventDetailView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let eventId: Int64
    @State private var loadingBody = false
    @State private var showEdit = false
    @State private var previewURL: URL?
    @State private var downloading: Int64?

    private var event: Event? { app.data.events.first { $0.id == eventId } }

    var body: some View {
        Group {
            if let event {
                content(event)
            } else {
                ContentUnavailableView("Wydarzenie zostało usunięte", systemImage: "calendar.badge.minus")
            }
        }
        .navigationTitle(event.map { app.eventTypeName($0.type).capitalizedFirst } ?? "Wydarzenie")
        .navigationBarTitleDisplayMode(.inline)
        .quickLookPreview($previewURL)
        .sheet(isPresented: $showEdit) {
            NavigationStack { EventEditView(event: event) }
        }
    }

    private func content(_ e: Event) -> some View {
        List {
            Section {
                Text(e.topic).font(.title3.weight(.semibold)).textSelection(.enabled)
                if let text = e.homeworkBody?.notBlankOrNil, text != e.topic {
                    Text(text).textSelection(.enabled)
                } else if loadingBody {
                    HStack { ProgressView(); Text("Pobieranie treści…").foregroundStyle(.secondary) }
                }
            }
            Section {
                LabeledContent("Data", value: "\(e.date.weekDayName), \(e.date.formattedLong)")
                if let t = e.time { LabeledContent("Godzina", value: t.stringHHmm) }
                LabeledContent("Rodzaj", value: app.eventTypeName(e.type))
                if app.data.subject(e.subjectId) != nil { LabeledContent("Przedmiot", value: app.subjectName(e.subjectId)) }
                if let t = app.teacherName(e.teacherId) { LabeledContent("Nauczyciel", value: t) }
                if let team = app.data.team(e.teamId) { LabeledContent("Grupa", value: team.name) }
                LabeledContent("Dodano", value: Fmt.dateTime(millis: e.addedDate))
                if e.addedManually { LabeledContent("Źródło", value: "dodane przez Ciebie") }
            }
            if let ids = e.attachmentIds, let names = e.attachmentNames, !ids.isEmpty {
                Section(header: Text("Załączniki")) {
                    ForEach(Array(zip(ids, names)), id: \.0) { id, name in
                        Button {
                            Task { await download(e, id, name) }
                        } label: {
                            HStack {
                                Label(name, systemImage: "doc")
                                Spacer()
                                if downloading == id { ProgressView() }
                            }
                        }
                    }
                }
            }
            Section {
                Toggle("Wykonane", isOn: Binding(get: { e.isDone }, set: { v in
                    app.updateData { d in if let i = d.events.firstIndex(where: { $0.id == e.id }) { d.events[i].isDone = v } }
                }))
                if e.addedManually {
                    Button("Edytuj") { showEdit = true }
                    Button("Usuń", role: .destructive) {
                        app.updateData { $0.removeEvent(id: e.id) }
                        dismiss()
                    }
                } else {
                    Button("Ukryj to wydarzenie", role: .destructive) {
                        app.updateData { d in if let i = d.events.firstIndex(where: { $0.id == e.id }) { d.events[i].blacklisted = true } }
                        dismiss()
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .task {
            app.markSeen(e.isHomework ? .homework : .event, e.id)
            if !e.addedManually && (!e.isDownloaded || (e.isHomework && e.homeworkBody == nil)) {
                loadingBody = true
                _ = await app.perform { m, pid in try await m.getEvent(profileId: pid, event: e) }
                loadingBody = false
            }
        }
    }

    private func download(_ e: Event, _ id: Int64, _ name: String) async {
        downloading = id
        defer { downloading = nil }
        if let url = await app.perform({ m, pid in
            try await m.getAttachment(profileId: pid, owner: .event(e), attachmentId: id, attachmentName: name)
        }) {
            previewURL = url
        }
    }
}

/// Dodawanie / edycja własnego wydarzenia.
struct EventEditView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let event: Event?

    @State private var topic = ""
    @State private var date = Date()
    @State private var hasTime = false
    @State private var time = Date()
    @State private var type: Int64 = Event.typeDefault
    @State private var subjectId: Int64 = -1

    var body: some View {
        Form {
            Section {
                TextField("Temat", text: $topic, axis: .vertical)
                    .lineLimit(2...6)
            }
            Section {
                Picker("Rodzaj", selection: $type) {
                    ForEach(app.data.eventTypes.isEmpty ? EventType.defaults(profileId: 0) : app.data.eventTypes) { t in
                        Text(t.name.capitalizedFirst).tag(t.id)
                    }
                }
                Picker("Przedmiot", selection: $subjectId) {
                    Text("Brak").tag(Int64(-1))
                    ForEach(app.data.subjects) { s in Text(s.longName).tag(s.id) }
                }
                DatePicker("Data", selection: $date, displayedComponents: .date)
                Toggle("Konkretna godzina", isOn: $hasTime)
                if hasTime {
                    DatePicker("Godzina", selection: $time, displayedComponents: .hourAndMinute)
                }
            }
        }
        .navigationTitle(event == nil ? "Nowe wydarzenie" : "Edycja wydarzenia")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Zapisz") { save() }.disabled(topic.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            guard let e = event else { return }
            topic = e.topic
            date = e.date.foundationDate
            type = e.type
            subjectId = e.subjectId
            if let t = e.time {
                hasTime = true
                time = e.date.foundationDate.addingTimeInterval(TimeInterval(t.secondsOfDay))
            }
        }
    }

    private func save() {
        let sdate = SDate(date: date)
        var e = event ?? Event(profileId: app.data.profileId, id: currentTimeMillis(), date: sdate, time: nil, topic: "",
                               color: nil, type: type, teacherId: -1, subjectId: -1, teamId: -1)
        e.topic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        e.date = sdate
        e.time = hasTime ? STime(date: time) : nil
        e.type = type
        e.subjectId = subjectId
        e.addedManually = true
        if e.isHomework { e.homeworkBody = e.topic }
        app.updateData { $0.upsertEvent(e) }
        dismiss()
    }
}

/// Lista zadań domowych.
struct HomeworkView: View {
    @Environment(AppState.self) private var app
    @State private var segment = 0

    var body: some View {
        let today = SDate.today
        let all = app.data.events.filter { $0.isHomework && !$0.blacklisted }
        let upcoming = all.filter { $0.date >= today }.sorted { $0.date < $1.date }
        let past = all.filter { $0.date < today }.sorted { $0.date > $1.date }
        let list = segment == 0 ? upcoming : past
        List {
            Picker("", selection: $segment) {
                Text("Aktualne").tag(0)
                Text("Minione").tag(1)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if list.isEmpty {
                ContentUnavailableView("Brak zadań domowych", systemImage: "book.closed").listRowBackground(Color.clear)
            }
            ForEach(list) { e in
                NavigationLink { EventDetailView(eventId: e.id) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.date.formattedRelative.capitalizedFirst).font(.caption).foregroundStyle(.secondary)
                        EventRow(event: e)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Zadania domowe")
        .refreshable { await app.refresh(features: [.homework]) }
        .onDisappear { app.markAllSeen(.homework) }
    }
}
