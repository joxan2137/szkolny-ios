//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import SwiftUI
import SzkolnyEdziennik

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @AppStorage("appTheme") private var theme = 0
    @AppStorage("backgroundSyncEnabled") private var backgroundSync = true
    @AppStorage("syncIntervalMinutes") private var syncInterval = 60
    @AppStorage("notificationsEnabled") private var notifications = true
    @AppStorage("quietHoursEnabled") private var quietHours = false
    @AppStorage("quietHoursStart") private var quietStart = 22
    @AppStorage("quietHoursEnd") private var quietEnd = 6
    @State private var confirmRemove = false
    @State private var confirmClear = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var showAddAccount = false

    var body: some View {
        Form {
            profileSection
            Section(header: Text("Wygląd")) {
                Picker("Motyw", selection: $theme) {
                    Text("Systemowy").tag(0)
                    Text("Jasny").tag(1)
                    Text("Ciemny").tag(2)
                }
            }
            Section(header: Text("Synchronizacja"),
                    footer: Text("iOS sam decyduje, kiedy uruchomić synchronizację w tle — podany odstęp jest wartością minimalną. Synchronizacja w tle wymaga włączonego „Odświeżania w tle” w ustawieniach systemu.")) {
                Toggle("Synchronizacja w tle", isOn: $backgroundSync)
                    .onChange(of: backgroundSync) { BackgroundSync.schedule() }
                if backgroundSync {
                    Picker("Co najmniej co", selection: $syncInterval) {
                        Text("30 minut").tag(30)
                        Text("1 godzinę").tag(60)
                        Text("2 godziny").tag(120)
                        Text("4 godziny").tag(240)
                    }
                    .onChange(of: syncInterval) { BackgroundSync.schedule() }
                }
                if let p = app.profile {
                    Toggle("Synchronizuj ten profil", isOn: Binding(
                        get: { p.syncEnabled },
                        set: { v in app.updateProfile { $0.syncEnabled = v } }))
                }
            }
            Section(header: Text("Powiadomienia")) {
                Toggle("Powiadomienia", isOn: $notifications)
                if notifications, let p = app.profile {
                    ForEach(notificationTypes, id: \.self) { type in
                        Toggle(notificationName(type), isOn: Binding(
                            get: { !p.config.disabledNotifications.contains(type) },
                            set: { on in
                                app.updateProfile { pr in
                                    pr.config.disabledNotifications.removeAll { $0 == type }
                                    if !on { pr.config.disabledNotifications.append(type) }
                                }
                            }))
                    }
                }
                Toggle("Cisza nocna", isOn: $quietHours)
                if quietHours {
                    Picker("Od godziny", selection: $quietStart) {
                        ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                    }
                    Picker("Do godziny", selection: $quietEnd) {
                        ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                    }
                }
            }
            if app.profile != nil {
                Section(header: Text("Oceny")) {
                    NavigationLink("Ustawienia ocen") { GradesSettingsView() }
                }
            }
            Section(header: Text("Dane")) {
                Button("Pobierz wszystkie dane ponownie") { confirmClear = true }
                    .disabled(app.isSyncing || app.profile == nil)
            }
            Section {
                NavigationLink("O aplikacji") { AboutView() }
            }
        }
        .navigationTitle("Ustawienia")
        .confirmationDialog("Czy na pewno usunąć ten profil z aplikacji?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Usuń profil", role: .destructive) {
                if let id = app.currentProfileId { app.removeProfile(id) }
            }
        } message: {
            Text("Wszystkie dane profilu (w tym własne wydarzenia i notatki) zostaną usunięte z tego urządzenia.")
        }
        .confirmationDialog("Pobrać ponownie wszystkie dane?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Wyczyść i pobierz") {
                app.updateData { $0.clearRegisterData() }
                Task { await app.refresh() }
            }
        } message: {
            Text("Dane z e-dziennika zostaną usunięte i pobrane od nowa. Własne wydarzenia i notatki zostaną zachowane.")
        }
        .alert("Nazwa profilu", isPresented: $renaming) {
            TextField("Nazwa", text: $newName)
            Button("Anuluj", role: .cancel) {}
            Button("Zapisz") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { app.updateProfile { $0.name = name } }
            }
        }
        .sheet(isPresented: $showAddAccount) {
            NavigationStack { LoginFlowView(isFirstAccount: false) }
        }
    }

    @ViewBuilder
    private var profileSection: some View {
        Section(header: Text("Profile")) {
            ForEach(app.profiles) { p in
                Button {
                    app.switchProfile(p.id)
                } label: {
                    HStack(spacing: 12) {
                        InitialsAvatar(name: p.name)
                        VStack(alignment: .leading) {
                            Text(p.name).foregroundStyle(.primary)
                            Text(p.subname ?? p.loginStoreType.displayName).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if p.id == app.currentProfileId { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                }
            }
            Button {
                showAddAccount = true
            } label: {
                Label("Dodaj konto", systemImage: "person.badge.plus")
            }
            if let p = app.profile {
                Button("Zmień nazwę profilu") {
                    newName = p.name
                    renaming = true
                }
                Button("Usuń profil „\(p.name)”", role: .destructive) { confirmRemove = true }
            }
        }
    }

    private var notificationTypes: [MetadataType] {
        [.grade, .lessonChange, .event, .homework, .message, .notice, .attendance, .announcement, .luckyNumber, .teacherAbsence]
    }

    private func notificationName(_ type: MetadataType) -> String {
        switch type {
        case .grade: return "Oceny"
        case .lessonChange: return "Zmiany w planie lekcji"
        case .event: return "Wydarzenia"
        case .homework: return "Zadania domowe"
        case .message: return "Wiadomości"
        case .notice: return "Uwagi"
        case .attendance: return "Frekwencja"
        case .announcement: return "Ogłoszenia"
        case .luckyNumber: return "Szczęśliwy numerek"
        case .teacherAbsence: return "Nieobecności nauczycieli"
        }
    }
}

struct GradesSettingsView: View {
    @Environment(AppState.self) private var app
    @State private var newDontCount = ""

    private var config: GradesConfig { app.profile?.config.grades ?? GradesConfig() }

    private func binding<T>(_ kp: WritableKeyPath<GradesConfig, T>) -> Binding<T> {
        Binding(get: { config[keyPath: kp] }, set: { v in app.updateProfile { $0.config.grades[keyPath: kp] = v } })
    }

    var body: some View {
        Form {
            Section(header: Text("Średnia roczna")) {
                Picker("Sposób liczenia", selection: binding(\.yearAverageMode)) {
                    Text("Średnia ze wszystkich ocen").tag(GradesConfig.yearAllGrades)
                    Text("Średnia ze średnich semestralnych").tag(GradesConfig.yearAvg1Avg2Avg)
                    Text("Średnia z 1. sem. i oceny z 2. sem.").tag(GradesConfig.yearAvg1Sem2Avg)
                    Text("Średnia z oceny z 1. sem. i średniej z 2.").tag(GradesConfig.yearAvg1Avg2Sem)
                    Text("Średnia z ocen semestralnych").tag(GradesConfig.yearAvg1Sem2Sem)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section(header: Text("Wyświetlanie")) {
                Picker("Kolory ocen", selection: binding(\.colorMode)) {
                    Text("Z e-dziennika").tag(GradesConfig.colorModeDefault)
                    Text("Według wartości").tag(GradesConfig.colorModeWeighted)
                }
                Toggle("Ukrywaj poprawione oceny", isOn: binding(\.hideImproved))
                Toggle("Pokazuj średnią klasy", isOn: binding(\.showClassAverage))
                Toggle("Liczenie średniej bez wag, gdy wszystkie wagi są zerowe", isOn: binding(\.averageWithoutWeight))
            }
            Section(header: Text("Wartość plusa i minusa"),
                    footer: Text("Domyślnie używane są wartości z e-dziennika (zwykle +0,5 i −0,25).")) {
                valueRow("Plus", binding(\.plusValue), default: 0.5)
                valueRow("Minus", binding(\.minusValue), default: 0.25)
            }
            Section(header: Text("Oceny niewliczane do średniej")) {
                Toggle("Nie wliczaj wybranych ocen", isOn: binding(\.dontCountEnabled))
                if config.dontCountEnabled {
                    ForEach(config.dontCountGrades, id: \.self) { g in Text(g) }
                        .onDelete { idx in
                            app.updateProfile { p in p.config.grades.dontCountGrades.remove(atOffsets: idx) }
                        }
                    HStack {
                        TextField("Dodaj (np. nb)", text: $newDontCount)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Dodaj") {
                            let v = newDontCount.trimmingCharacters(in: .whitespaces).lowercased()
                            guard !v.isEmpty else { return }
                            app.updateProfile { p in
                                if !p.config.grades.dontCountGrades.contains(v) { p.config.grades.dontCountGrades.append(v) }
                            }
                            newDontCount = ""
                        }
                    }
                }
            }
        }
        .navigationTitle("Ustawienia ocen")
    }

    private func valueRow(_ title: String, _ value: Binding<Float?>, default def: Float) -> some View {
        VStack(alignment: .leading) {
            Toggle("\(title): własna wartość", isOn: Binding(
                get: { value.wrappedValue != nil },
                set: { value.wrappedValue = $0 ? def : nil }))
            if let v = value.wrappedValue {
                HStack {
                    Slider(value: Binding(get: { Double(v) }, set: { value.wrappedValue = Float(($0 * 100).rounded() / 100) }),
                           in: 0...1, step: 0.05)
                    Text(GradesManager.format(v)).monospacedDigit().frame(width: 44)
                }
            }
        }
    }
}

struct AboutView: View {
    @State private var validation: BuildInfo.Validation?
    private let info = BuildInfo.shared

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image("AboutIcon")
                        .resizable()
                        .frame(width: 80, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                    Text("Szkolny").font(.title2.bold())
                    Text("Nieoficjalny port aplikacji Szkolny.eu na iOS").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            Section(header: Text("Wersja")) {
                LabeledContent("Wersja", value: info.versionText)
                if let commit = info.gitCommit {
                    if let url = info.commitURL {
                        Link(destination: url) { LabeledContent("Commit", value: String(commit.prefix(10)) + (info.gitDirty ? " (zmodyfikowany)" : "")) }
                    } else {
                        LabeledContent("Commit", value: String(commit.prefix(10)))
                    }
                }
                LabeledContent("Status kompilacji", value: validationText)
            }
            Section(header: Text("Kod źródłowy"),
                    footer: Text("Ten program jest wolnym oprogramowaniem: możesz go rozprowadzać dalej i/lub modyfikować na warunkach Powszechnej Licencji Publicznej GNU (GPLv3). Zgodnie z warunkami licencji oryginalnego projektu wszystkie zmiany muszą być opublikowane w publicznym repozytorium.")) {
                if let repo = info.repositoryURL {
                    Link("Repozytorium tego portu", destination: repo)
                }
                Link("Oryginalna aplikacja Szkolny.eu (Android)", destination: URL(string: "https://github.com/szkolny-eu/szkolny-android")!)
                Link("Strona Szkolny.eu", destination: URL(string: "https://szkolny.eu/")!)
                Link("Licencja GNU GPLv3", destination: URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")!)
            }
            Section(header: Text("Technologie"),
                    footer: Text("Aplikacja nie korzysta z bibliotek zewnętrznych — wyłącznie z języka Swift i frameworków systemowych.")) {
                LabeledContent("Interfejs", value: "SwiftUI, Swift Charts")
                LabeledContent("Kryptografia", value: "CryptoKit, Security")
                LabeledContent("Logowanie OAuth", value: "AuthenticationServices")
            }
            Section(footer: Text("Aplikacja nie jest powiązana z producentami e-dzienników (Librus, Vulcan, Mobidziennik, USOS, Platforma Edukacyjna Podlasie). Dane logowania są przechowywane wyłącznie na tym urządzeniu, w pęku kluczy iOS.")) {
                EmptyView()
            }
        }
        .navigationTitle("O aplikacji")
        .task { validation = await info.validate() }
    }

    private var validationText: String {
        switch validation {
        case .debug?: return "debug"
        case .validUnofficial?: return "nieoficjalna, zweryfikowana"
        case .invalid?: return "niezgodna z licencją"
        case .unknown?: return "nie udało się sprawdzić"
        case nil: return "sprawdzanie…"
        }
    }
}
