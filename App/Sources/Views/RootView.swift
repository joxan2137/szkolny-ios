//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import SwiftUI
import SzkolnyEdziennik

struct RootView: View {
    @EnvironmentObject var app: AppState
    @State private var buildValidation: BuildInfo.Validation?
    @AppStorage("buildInfoShownFor") private var buildInfoShownFor = ""

    var body: some View {
        Group {
            if case .invalid(let message)? = buildValidation {
                BuildInvalidView(message: message)
            } else if app.profiles.isEmpty {
                LoginFlowView(isFirstAccount: true)
            } else {
                MainTabView()
            }
        }
        .alert(item: $app.alert) { item in
            Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("OK")))
        }
        .task {
            let v = await BuildInfo.shared.validate()
            buildValidation = v
            let key = BuildInfo.shared.versionText
            if (v == .debug || v == .validUnofficial), buildInfoShownFor != key {
                buildInfoShownFor = key
                app.alert = AlertItem(
                    title: "Informacja dotycząca wersji aplikacji",
                    message: v == .debug
                        ? "Korzystasz z kompilacji typu „debug”. Ta informacja zostanie wyświetlona tylko jeden raz dla tej wersji."
                        : "To nieoficjalna kompilacja portu aplikacji Szkolny.eu na iOS, zbudowana z publicznego repozytorium:\n\(BuildInfo.shared.repositoryURL?.absoluteString ?? "?")"
                )
            }
        }
    }
}

/// Ekran blokady kompilacji niezgodnej z licencją (odpowiednik `BuildInvalidActivity`).
struct BuildInvalidView: View {
    let message: String

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 60))
                .foregroundStyle(.orange)
            Text("Informacja dotycząca wersji aplikacji")
                .font(.title3.bold())
                .multilineTextAlignment(.center)
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Link("Kod źródłowy oryginalnej aplikacji", destination: URL(string: "https://github.com/szkolny-eu/szkolny-android")!)
        }
        .padding(32)
    }
}

struct MainTabView: View {
    @EnvironmentObject var app: AppState
    @State private var tab = Tab.home
    @State private var moreDestination: MoreDestination?

    enum Tab: Hashable { case home, timetable, grades, agenda, more }

    var body: some View {
        TabView(selection: $tab) {
            HomeView(selectTab: { tab = $0 })
                .tabItem { Label("Start", systemImage: "house") }
                .tag(Tab.home)
            if app.supports(.timetable) {
                TimetableView()
                    .tabItem { Label("Plan lekcji", systemImage: "calendar.day.timeline.left") }
                    .tag(Tab.timetable)
            }
            if app.supports(.grades) {
                GradesView()
                    .tabItem { Label("Oceny", systemImage: "graduationcap") }
                    .tag(Tab.grades)
                    .badge(app.data.unseenCount(.grade))
            }
            AgendaView()
                .tabItem { Label("Terminarz", systemImage: "calendar") }
                .tag(Tab.agenda)
                .badge(app.data.unseenCount(.event))
            MoreView(destination: $moreDestination)
                .tabItem { Label("Więcej", systemImage: "ellipsis.circle") }
                .tag(Tab.more)
                .badge(app.data.unseenCount(.message) + app.data.unseenCount(.homework) + app.data.unseenCount(.announcement))
        }
        .task(id: app.currentProfileId) {
            // automatyczna synchronizacja po uruchomieniu (jeśli dane są starsze niż 15 min)
            if let p = app.profile, p.syncEnabled, currentTimeMillis() - p.lastFullSync > 15 * 60_000 {
                await app.refresh(silent: p.lastFullSync != 0)
            }
            await NotificationService.requestAuthorization()
            BackgroundSync.schedule()
        }
        .sheet(item: $app.webLogin) { req in
            NavigationStack {
                WebLoginView(request: req) { app.finishWebLogin($0) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openFromNotification)) { note in
            guard let pid = note.userInfo?["profileId"] as? Int, let rawType = note.userInfo?["type"] as? Int,
                  let type = MetadataType(rawValue: rawType) else { return }
            app.switchProfile(pid)
            switch type {
            case .grade: tab = .grades
            case .lessonChange: tab = .timetable
            case .event: tab = .agenda
            case .homework: tab = .more; moreDestination = .homework
            case .message: tab = .more; moreDestination = .messages
            case .notice: tab = .more; moreDestination = .behaviour
            case .attendance: tab = .more; moreDestination = .attendance
            case .announcement: tab = .more; moreDestination = .announcements
            default: tab = .home
            }
        }
    }
}

/// Przełącznik profili (menu w pasku narzędzi).
struct ProfileMenu: View {
    @EnvironmentObject var app: AppState
    @State private var showAddAccount = false

    var body: some View {
        Menu {
            ForEach(app.profiles) { p in
                Button {
                    app.switchProfile(p.id)
                } label: {
                    if p.id == app.currentProfileId {
                        Label(p.name, systemImage: "checkmark")
                    } else {
                        Text(p.name)
                    }
                }
            }
            Divider()
            Button {
                showAddAccount = true
            } label: {
                Label("Dodaj konto", systemImage: "person.badge.plus")
            }
        } label: {
            InitialsAvatar(name: app.profile?.name ?? "?", size: 30)
        }
        .sheet(isPresented: $showAddAccount) {
            NavigationStack { LoginFlowView(isFirstAccount: false) }
        }
    }
}

/// Wspólne elementy paska narzędzi: profil + przycisk synchronizacji.
struct CommonToolbar: ToolbarContent {
    @EnvironmentObject var app: AppState
    var features: Set<FeatureType> = []

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            ProfileMenu()
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                Task { await app.refresh(features: features) }
            } label: {
                if app.isSyncing {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .disabled(app.isSyncing)
            .accessibilityLabel("Synchronizuj")
        }
    }
}
