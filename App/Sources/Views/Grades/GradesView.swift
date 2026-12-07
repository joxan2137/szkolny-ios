//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import SwiftUI
import Charts
import SzkolnyEdziennik

struct GradesView: View {
    @Environment(AppState.self) private var app
    @State private var semesterFilter = 0 // 0 = cały rok, 1, 2
    @State private var search = ""

    private struct SubjectGroup: Identifiable {
        let subject: Subject
        let grades: [Grade]
        let averages: SubjectAverages
        var id: Int64 { subject.id }
    }

    private var groups: [SubjectGroup] {
        let manager = app.gradesManager
        let bySubject = Dictionary(grouping: app.data.grades, by: \.subjectId)
        return bySubject.compactMap { subjectId, grades -> SubjectGroup? in
            let subject = app.data.subject(subjectId)
                ?? Subject(profileId: app.data.profileId, id: subjectId, longName: "Nieznany przedmiot", shortName: "?")
            if !search.isEmpty && !subject.longName.localizedCaseInsensitiveContains(search) { return nil }
            let filtered = semesterFilter == 0 ? grades : grades.filter { $0.semester == semesterFilter }
            guard !filtered.isEmpty else { return nil }
            return SubjectGroup(subject: subject, grades: filtered.sorted { $0.addedDate > $1.addedDate },
                                averages: manager.averages(for: grades))
        }
        .sorted { $0.subject.longName.localizedCompare($1.subject.longName) == .orderedAscending }
    }

    private func displayedAverage(_ a: SubjectAverages) -> Float? {
        switch semesterFilter {
        case 1: return a.semester1Average
        case 2: return a.semester2Average
        default: return a.yearAverage
        }
    }

    var body: some View {
        NavigationStack {
            let groups = self.groups
            List {
                Section {
                    Picker("Semestr", selection: $semesterFilter) {
                        Text("Cały rok").tag(0)
                        Text("Semestr 1").tag(1)
                        Text("Semestr 2").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                if groups.isEmpty {
                    ContentUnavailableView("Brak ocen", systemImage: "graduationcap", description: Text(app.isSyncing ? "Trwa synchronizacja…" : "Nie masz jeszcze żadnych ocen w tym okresie."))
                        .listRowBackground(Color.clear)
                } else {
                    summarySection(groups)
                    Section(header: Text("Przedmioty")) {
                        ForEach(groups) { g in
                            NavigationLink {
                                SubjectGradesView(subjectId: g.subject.id)
                            } label: {
                                SubjectRow(subject: g.subject, grades: g.grades, average: displayedAverage(g.averages),
                                           final: semesterFinal(g.averages))
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .top) { SyncProgressBanner() }
            .searchable(text: $search, prompt: "Szukaj przedmiotu")
            .navigationTitle("Oceny")
            .toolbar {
                CommonToolbar(features: [.grades])
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { GradesSettingsView() } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Ustawienia ocen")
                }
            }
            .refreshable { await app.refresh(features: [.grades]) }
            .onAppear {
                if semesterFilter == 0, let p = app.profile { semesterFilter = p.currentSemester == 2 ? 0 : 1 }
            }
            .onDisappear { app.markAllSeen(.grade) }
        }
    }

    private func semesterFinal(_ a: SubjectAverages) -> Grade? {
        switch semesterFilter {
        case 1: return a.semester1Final ?? a.semester1Proposed
        case 2: return a.semester2Final ?? a.semester2Proposed
        default: return a.yearFinal ?? a.yearProposed ?? a.semester2Final ?? a.semester1Final
        }
    }

    private func summarySection(_ groups: [SubjectGroup]) -> some View {
        let manager = app.gradesManager
        let avg = manager.overallAverage(subjectAverages: groups.map { displayedAverage($0.averages) })
        let finals = groups.compactMap { semesterFinal($0.averages) }
        let finalsAvg = manager.finalGradesAverage(finals)
        let count = groups.reduce(0) { $0 + $1.grades.filter { $0.type == Grade.typeNormal }.count }
        return Section {
            HStack {
                summaryTile("Średnia", Fmt.average(avg))
                Divider()
                summaryTile("Śr. końcowych", Fmt.average(finalsAvg))
                Divider()
                summaryTile("Ocen", "\(count)")
            }
            .padding(.vertical, 4)
        }
    }

    private func summaryTile(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold().monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct SubjectRow: View {
    @Environment(AppState.self) private var app
    let subject: Subject
    let grades: [Grade]
    let average: Float?
    let final: Grade?

    var body: some View {
        let manager = app.gradesManager
        let normal = grades.filter { !$0.isFinalType }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(Color(argb: subject.color)).frame(width: 10, height: 10)
                Text(subject.longName).font(.body.weight(.semibold)).lineLimit(1)
                if grades.contains(where: { !app.data.isSeen(.grade, $0.id) }) { UnseenDot() }
                Spacer()
                if let final {
                    GradeChip(grade: final, manager: manager, size: 26)
                }
                Text(Fmt.average(average))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(normal.prefix(20)) { g in
                        GradeChip(grade: g, manager: manager, size: 24)
                    }
                }
            }
            .allowsHitTesting(false)
        }
        .padding(.vertical, 2)
    }
}

struct SubjectGradesView: View {
    @Environment(AppState.self) private var app
    let subjectId: Int64

    var body: some View {
        let manager = app.gradesManager
        let grades = app.data.grades.filter { $0.subjectId == subjectId }.sorted { $0.addedDate > $1.addedDate }
        let avg = manager.averages(for: grades)
        let semesters = Set(grades.map(\.semester)).sorted(by: >)
        List {
            Section {
                averagesGrid(avg, manager: manager)
                gradesChart(grades, manager: manager, average: avg.yearAverage)
                NavigationLink {
                    GradesEditorView(subjectId: subjectId)
                } label: {
                    Label("Symulator ocen", systemImage: "function")
                }
            }
            ForEach(semesters, id: \.self) { sem in
                Section(header: Text("Semestr \(sem)")) {
                    ForEach(grades.filter { $0.semester == sem }) { g in
                        NavigationLink {
                            GradeDetailView(grade: g)
                        } label: {
                            GradeRow(grade: g)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(app.subjectName(subjectId))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            app.updateData { d in for g in grades { d.setSeen(.grade, g.id) } }
        }
    }

    @ViewBuilder
    private func averagesGrid(_ a: SubjectAverages, manager: GradesManager) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            GridRow {
                Text("").gridColumnAlignment(.leading)
                Text("Średnia").font(.caption).foregroundStyle(.secondary)
                Text("Przewidywana").font(.caption).foregroundStyle(.secondary)
                Text("Końcowa").font(.caption).foregroundStyle(.secondary)
            }
            averageRow("Semestr 1", a.semester1Average, a.semester1Proposed, a.semester1Final, manager)
            averageRow("Semestr 2", a.semester2Average, a.semester2Proposed, a.semester2Final, manager)
            averageRow("Rok", a.yearAverage, a.yearProposed, a.yearFinal, manager)
            if let s1 = a.semester1PointSum {
                GridRow { Text("Punkty (sem. 1)"); Text(GradesManager.format(s1)) }
            }
            if let s2 = a.semester2PointSum {
                GridRow { Text("Punkty (sem. 2)"); Text(GradesManager.format(s2)) }
            }
        }
        .font(.subheadline)
    }

    /// Oceny w czasie (Swift Charts) z linią średniej.
    @ViewBuilder
    private func gradesChart(_ grades: [Grade], manager: GradesManager, average: Float?) -> some View {
        let points = grades.filter { $0.type == Grade.typeNormal && manager.gradeValue($0) > 0 }
        if points.count >= 2 {
            Chart {
                ForEach(points) { g in
                    PointMark(x: .value("Data", Date(millis: g.addedDate)), y: .value("Ocena", Double(manager.gradeValue(g))))
                        .foregroundStyle(Color(argb: manager.gradeColor(g)))
                        .symbolSize(70)
                }
                if let average, average > 0 {
                    RuleMark(y: .value("Średnia", Double(average)))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                        .annotation(position: .top, alignment: .leading) {
                            Text("średnia \(GradesManager.format(average))").font(.caption2).foregroundStyle(.secondary)
                        }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .frame(height: 150)
            .padding(.vertical, 6)
            .accessibilityLabel("Wykres ocen")
        }
    }

    private func averageRow(_ title: String, _ avg: Float?, _ proposed: Grade?, _ final: Grade?, _ manager: GradesManager) -> some View {
        GridRow {
            Text(title)
            Text(Fmt.average(avg)).monospacedDigit()
            if let proposed { GradeChip(grade: proposed, manager: manager, size: 24) } else { Text("–") }
            if let final { GradeChip(grade: final, manager: manager, size: 24) } else { Text("–") }
        }
    }
}

struct GradeRow: View {
    @Environment(AppState.self) private var app
    let grade: Grade

    var body: some View {
        let manager = app.gradesManager
        HStack(spacing: 12) {
            GradeChip(grade: grade, manager: manager)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium)).lineLimit(2)
                Text([manager.weightText(grade), Fmt.shortDate(millis: grade.addedDate)].compactMap { $0 }.joined(separator: " • "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !app.data.isSeen(.grade, grade.id) { UnseenDot() }
        }
    }

    private var title: String {
        switch grade.type {
        case Grade.typeSemester1Proposed, Grade.typeSemester2Proposed: return "Ocena semestralna przewidywana"
        case Grade.typeSemester1Final, Grade.typeSemester2Final: return "Ocena semestralna"
        case Grade.typeYearProposed: return "Ocena roczna przewidywana"
        case Grade.typeYearFinal: return "Ocena roczna"
        default:
            return grade.description?.notBlankOrNil ?? grade.category?.notBlankOrNil ?? "Ocena"
        }
    }
}

struct GradeDetailView: View {
    @Environment(AppState.self) private var app
    let grade: Grade

    var body: some View {
        let manager = app.gradesManager
        List {
            Section {
                HStack {
                    Spacer()
                    GradeChip(grade: grade, manager: manager, size: 72)
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }
            Section {
                LabeledContent("Przedmiot", value: app.subjectName(grade.subjectId))
                if let c = grade.category?.notBlankOrNil { LabeledContent("Kategoria", value: c) }
                if let d = grade.description?.notBlankOrNil { LabeledContent("Opis", value: d) }
                if let c = grade.comment?.notBlankOrNil { LabeledContent("Komentarz", value: c) }
                LabeledContent("Wartość", value: GradesManager.format(manager.gradeValue(grade)))
                if let w = manager.weightText(grade) { LabeledContent("Waga", value: w) }
                if let max = grade.valueMax { LabeledContent("Maks. punktów", value: GradesManager.format(max)) }
                if let avg = grade.classAverage, avg > 0 { LabeledContent("Średnia klasy", value: GradesManager.format(avg)) }
                LabeledContent("Semestr", value: "\(grade.semester)")
                if let t = app.teacherName(grade.teacherId) { LabeledContent("Nauczyciel", value: t) }
                LabeledContent("Dodano", value: Fmt.dateTime(millis: grade.addedDate))
            }
            if grade.isImproved, let parentId = grade.parentId, let newer = app.data.grades.first(where: { $0.id == parentId }) {
                Section(header: Text("Poprawiona na")) { GradeRow(grade: newer) }
            }
        }
        .navigationTitle("Ocena")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { app.markSeen(.grade, grade.id) }
    }
}

/// Symulator: zmiana / dodanie ocen i podgląd średniej (odpowiednik edytora ocen z Androida).
struct GradesEditorView: View {
    @Environment(AppState.self) private var app
    let subjectId: Int64
    @State private var grades: [Grade] = []
    @State private var semester = 1
    @State private var newName = "5"
    @State private var newWeight: Float = 1
    @State private var nextId: Int64 = -1

    private let gradeNames = ["1", "1+", "2-", "2", "2+", "3-", "3", "3+", "4-", "4", "4+", "5-", "5", "5+", "6-", "6"]

    var body: some View {
        let manager = app.gradesManager
        let original = app.data.grades.filter { $0.subjectId == subjectId && $0.semester == semester }
        let current = grades.filter { $0.semester == semester }
        List {
            Section {
                Picker("Semestr", selection: $semester) {
                    Text("Semestr 1").tag(1)
                    Text("Semestr 2").tag(2)
                }
                .pickerStyle(.segmented)
                HStack {
                    VStack(alignment: .leading) {
                        Text("Obecna średnia").font(.caption).foregroundStyle(.secondary)
                        Text(Fmt.average(manager.average(of: original))).font(.title2.bold().monospacedDigit())
                    }
                    Spacer()
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("Po zmianach").font(.caption).foregroundStyle(.secondary)
                        Text(Fmt.average(manager.average(of: current))).font(.title2.bold().monospacedDigit())
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            Section(header: Text("Dodaj ocenę")) {
                Picker("Ocena", selection: $newName) {
                    ForEach(gradeNames, id: \.self) { Text($0).tag($0) }
                }
                Stepper("Waga: \(GradesManager.format(newWeight))", value: $newWeight, in: 0...10, step: 1)
                Button {
                    let g = Grade(profileId: app.data.profileId, id: nextId, name: newName, type: Grade.typeNormal,
                                  value: GradesManager.value(of: newName), weight: newWeight, color: Colors.argb(0x9e9e9e),
                                  category: "Symulacja", description: "Ocena dodana w symulatorze", comment: nil,
                                  semester: semester, teacherId: -1, subjectId: subjectId)
                    grades.append(g)
                    nextId -= 1
                } label: {
                    Label("Dodaj", systemImage: "plus.circle.fill")
                }
            }
            Section(header: Text("Oceny (przesuń, aby usunąć)")) {
                ForEach(current) { g in
                    HStack {
                        GradeChip(grade: g, manager: manager, size: 30)
                        VStack(alignment: .leading) {
                            Text(g.category?.notBlankOrNil ?? g.description ?? "").font(.subheadline).lineLimit(1)
                            Text("waga \(GradesManager.format(g.weight))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Menu {
                            ForEach(gradeNames, id: \.self) { name in
                                Button(name) { change(g.id) { $0.name = name; $0.value = GradesManager.value(of: name) } }
                            }
                        } label: {
                            Image(systemName: "pencil.circle")
                        }
                    }
                }
                .onDelete { idx in
                    let ids = idx.map { current[$0].id }
                    grades.removeAll { ids.contains($0.id) }
                }
            }
            Section {
                Button("Przywróć oryginalne oceny", role: .destructive) { resetGrades() }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Symulator ocen")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if grades.isEmpty { resetGrades() }
            semester = app.profile?.currentSemester ?? 1
        }
    }

    private func resetGrades() {
        grades = app.data.grades.filter { $0.subjectId == subjectId && $0.type == Grade.typeNormal }
    }

    private func change(_ id: Int64, _ body: (inout Grade) -> Void) {
        if let i = grades.firstIndex(where: { $0.id == id }) { body(&grades[i]) }
    }
}
