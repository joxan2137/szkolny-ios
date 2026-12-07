//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Odpowiednik `BuildManager.validateBuild()` z aplikacji na Androida.
// Zgodnie z README oryginału kod odpowiedzialny za zgodność kompilacji z licencją nie może być
// modyfikowany ani usuwany: kompilacja „release” musi pochodzić z opublikowanej rewizji publicznego repozytorium.
//

import Foundation

struct BuildInfo {
    static let shared = BuildInfo()

    /// Wersja aplikacji (`CFBundleShortVersionString`).
    let version: String
    let buildNumber: String
    /// Skrót rewizji git, z której zbudowano aplikację (wpisywany przez skrypt budowania).
    let gitCommit: String?
    /// Adres zdalnego repozytorium (origin).
    let gitRemote: String?
    /// Czy kompilacja zawierała niezatwierdzone zmiany.
    let gitDirty: Bool

    #if DEBUG
    let isDebug = true
    #else
    let isDebug = false
    #endif

    init(bundle: Bundle = .main) {
        let info = bundle.infoDictionary ?? [:]
        version = info["CFBundleShortVersionString"] as? String ?? "?"
        buildNumber = info["CFBundleVersion"] as? String ?? "?"
        gitCommit = (info["SzkolnyGitCommit"] as? String)?.notBlank
        gitRemote = (info["SzkolnyGitRemote"] as? String)?.notBlank
        gitDirty = (info["SzkolnyGitDirty"] as? String) == "1"
    }

    /// Adres repozytorium w postaci `https://github.com/owner/repo`.
    var repositoryURL: URL? {
        guard var remote = gitRemote else { return nil }
        if remote.hasPrefix("git@github.com:") {
            remote = "https://github.com/" + remote.dropFirst("git@github.com:".count)
        }
        if remote.hasSuffix(".git") { remote = String(remote.dropLast(4)) }
        // usuń dane uwierzytelniające z adresu
        if var comps = URLComponents(string: remote) {
            comps.user = nil
            comps.password = nil
            return comps.url
        }
        return URL(string: remote)
    }

    var commitURL: URL? {
        guard let repo = repositoryURL, let gitCommit else { return nil }
        return repo.appendingPathComponent("commit").appendingPathComponent(gitCommit)
    }

    var versionText: String {
        var s = "\(version) (\(buildNumber))"
        if let c = gitCommit { s += " • \(c.prefix(8))" }
        if isDebug { s += " • debug" }
        return s
    }

    enum Validation: Equatable {
        /// Kompilacja debug — jednorazowa informacja.
        case debug
        /// Nieoficjalna, poprawnie opublikowana kompilacja — jednorazowa informacja.
        case validUnofficial
        /// Kompilacja nie spełnia wymogów licencji — korzystanie zablokowane.
        case invalid(String)
        /// Nie udało się sprawdzić (brak internetu) — bez blokady.
        case unknown
    }

    /// Sprawdza, czy kompilacja pochodzi z opublikowanej rewizji publicznego repozytorium.
    func validate() async -> Validation {
        if isDebug { return .debug }
        guard let gitCommit else {
            return .invalid("Nie znaleziono wartości skrótu aktualnej rewizji. Sprawdź konfigurację budowania (skrypt „Embed git info”).")
        }
        guard let repo = repositoryURL, repo.host == "github.com" else {
            return .invalid("Nie znaleziono odniesienia do repozytorium zdalnego. Upewnij się, że korzystasz z publicznego fork'a repozytorium i zweryfikuj konfigurację budowania.")
        }
        if gitDirty {
            return .invalid("Ta kompilacja zawiera zmiany niezatwierdzone do żadnej rewizji. Zapisz oraz opublikuj wszystkie zmiany przed wydaniem wersji „release”.\n\nDla bezpieczeństwa oraz ze względów zgodności z licencją, korzystanie z aplikacji zostało zablokowane.")
        }
        let parts = repo.path.split(separator: "/")
        guard parts.count >= 2 else { return .unknown }
        let api = URL(string: "https://api.github.com/repos/\(parts[0])/\(parts[1])/commits/\(gitCommit)")!
        var request = URLRequest(url: api)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch status {
            case 200: return .validUnofficial
            case 404, 422:
                return .invalid("Posiadasz kompilację aplikacji zawierającą nieopublikowane zmiany. Kompilacja pochodzi z repozytorium:\n\(repo.absoluteString) (\(gitCommit.prefix(8)))\nktóre jest prywatne lub nie zawiera tej rewizji.\n\nDla bezpieczeństwa oraz ze względów zgodności z licencją, korzystanie z aplikacji zostało zablokowane.")
            default: return .unknown
            }
        } catch {
            return .unknown
        }
    }
}

private extension String {
    var notBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}
