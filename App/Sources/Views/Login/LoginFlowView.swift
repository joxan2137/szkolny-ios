//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import SwiftUI
import WebKit
import SzkolnyEdziennik

/// Proces dodawania konta: wybór e-dziennika → sposób logowania → formularz → wybór profili.
struct LoginFlowView: View {
    let isFirstAccount: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if isFirstAccount {
            NavigationStack { LoginChooserView(onDone: {}) }
        } else {
            LoginChooserView(onDone: { dismiss() })
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
                }
        }
    }
}

/// Lista obsługiwanych e-dzienników.
struct LoginChooserView: View {
    let onDone: () -> Void

    private var registers: [LoginType] { EdziennikRegistry.registered.filter { $0 != .demo } }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "graduationcap.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(Color.accentColor)
                    Text("Witaj w aplikacji Szkolny").font(.title2.bold())
                    Text("Wybierz swój e-dziennik, aby się zalogować. Dane logowania pozostają tylko na tym urządzeniu.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }
            Section(header: Text("E-dziennik")) {
                ForEach(registers) { type in
                    NavigationLink {
                        LoginModeChooserView(type: type, onDone: onDone)
                    } label: {
                        LoginTypeRow(type: type)
                    }
                }
            }
            Section(footer: Text("Wersja demonstracyjna zawiera przykładowe dane i nie łączy się z żadnym e-dziennikiem.")) {
                NavigationLink {
                    LoginModeChooserView(type: .demo, onDone: onDone)
                } label: {
                    LoginTypeRow(type: .demo)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Dodaj konto")
    }
}

struct LoginTypeRow: View {
    let type: LoginType

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10).fill(color))
            VStack(alignment: .leading, spacing: 2) {
                Text(type.displayName).font(.body.weight(.medium))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var icon: String {
        switch type {
        case .librus: return "book.fill"
        case .vulcan: return "flame.fill"
        case .mobidziennik: return "iphone"
        case .podlasie: return "leaf.fill"
        case .usos: return "building.columns.fill"
        case .demo: return "sparkles"
        }
    }

    private var color: Color {
        switch type {
        case .librus: return Color(red: 0.0, green: 0.45, blue: 0.75)
        case .vulcan: return Color(red: 0.85, green: 0.2, blue: 0.15)
        case .mobidziennik: return Color(red: 0.1, green: 0.6, blue: 0.3)
        case .podlasie: return Color(red: 0.2, green: 0.55, blue: 0.25)
        case .usos: return Color(red: 0.15, green: 0.25, blue: 0.55)
        case .demo: return .purple
        }
    }

    private var subtitle: String {
        switch type {
        case .librus: return "Konto Librus Rodzina lub login Synergia"
        case .vulcan: return "Aplikacja mobilna UONET+ (token, symbol, PIN)"
        case .mobidziennik: return "Login i hasło do Mobidziennika"
        case .podlasie: return "Token z Platformy Edukacyjnej"
        case .usos: return "Uczelnie korzystające z USOS"
        case .demo: return "Przykładowe dane, bez logowania"
        }
    }
}

/// Wybór sposobu logowania (jeśli jest więcej niż jeden).
struct LoginModeChooserView: View {
    let type: LoginType
    let onDone: () -> Void

    private var modes: [LoginModeInfo] { EdziennikRegistry.type(for: type)?.loginModes ?? [] }

    var body: some View {
        if modes.count == 1, let mode = modes.first {
            LoginFormView(type: type, info: mode, onDone: onDone)
        } else {
            List {
                if modes.isEmpty {
                    EmptyStateView(systemImage: "exclamationmark.triangle", title: "Brak obsługi",
                                   message: "Ten e-dziennik nie jest jeszcze obsługiwany w wersji na iOS.")
                        .listRowBackground(Color.clear)
                }
                ForEach(modes) { mode in
                    NavigationLink {
                        LoginFormView(type: type, info: mode, onDone: onDone)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(mode.name).font(.body.weight(.medium))
                                if mode.isRecommended {
                                    Text("zalecane")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                                }
                            }
                            if let d = mode.description { Text(d).font(.caption).foregroundStyle(.secondary) }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(type.displayName)
        }
    }
}

/// Formularz logowania.
struct LoginFormView: View {
    @EnvironmentObject var app: AppState
    let type: LoginType
    let info: LoginModeInfo
    let onDone: () -> Void

    @State private var values: [String: String] = [:]
    @State private var loading = false
    @State private var progress: String?
    @State private var error: String?
    @State private var webLogin: WebLoginRequest?
    @State private var found: FoundProfiles?
    @State private var showProfiles = false

    private var visibleFields: [LoginField] { info.fields.filter { $0.kind != .hidden } }

    var body: some View {
        Form {
            if let d = info.description {
                Section { Text(d).font(.subheadline).foregroundStyle(.secondary) }
            }
            if !visibleFields.isEmpty {
                Section {
                    ForEach(visibleFields) { field in
                        fieldView(field)
                    }
                }
            }
            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.subheadline)
                }
            }
            Section {
                Button {
                    Task { await login() }
                } label: {
                    HStack {
                        Spacer()
                        if loading {
                            ProgressView()
                            if let progress { Text(progress).font(.footnote).padding(.leading, 6) }
                        } else {
                            Text(info.oauthURL != nil && visibleFields.isEmpty ? "Zaloguj się w przeglądarce" : "Zaloguj się")
                                .bold()
                        }
                        Spacer()
                    }
                }
                .disabled(loading || !isValid)
            }
        }
        .navigationTitle(info.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            for f in info.fields where values[f.key] == nil {
                values[f.key] = f.defaultValue ?? ""
            }
        }
        .sheet(item: $webLogin) { req in
            NavigationStack {
                WebLoginView(request: req) { url in
                    webLogin = nil
                    if let url {
                        var data = req.loginData
                        data["oauthCallbackUrl"] = .string(url.absoluteString)
                        Task { await login(with: data) }
                    }
                }
            }
        }
        .navigationDestination(isPresented: $showProfiles) {
            if let found { ProfileSelectView(found: found, onDone: onDone) }
        }
    }

    @ViewBuilder
    private func fieldView(_ field: LoginField) -> some View {
        let binding = Binding(get: { values[field.key] ?? "" }, set: { values[field.key] = $0 })
        VStack(alignment: .leading, spacing: 2) {
            Group {
                switch field.kind {
                case .toggle:
                    Toggle(field.title, isOn: Binding(get: { values[field.key] == "true" },
                                                      set: { values[field.key] = $0 ? "true" : "false" }))
                case .password:
                    SecureField(field.title, text: binding)
                        .textContentType(.password)
                case .email:
                    TextField(field.title, text: binding)
                        .keyboardType(.emailAddress)
                        .textContentType(.username)
                case .number, .pin:
                    TextField(field.title, text: binding)
                        .keyboardType(.numberPad)
                case .url:
                    TextField(field.title, text: binding)
                        .keyboardType(.URL)
                default:
                    TextField(field.title, text: binding)
                        .textContentType(field.key.lowercased().contains("login") || field.key.lowercased().contains("user") ? .username : nil)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            if let hint = field.hint {
                Text(hint).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var isValid: Bool {
        for f in info.fields {
            let v = (values[f.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if f.isRequired && v.isEmpty { return false }
            if let regex = f.validationRegex, !v.isEmpty,
               v.range(of: "^(?:\(regex))$", options: .regularExpression) == nil { return false }
        }
        return true
    }

    private func formData() -> JSONDict {
        var data: JSONDict = [:]
        for f in info.fields {
            let v = (values[f.key] ?? f.defaultValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty || f.isRequired { data[f.key] = .string(v) }
        }
        return data
    }

    private func login() async {
        let data = formData()
        // logowanie wyłącznie przez przeglądarkę — najpierw otwórz stronę logowania
        if let url = info.oauthURL, visibleFields.isEmpty, data["oauthCallbackUrl"] == nil {
            webLogin = WebLoginRequest(url: url, callback: info.oauthCallbackPrefix ?? "", loginData: data)
            return
        }
        await login(with: data)
    }

    private func login(with data: JSONDict) async {
        loading = true
        error = nil
        progress = nil
        defer { loading = false; progress = nil }
        do {
            let (store, profiles) = try await app.syncManager.firstLogin(type: type, mode: info.mode, data: data) { p in
                Task { @MainActor in progress = p.text }
            }
            found = FoundProfiles(loginStore: store, profiles: profiles)
            showProfiles = true
        } catch let e as ApiError {
            if case .oauth(let url, let callback, let loginData)? = e.userAction {
                webLogin = WebLoginRequest(url: url, callback: callback, loginData: loginData)
            } else if e.code != .cancelled {
                error = e.errorDescription ?? "Nie udało się zalogować."
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Profile znalezione po zalogowaniu.
struct FoundProfiles {
    let loginStore: LoginStore
    let profiles: [Profile]
}

/// Wybór profili (uczniów) do dodania.
struct ProfileSelectView: View {
    @EnvironmentObject var app: AppState
    let found: FoundProfiles
    let onDone: () -> Void
    @State private var selected: Set<Int> = []

    var body: some View {
        List {
            Section(header: Text("Znalezione profile"),
                    footer: Text("Wybierz uczniów, których dane chcesz synchronizować. Pozostałe możesz dodać później.")) {
                ForEach(found.profiles) { p in
                    let exists = alreadyAdded(p)
                    Button {
                        if selected.contains(p.id) { selected.remove(p.id) } else { selected.insert(p.id) }
                    } label: {
                        HStack(spacing: 12) {
                            InitialsAvatar(name: p.name, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).foregroundStyle(.primary)
                                if let s = p.subname ?? p.studentClassName { Text(s).font(.caption).foregroundStyle(.secondary) }
                                if exists { Text("Ten profil jest już dodany").font(.caption2).foregroundStyle(.orange) }
                            }
                            Spacer()
                            Image(systemName: selected.contains(p.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected.contains(p.id) ? Color.accentColor : .secondary)
                                .font(.title3)
                        }
                    }
                }
            }
            Section {
                Button {
                    let chosen = found.profiles.filter { selected.contains($0.id) }
                    app.addProfiles(loginStore: found.loginStore, profiles: chosen)
                    onDone()
                    Task { await app.refresh() }
                } label: {
                    HStack { Spacer(); Text("Dodaj (\(selected.count))").bold(); Spacer() }
                }
                .disabled(selected.isEmpty)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Wybierz profile")
        .navigationBarBackButtonHidden(false)
        .onAppear {
            if selected.isEmpty {
                selected = Set(found.profiles.filter { !alreadyAdded($0) }.map(\.id))
            }
        }
    }

    private func alreadyAdded(_ p: Profile) -> Bool {
        app.profiles.contains { $0.loginStoreType == p.loginStoreType && $0.studentNameLong == p.studentNameLong
            && $0.studentSchoolYearStart == p.studentSchoolYearStart && $0.loginStoreType != .demo }
    }
}

// MARK: - Logowanie w przeglądarce (OAuth)

struct WebLoginRequest: Identifiable {
    let id = UUID()
    let url: String
    /// Schemat (np. `szkolny`) lub prefiks adresu (np. `http://localhost/bar`), który kończy logowanie.
    let callback: String
    let loginData: JSONDict

    func matches(_ url: URL) -> Bool {
        guard !callback.isEmpty else { return false }
        if callback.contains(":") { return url.absoluteString.hasPrefix(callback) }
        return url.scheme?.lowercased() == callback.lowercased()
    }
}

/// Strona logowania w WKWebView — przechwytuje przekierowanie na adres zwrotny.
struct WebLoginView: View {
    let request: WebLoginRequest
    let onFinish: (URL?) -> Void
    @State private var isLoading = true

    var body: some View {
        WebView(request: request, isLoading: $isLoading, onCallback: { onFinish($0) })
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("Logowanie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { onFinish(nil) } }
                ToolbarItem(placement: .navigationBarTrailing) { if isLoading { ProgressView() } }
            }
    }

    struct WebView: UIViewRepresentable {
        let request: WebLoginRequest
        @Binding var isLoading: Bool
        let onCallback: (URL) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(self) }

        func makeUIView(context: Context) -> WKWebView {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let view = WKWebView(frame: .zero, configuration: config)
            view.navigationDelegate = context.coordinator
            if let url = URL(string: request.url) { view.load(URLRequest(url: url)) }
            return view
        }

        func updateUIView(_ uiView: WKWebView, context: Context) {}

        final class Coordinator: NSObject, WKNavigationDelegate {
            let parent: WebView
            private var finished = false
            init(_ parent: WebView) { self.parent = parent }

            func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                         decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
                if let url = action.request.url, parent.request.matches(url) {
                    decisionHandler(.cancel)
                    if !finished {
                        finished = true
                        parent.onCallback(url)
                    }
                    return
                }
                decisionHandler(.allow)
            }

            func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
                parent.isLoading = true
            }

            func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
                parent.isLoading = false
            }

            func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
                parent.isLoading = false
            }

            func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
                parent.isLoading = false
                // przekierowanie na nieistniejący adres zwrotny (np. localhost) kończy się błędem — sprawdź adres
                if let url = (error as NSError).userInfo[NSURLErrorFailingURLErrorKey] as? URL, parent.request.matches(url), !finished {
                    finished = true
                    parent.onCallback(url)
                }
            }
        }
    }
}
