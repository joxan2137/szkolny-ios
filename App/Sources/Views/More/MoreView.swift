//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import SwiftUI
import Charts
import SzkolnyEdziennik

/// Ekrany dostępne z zakładki „Więcej”.
enum MoreDestination: Hashable {
    case homework, messages, behaviour, attendance, announcements, teachers, notes, settings, about
}

struct MoreView: View {
    @Environment(AppState.self) private var app
    @Binding var destination: MoreDestination?
    @State private var path: [MoreDestination] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let p = app.profile {
                    Section {
                        HStack(spacing: 12) {
                            InitialsAvatar(name: p.name, size: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.headline)
                                Text(p.subname ?? p.loginStoreType.displayName).font(.subheadline).foregroundStyle(.secondary)
                                if p.lastFullSync > 0 {
                                    Text("Synchronizacja: \(Fmt.dateTime(millis: p.lastFullSync))").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section {
                    if app.supports(.homework) {
                        row(.homework, "Zadania domowe", "book.closed", .brown, badge: app.data.unseenCount(.homework))
                    }
                    if app.supports(.messagesInbox) {
                        row(.messages, "Wiadomości", "envelope", .blue, badge: app.data.unseenCount(.message))
                    }
                    if app.supports(.behaviour) {
                        row(.behaviour, "Zachowanie", "hand.thumbsup", .orange, badge: app.data.unseenCount(.notice))
                    }
                    if app.supports(.attendance) {
                        row(.attendance, "Frekwencja", "person.crop.circle.badge.checkmark", .green, badge: app.data.unseenCount(.attendance))
                    }
                    if app.supports(.announcements) {
                        row(.announcements, "Ogłoszenia", "megaphone", .purple, badge: app.data.unseenCount(.announcement))
                    }
                    row(.teachers, "Nauczyciele", "person.2", .teal, badge: 0)
                    row(.notes, "Notatki", "note.text", .yellow, badge: 0)
                }
                Section {
                    row(.settings, "Ustawienia", "gearshape", .gray, badge: 0)
                    row(.about, "O aplikacji", "info.circle", .gray, badge: 0)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Więcej")
            .toolbar { CommonToolbar() }
            .navigationDestination(for: MoreDestination.self) { d in
                switch d {
                case .homework: HomeworkView()
                case .messages: MessagesView()
                case .behaviour: BehaviourView()
                case .attendance: AttendanceView()
                case .announcements: AnnouncementsView()
                case .teachers: TeachersView()
                case .notes: NotesView()
                case .settings: SettingsView()
                case .about: AboutView()
                }
            }
        }
        .onChange(of: destination) { _, d in
            guard let d else { return }
            path = [d]
            destination = nil
        }
        .onAppear {
            if let d = destination {
                path = [d]
                destination = nil
            }
        }
    }

    private func row(_ d: MoreDestination, _ title: String, _ image: String, _ color: Color, badge: Int) -> some View {
        NavigationLink(value: d) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: image)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 29, height: 29)
                    .background(color, in: .rect(cornerRadius: 7))
            }
        }
        .badge(badge)
    }
}

// MARK: - Zachowanie

struct BehaviourView: View {
    @Environment(AppState.self) private var app
    @State private var semester = 0

    var body: some View {
        let all = app.data.notices.sorted { $0.addedDate > $1.addedDate }
        let list = semester == 0 ? all : all.filter { $0.semester == semester }
        let points = list.compactMap(\.points)
        List {
            Picker("Semestr", selection: $semester) {
                Text("Cały rok").tag(0)
                Text("Semestr 1").tag(1)
                Text("Semestr 2").tag(2)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            Section {
                HStack {
                    stat("Pozytywne", list.filter { $0.type == Notice.typePositive }.count, .green)
                    stat("Neutralne", list.filter { $0.type == Notice.typeNeutral }.count, .gray)
                    stat("Negatywne", list.filter { $0.type == Notice.typeNegative }.count, .red)
                    if !points.isEmpty {
                        stat("Punkty", Int(points.reduce(0, +)), .blue)
                    }
                }
            }
            if list.isEmpty {
                ContentUnavailableView("Brak uwag", systemImage: "hand.thumbsup").listRowBackground(Color.clear)
            }
            ForEach(list) { n in
                NoticeRow(notice: n)
                    .onAppear { app.markSeen(.notice, n.id) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Zachowanie")
        .refreshable { await app.refresh(features: [.behaviour]) }
        .onAppear { semester = app.profile?.currentSemester ?? 0 }
    }

    private func stat(_ title: String, _ value: Int, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.title2.bold()).foregroundStyle(color)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct NoticeRow: View {
    @Environment(AppState.self) private var app
    let notice: Notice

    private var color: Color {
        switch notice.type {
        case Notice.typePositive: return .green
        case Notice.typeNegative: return .red
        default: return .gray
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: notice.type == Notice.typePositive ? "plus.circle.fill" : notice.type == Notice.typeNegative ? "minus.circle.fill" : "circle.fill")
                .foregroundStyle(color)
                .font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text(notice.text).font(.subheadline).textSelection(.enabled)
                HStack(spacing: 6) {
                    if let c = notice.category?.notBlankOrNil { Text(c).bold() }
                    if let p = notice.points {
                        Text(p > 0 ? "+\(GradesManager.format(p)) pkt" : "\(GradesManager.format(p)) pkt")
                    }
                }
                .font(.caption)
                .foregroundStyle(color)
                HStack {
                    if let t = app.teacherName(notice.teacherId) { Text(t) }
                    Spacer()
                    Text(Fmt.dateTime(millis: notice.addedDate))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if !app.data.isSeen(.notice, notice.id) { UnseenDot() }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Frekwencja

struct AttendanceView: View {
    @Environment(AppState.self) private var app
    @State private var mode = 0
    @State private var hidePresent = true

    var body: some View {
        let all = app.data.attendances.sorted { ($0.date, $0.lessonNumber ?? 0) > ($1.date, $1.lessonNumber ?? 0) }
        let stats = AttendanceStats(all)
        let visible = hidePresent ? all.filter { $0.baseType != Attendance.typePresent } : all
        List {
            Section {
                HStack(spacing: 20) {
                    Gauge(value: Double(stats.presencePercent ?? 0), in: 0...100) {
                        Text("Obecność")
                    } currentValueLabel: {
                        Text(stats.presencePercent.map { String(format: "%.0f", $0) } ?? "–")
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .tint(color(for: stats.presencePercent))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stats.presencePercent.map { String(format: "%.2f%%", $0) } ?? "–")
                            .font(.system(.title, design: .rounded).bold())
                            .foregroundStyle(color(for: stats.presencePercent))
                        Text("obecności, \(stats.total) wpisów").foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                if !stats.counts.isEmpty {
                    AttendanceChart(stats: stats)
                        .padding(.vertical, 8)
                }
            }

            Picker("Widok", selection: $mode) {
                Text("Lista").tag(0)
                Text("Miesiące").tag(1)
                Text("Przedmioty").tag(2)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            if visible.isEmpty {
                ContentUnavailableView("Brak wpisów frekwencji", systemImage: "person.crop.circle.badge.checkmark")
                    .listRowBackground(Color.clear)
            }

            switch mode {
            case 1:
                let byMonth = Dictionary(grouping: visible) { $0.date.year * 100 + $0.date.month }
                ForEach(byMonth.keys.sorted(by: >), id: \.self) { key in
                    let items = byMonth[key] ?? []
                    Section(header: Text("\(SDate.monthNamesNominative[key % 100 - 1].capitalizedFirst) \(key / 100)")) {
                        summaryRow(AttendanceStats(app.data.attendances.filter { $0.date.year * 100 + $0.date.month == key }))
                        ForEach(items) { AttendanceRow(attendance: $0) }
                    }
                }
            case 2:
                let bySubject = Dictionary(grouping: visible) { $0.subjectId }
                ForEach(bySubject.keys.sorted { app.subjectName($0) < app.subjectName($1) }, id: \.self) { sid in
                    Section(header: Text(app.subjectName(sid))) {
                        summaryRow(AttendanceStats(app.data.attendances.filter { $0.subjectId == sid }))
                        ForEach(bySubject[sid] ?? []) { AttendanceRow(attendance: $0) }
                    }
                }
            default:
                ForEach(visible) { AttendanceRow(attendance: $0) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Frekwencja")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle("Ukryj obecności", isOn: $hidePresent)
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
            }
        }
        .refreshable { await app.refresh(features: [.attendance]) }
        .onDisappear { app.markAllSeen(.attendance) }
    }

    private func summaryRow(_ s: AttendanceStats) -> some View {
        HStack {
            Text("Obecność").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(s.presencePercent.map { String(format: "%.2f%%", $0) } ?? "–")
                .font(.caption.bold())
                .foregroundStyle(color(for: s.presencePercent))
        }
    }

    private func color(for p: Float?) -> Color {
        guard let p else { return .secondary }
        if p >= 90 { return .green }
        if p >= 50 { return .orange }
        return .red
    }
}

/// Udział typów obecności (Swift Charts).
struct AttendanceChart: View {
    let stats: AttendanceStats

    var body: some View {
        let types = stats.counts.keys.sorted()
        Chart(types, id: \.self) { base in
            SectorMark(angle: .value("Liczba", stats.counts[base] ?? 0), innerRadius: .ratio(0.6), angularInset: 1.5)
                .cornerRadius(3)
                .foregroundStyle(by: .value("Typ", AttendanceStats.typeName(base).capitalizedFirst))
        }
        .chartForegroundStyleScale(domain: types.map { AttendanceStats.typeName($0).capitalizedFirst },
                                   range: types.map { Color(argb: AttendanceStats.defaultColor($0)) })
        .chartLegend(position: .trailing, alignment: .center, spacing: 16)
        .frame(height: 160)
        .accessibilityLabel("Wykres frekwencji")
    }
}

struct AttendanceRow: View {
    @Environment(AppState.self) private var app
    let attendance: Attendance

    var body: some View {
        let color = attendance.typeColor ?? AttendanceStats.defaultColor(attendance.baseType)
        HStack(spacing: 12) {
            Text(attendance.typeSymbol.isEmpty ? attendance.typeShort : attendance.typeSymbol)
                .font(.system(.subheadline, design: .rounded).bold())
                .foregroundStyle(Color.textOn(argb: color))
                .frame(minWidth: 34, minHeight: 34)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(argb: color)))
            VStack(alignment: .leading, spacing: 2) {
                Text(attendance.typeName.capitalizedFirst).font(.subheadline.weight(.medium))
                Text(app.subjectName(attendance.subjectId)).font(.caption)
                if let topic = attendance.lessonTopic?.notBlankOrNil {
                    Text(topic).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(attendance.date.stringDm).font(.caption)
                if let n = attendance.lessonNumber { Text("lekcja \(n)").font(.caption2).foregroundStyle(.secondary) }
            }
            if !app.data.isSeen(.attendance, attendance.id) { UnseenDot() }
        }
        .opacity(attendance.isCounted ? 1 : 0.6)
    }
}

// MARK: - Ogłoszenia

struct AnnouncementsView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let showEnded = app.profile?.config.showEndedAnnouncements ?? false
        let today = SDate.today
        let list = app.data.announcements
            .filter { showEnded || ($0.endDate.map { $0 >= today } ?? true) }
            .sorted { ($0.startDate?.value ?? 0, $0.addedDate) > ($1.startDate?.value ?? 0, $1.addedDate) }
        List {
            if list.isEmpty {
                ContentUnavailableView("Brak ogłoszeń", systemImage: "megaphone").listRowBackground(Color.clear)
            }
            ForEach(list) { a in
                NavigationLink { AnnouncementDetailView(announcementId: a.id) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(a.subject).font(.subheadline.weight(app.data.isSeen(.announcement, a.id) ? .regular : .bold))
                            Spacer()
                            if !app.data.isSeen(.announcement, a.id) { UnseenDot() }
                        }
                        if let t = a.text?.notBlankOrNil {
                            Text(t).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        HStack {
                            if let t = app.teacherName(a.teacherId) { Text(t) }
                            Spacer()
                            if let s = a.startDate { Text(s.stringDm + (a.endDate.map { " – \($0.stringDm)" } ?? "")) }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Ogłoszenia")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle("Pokaż zakończone", isOn: Binding(
                        get: { app.profile?.config.showEndedAnnouncements ?? false },
                        set: { v in app.updateProfile { $0.config.showEndedAnnouncements = v } }))
                    Button("Oznacz wszystkie jako przeczytane") {
                        Task {
                            await app.perform { m, pid in try await m.markAllAnnouncementsAsRead(profileId: pid) }
                            app.markAllSeen(.announcement)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .refreshable { await app.refresh(features: [.announcements]) }
    }
}

struct AnnouncementDetailView: View {
    @Environment(AppState.self) private var app
    let announcementId: Int64
    @State private var loading = false

    var body: some View {
        let a = app.data.announcements.first { $0.id == announcementId }
        ScrollView {
            if let a {
                VStack(alignment: .leading, spacing: 12) {
                    Text(a.subject).font(.title3.bold()).textSelection(.enabled)
                    HStack {
                        if let t = app.teacherName(a.teacherId) { Label(t, systemImage: "person") }
                        Spacer()
                        if let s = a.startDate { Text(s.formattedLong) }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Divider()
                    if loading && (a.text ?? "").isEmpty {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    Text(a.text ?? "").textSelection(.enabled)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .navigationTitle("Ogłoszenie")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard let a else { return }
            loading = true
            _ = await app.perform { m, pid in try await m.getAnnouncement(profileId: pid, announcement: a) }
            loading = false
            app.markSeen(.announcement, a.id)
        }
    }
}

// MARK: - Nauczyciele

struct TeachersView: View {
    @Environment(AppState.self) private var app
    @State private var query = ""

    var body: some View {
        let teachers = app.data.teachers
            .filter { $0.isTeacher && !$0.fullName.isEmpty }
            .filter { query.isEmpty || $0.fullName.localizedCaseInsensitiveContains(query) }
            .sorted { $0.fullNameLastFirst.localizedCompare($1.fullNameLastFirst) == .orderedAscending }
        let today = SDate.today
        let absences = app.data.teacherAbsences.filter { $0.dateTo >= today }.sorted { $0.dateFrom < $1.dateFrom }
        List {
            if !absences.isEmpty && query.isEmpty {
                Section(header: Text("Nieobecności nauczycieli")) {
                    ForEach(absences) { a in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.teacherName(a.teacherId) ?? "Nauczyciel").font(.subheadline.weight(.medium))
                            Text(a.dateFrom == a.dateTo ? a.dateFrom.formattedShort : "\(a.dateFrom.formattedShort) – \(a.dateTo.formattedShort)")
                                .font(.caption)
                            let typeName = app.data.teacherAbsenceTypes.first { $0.id == a.type }?.name
                            if let n = a.name?.notBlankOrNil ?? typeName {
                                Text(n).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Section(header: Text("Nauczyciele")) {
                if teachers.isEmpty {
                    Text("Brak danych").foregroundStyle(.secondary)
                }
                ForEach(teachers) { t in
                    HStack(spacing: 12) {
                        InitialsAvatar(name: t.fullName)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.fullName)
                            let subjects = t.subjects.compactMap { app.data.subject($0)?.longName }
                            Text(subjects.isEmpty ? t.typeText : subjects.joined(separator: ", "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, prompt: "Szukaj nauczyciela")
        .navigationTitle("Nauczyciele")
    }
}

// MARK: - Notatki

struct NotesView: View {
    @Environment(AppState.self) private var app
    @State private var editing: Note?
    @State private var showNew = false

    var body: some View {
        let notes = app.data.notes.sorted { $0.addedDate > $1.addedDate }
        List {
            if notes.isEmpty {
                ContentUnavailableView("Brak notatek", systemImage: "note.text", description: Text("Notatki są przechowywane tylko na tym urządzeniu."))
                    .listRowBackground(Color.clear)
            }
            ForEach(notes) { n in
                Button { editing = n } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let t = n.topic?.notBlankOrNil { Text(t).font(.headline) }
                        Text(n.body).lineLimit(4)
                        Text(Fmt.dateTime(millis: n.addedDate)).font(.caption2).foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                }
            }
            .onDelete { idx in
                let ids = idx.map { notes[$0].id }
                app.updateData { d in ids.forEach { d.removeNote(id: $0) } }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Notatki")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showNew = true } label: { Image(systemName: "square.and.pencil") }
            }
        }
        .sheet(item: $editing) { n in NavigationStack { NoteEditView(note: n) } }
        .sheet(isPresented: $showNew) { NavigationStack { NoteEditView(note: nil) } }
    }
}

struct NoteEditView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let note: Note?
    @State private var topic = ""
    @State private var text = ""

    var body: some View {
        Form {
            TextField("Tytuł (opcjonalnie)", text: $topic)
            TextEditor(text: $text).frame(minHeight: 200)
        }
        .navigationTitle(note == nil ? "Nowa notatka" : "Notatka")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Zapisz") {
                    var n = note ?? Note(profileId: app.data.profileId, id: currentTimeMillis(), ownerType: nil, ownerId: nil,
                                         topic: nil, body: "")
                    n.topic = topic.notBlankOrNil
                    n.body = text
                    app.updateData { $0.upsertNote(n) }
                    dismiss()
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear {
            topic = note?.topic ?? ""
            text = note?.body ?? ""
        }
    }
}
