//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import SwiftUI
import SzkolnyEdziennik

struct HomeView: View {
    @Environment(AppState.self) private var app
    var selectTab: (MainTabView.Tab) -> Void

    var body: some View {
        NavigationStack {
            List {
                header
                if let warning = app.lastWarnings.first {
                    warningSection(warning)
                }
                if app.supports(.luckyNumber) { luckyNumberSection }
                if app.supports(.timetable) { timetableSection }
                if app.supports(.grades) { gradesSection }
                eventsSection
                if app.supports(.messagesInbox) { messagesSection }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .top) { SyncProgressBanner() }
            .navigationTitle("Start")
            .toolbar { CommonToolbar() }
            .refreshable { await app.refresh() }
        }
    }

    // MARK: Nagłówek

    private var header: some View {
        Section {
            HStack(spacing: 14) {
                InitialsAvatar(name: app.profile?.studentNameLong ?? "?", size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.profile?.studentNameLong ?? "")
                        .font(.title3.bold())
                    if let subname = app.profile?.subname {
                        Text(subname).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Text(syncText).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var syncText: String {
        guard let last = app.profile?.lastFullSync, last > 0 else { return "Jeszcze nie zsynchronizowano" }
        return "Synchronizacja: \(Fmt.dateTime(millis: last))"
    }

    private func warningSection(_ w: ApiError) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Część danych nie została pobrana").font(.subheadline.bold())
                    Text(w.errorDescription ?? "").font(.caption).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
    }

    // MARK: Szczęśliwy numerek

    @ViewBuilder
    private var luckyNumberSection: some View {
        if let ln = app.data.nextLuckyNumber {
            let isMine = ln.number == app.profile?.studentNumber
            Section {
                HStack(spacing: 16) {
                    Text("\(ln.number)")
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(isMine ? Color.green : Color.accentColor))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Szczęśliwy numerek").font(.headline)
                        Text(ln.date.formattedRelative.capitalizedFirst).foregroundStyle(.secondary)
                        if isMine {
                            Text("To Twój numer! 🎉").font(.subheadline.bold()).foregroundStyle(.green)
                        }
                    }
                }
                .padding(.vertical, 4)
                .onAppear { app.markSeen(.luckyNumber, Int64(ln.date.value)) }
            }
        }
    }

    // MARK: Plan lekcji

    private var timetableDay: (SDate, [Lesson]) {
        let today = SDate.today
        let now = STime.now
        let todayLessons = app.data.lessons(on: today)
        if let end = todayLessons.last(where: { !$0.isCancelled })?.displayEndTime, end > now {
            return (today, todayLessons)
        }
        // następny dzień z lekcjami (do 7 dni)
        for i in 1...7 {
            let d = today.adding(days: i)
            let l = app.data.lessons(on: d)
            if !l.isEmpty { return (d, l) }
        }
        return (today, todayLessons)
    }

    @ViewBuilder
    private var timetableSection: some View {
        let today = timetableDay
        let day = today.0
        let lessons = today.1
        let now = STime.now
        let isToday = day == .today
        let active = lessons.filter { !$0.isCancelled }
        let next = isToday
            ? active.first(where: { ($0.displayEndTime ?? STime(0, 0)) > now })
            : active.first
        Section {
            if lessons.isEmpty {
                Text(app.data.hasTimetable(for: day) ? "Brak lekcji 🎉" : "Brak pobranego planu lekcji")
                    .foregroundStyle(.secondary)
            } else {
                if let next {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isToday && (next.displayStartTime ?? now) <= now ? "Trwa lekcja" : "Następna lekcja")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(app.subjectName(next.displaySubjectId)).font(.title3.bold())
                        Text([Fmt.timeRange(next.displayStartTime, next.displayEndTime), next.displayClassroom.map { "sala \($0)" }]
                            .compactMap { $0?.notEmptyOrNil }.joined(separator: " • "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Lekcje", value: "\(active.count), \(Fmt.timeRange(active.first?.displayStartTime, active.last?.displayEndTime))")
                let changes = lessons.filter { $0.type != Lesson.typeNormal }.count
                if changes > 0 {
                    Label("Zmiany w planie: \(changes)", systemImage: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.orange)
                }
            }
            Button("Pokaż plan lekcji") { selectTab(.timetable) }
        } header: {
            Label("Plan lekcji — \(day.formattedRelative)", systemImage: "calendar.day.timeline.left")
        }
    }

    // MARK: Oceny

    private var gradesSection: some View {
        let recent = app.data.grades.sorted { $0.addedDate > $1.addedDate }.prefix(6)
        let manager = app.gradesManager
        return Section {
            if recent.isEmpty {
                Text("Brak ocen").foregroundStyle(.secondary)
            }
            ForEach(Array(recent)) { g in
                HStack {
                    GradeChip(grade: g, manager: manager, size: 30)
                    VStack(alignment: .leading) {
                        Text(app.subjectName(g.subjectId)).font(.subheadline).lineLimit(1)
                        Text(g.category?.notEmptyOrNil ?? g.description ?? "")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if !app.data.isSeen(.grade, g.id) { UnseenDot() }
                    Text(Fmt.shortDate(millis: g.addedDate)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Button("Wszystkie oceny") { selectTab(.grades) }
        } header: {
            Label("Ostatnie oceny", systemImage: "graduationcap")
        }
    }

    // MARK: Wydarzenia

    private var eventsSection: some View {
        let today = SDate.today
        let upcoming = app.data.events.filter { $0.date >= today && !$0.blacklisted && !$0.isDone }
            .sorted { ($0.date, $0.time?.value ?? 0) < ($1.date, $1.time?.value ?? 0) }.prefix(5)
        return Section {
            if upcoming.isEmpty {
                Text("Brak nadchodzących wydarzeń").foregroundStyle(.secondary)
            }
            ForEach(Array(upcoming)) { e in
                HStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 2).fill(Color(argb: app.eventColor(e))).frame(width: 4)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.topic).font(.subheadline).lineLimit(2)
                        Text("\(e.date.formattedRelative) • \(app.eventTypeName(e.type))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Button("Terminarz") { selectTab(.agenda) }
        } header: {
            Label("Nadchodzące wydarzenia", systemImage: "calendar")
        }
    }

    // MARK: Wiadomości

    @ViewBuilder
    private var messagesSection: some View {
        let unread = app.data.messages.filter { $0.isReceived && !app.data.isSeen(.message, $0.id) }
            .sorted { $0.addedDate > $1.addedDate }
        if !unread.isEmpty {
            Section {
                ForEach(Array(unread.prefix(3))) { m in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.teacherName(m.senderId) ?? "Nieznany nadawca").font(.caption).foregroundStyle(.secondary)
                        Text(m.subject).font(.subheadline.bold()).lineLimit(1)
                    }
                }
            } header: {
                Label("Nieprzeczytane wiadomości (\(unread.count))", systemImage: "envelope.badge")
            }
        }
    }
}
