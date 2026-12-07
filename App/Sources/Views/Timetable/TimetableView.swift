//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import SwiftUI
import SzkolnyEdziennik

struct TimetableView: View {
    @Environment(AppState.self) private var app
    @State private var selectedDate = TimetableView.initialDate()
    @State private var requestedWeeks: Set<SDate> = []

    static func initialDate() -> SDate {
        let today = SDate.today
        // w weekend pokazuj poniedziałek
        if today.weekDay == 5 { return today.adding(days: 2) }
        if today.weekDay == 6 { return today.adding(days: 1) }
        return today
    }

    private var weekStart: SDate { selectedDate.weekStart }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SyncProgressBanner()
                weekHeader
                dayPicker
                Divider()
                dayContent
            }
            .navigationTitle("Plan lekcji")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CommonToolbar(features: [.timetable]) }
            .task(id: weekStart) { await loadWeekIfNeeded() }
        }
    }

    // MARK: Nagłówek tygodnia

    private var weekHeader: some View {
        HStack {
            Button { selectedDate = selectedDate.adding(days: -7) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Poprzedni tydzień")
            Spacer()
            DatePicker("Dzień", selection: Binding(get: { selectedDate.foundationDate },
                                                   set: { selectedDate = SDate(date: $0) }),
                       displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
            if weekStart != SDate.today.weekStart {
                Button("Dzisiaj") { selectedDate = TimetableView.initialDate() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Spacer()
            Button { selectedDate = selectedDate.adding(days: 7) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Następny tydzień")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var dayPicker: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                let day = weekStart.adding(days: i)
                let isSelected = day == selectedDate
                let hasChanges = app.data.lessons(on: day).contains { $0.type != Lesson.typeNormal }
                Button {
                    selectedDate = day
                } label: {
                    VStack(spacing: 2) {
                        Text(SDate.weekDayShortNames[i]).font(.caption2)
                        Text("\(day.day)").font(.callout.bold())
                        Circle().fill(hasChanges ? Color.orange : Color.clear).frame(width: 5, height: 5)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(isSelected ? Color.white : (day == .today ? Color.accentColor : Color.primary))
                    .background(RoundedRectangle(cornerRadius: 10).fill(isSelected ? Color.accentColor : Color.clear))
                }
                .buttonStyle(.plain)
                .opacity(i >= 5 && app.data.lessons(on: day).isEmpty ? 0.5 : 1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }

    // MARK: Zawartość dnia

    @ViewBuilder
    private var dayContent: some View {
        let lessons = app.data.lessons(on: selectedDate)
        let events = app.data.events(on: selectedDate)
        List {
            if lessons.isEmpty {
                Section {
                    if app.data.hasTimetable(for: selectedDate) {
                        ContentUnavailableView("Brak lekcji", systemImage: "sun.max", description: Text("W tym dniu nie ma zajęć."))
                    } else if app.isSyncing {
                        ContentUnavailableView {
                            ProgressView("Pobieranie planu lekcji…")
                        }
                    } else {
                        ContentUnavailableView {
                            Label("Brak planu lekcji", systemImage: "calendar.badge.exclamationmark")
                        } description: {
                            Text("Plan lekcji na ten tydzień nie został jeszcze pobrany.")
                        } actions: {
                            Button("Pobierz plan lekcji") { Task { await loadWeek(force: true) } }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
                .listRowBackground(Color.clear)
            } else {
                Section(header: Text(selectedDate.formattedRelative.capitalizedFirst)) {
                    ForEach(lessons) { lesson in
                        NavigationLink {
                            LessonDetailView(lesson: lesson)
                        } label: {
                            LessonRow(lesson: lesson, events: events.filter { e in
                                e.subjectId == lesson.displaySubjectId && (e.time == nil || e.time == lesson.displayStartTime)
                            })
                        }
                    }
                }
            }
            if !events.isEmpty {
                Section(header: Text("Wydarzenia")) {
                    ForEach(events) { e in
                        NavigationLink { EventDetailView(eventId: e.id) } label: { EventRow(event: e) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await loadWeek(force: true) }
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height) else { return }
            selectedDate = selectedDate.adding(days: v.translation.width < 0 ? 1 : -1)
        })
        .onAppear { markChangesSeen(lessons) }
        .onChange(of: selectedDate) { markChangesSeen(app.data.lessons(on: selectedDate)) }
    }

    private func markChangesSeen(_ lessons: [Lesson]) {
        for l in lessons where l.type != Lesson.typeNormal { app.markSeen(.lessonChange, l.id) }
    }

    // MARK: Pobieranie

    private func loadWeekIfNeeded() async {
        let week = weekStart
        let hasAny = (0..<7).contains { app.data.hasTimetable(for: week.adding(days: $0)) }
        if !hasAny && !requestedWeeks.contains(week) {
            await loadWeek(force: false)
        }
    }

    private func loadWeek(force: Bool) async {
        let week = weekStart
        requestedWeeks.insert(week)
        await app.refresh(features: [.timetable], arguments: ["weekStart": .string(week.stringYmd)], silent: !force)
    }
}

struct LessonRow: View {
    @Environment(AppState.self) private var app
    let lesson: Lesson
    var events: [Event] = []

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 2) {
                if let n = lesson.displayLessonNumber {
                    Text("\(n)").font(.headline.monospacedDigit())
                }
                Text(lesson.displayStartTime?.stringHHmm ?? "").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Text(lesson.displayEndTime?.stringHHmm ?? "").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            .frame(width: 44)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(app.subjectName(lesson.displaySubjectId))
                        .font(.body.weight(.semibold))
                        .strikethrough(lesson.isCancelled)
                        .foregroundStyle(lesson.isCancelled ? .secondary : .primary)
                    if !app.data.isSeen(.lessonChange, lesson.id) { UnseenDot() }
                }
                let details = [app.teacherName(lesson.displayTeacherId), lesson.displayClassroom.map { "sala \($0)" },
                               app.data.team(lesson.displayTeamId).flatMap { $0.type == Team.typeVirtual ? $0.name : nil }]
                    .compactMap { $0 }.joined(separator: " • ")
                if !details.isEmpty {
                    Text(details).font(.caption).foregroundStyle(.secondary)
                }
                if let badge = changeBadge {
                    Text(badge.0)
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(badge.1.opacity(0.2)))
                        .foregroundStyle(badge.1)
                }
                ForEach(events) { e in
                    Label(e.topic, systemImage: e.isHomework ? "book" : "calendar.badge.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(Color(argb: app.eventColor(e)))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private var changeBadge: (String, Color)? {
        switch lesson.type {
        case Lesson.typeCancelled: return ("odwołana", .red)
        case Lesson.typeChange: return ("zastępstwo / zmiana", .orange)
        case Lesson.typeShiftedSource:
            if let d = lesson.date { return ("przeniesiona na \(d.formattedShort), lekcja \(lesson.lessonNumber ?? 0)", .red) }
            return ("przeniesiona", .red)
        case Lesson.typeShiftedTarget:
            if let d = lesson.oldDate { return ("przeniesiona z \(d.formattedShort), lekcja \(lesson.oldLessonNumber ?? 0)", .orange) }
            return ("przeniesiona", .orange)
        default: return nil
        }
    }
}

struct LessonDetailView: View {
    @Environment(AppState.self) private var app
    let lesson: Lesson

    var body: some View {
        List {
            Section {
                LabeledContent("Przedmiot", value: app.subjectName(lesson.displaySubjectId))
                if let t = app.teacherName(lesson.displayTeacherId) { LabeledContent("Nauczyciel", value: t) }
                if let c = lesson.displayClassroom { LabeledContent("Sala", value: c) }
                if let team = app.data.team(lesson.displayTeamId) { LabeledContent("Grupa", value: team.name) }
                if let d = lesson.displayDate { LabeledContent("Data", value: "\(d.weekDayName), \(d.formattedLong)") }
                LabeledContent("Godziny", value: Fmt.timeRange(lesson.displayStartTime, lesson.displayEndTime))
                if let n = lesson.displayLessonNumber { LabeledContent("Numer lekcji", value: "\(n)") }
            }
            if lesson.type != Lesson.typeNormal {
                Section(header: Text("Przed zmianą")) {
                    LabeledContent("Przedmiot", value: app.subjectName(lesson.oldSubjectId))
                    if let t = app.teacherName(lesson.oldTeacherId) { LabeledContent("Nauczyciel", value: t) }
                    if let c = lesson.oldClassroom { LabeledContent("Sala", value: c) }
                    if let d = lesson.oldDate { LabeledContent("Data", value: d.formattedLong) }
                    LabeledContent("Godziny", value: Fmt.timeRange(lesson.oldStartTime, lesson.oldEndTime))
                }
            }
            if let date = lesson.displayDate {
                let attendance = app.data.attendances.filter { $0.date == date && ($0.lessonNumber == lesson.displayLessonNumber || $0.startTime == lesson.displayStartTime) }
                if !attendance.isEmpty {
                    Section(header: Text("Frekwencja")) {
                        ForEach(attendance) { a in
                            LabeledContent(a.typeName, value: a.lessonTopic ?? "")
                        }
                    }
                }
            }
        }
        .navigationTitle(app.subjectName(lesson.displaySubjectId))
        .navigationBarTitleDisplayMode(.inline)
    }
}
