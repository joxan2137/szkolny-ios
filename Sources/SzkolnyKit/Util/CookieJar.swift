//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation

/// Pojedyncze ciasteczko HTTP.
public struct Cookie: Codable, Hashable, Sendable {
    public var name: String
    public var value: String
    /// Domena bez wiodącej kropki, małymi literami.
    public var domain: String
    public var path: String
    /// `true`, gdy ciasteczko nie miało atrybutu `Domain` (wysyłane tylko do dokładnie tego hosta).
    public var hostOnly: Bool
    public var expires: Foundation.Date?
    public var secure: Bool

    public init(name: String, value: String, domain: String, path: String = "/", hostOnly: Bool = false,
                expires: Foundation.Date? = nil, secure: Bool = false) {
        self.name = name
        self.value = value
        self.domain = domain.lowercased().trimmingPrefix(".")
        self.path = path.isEmpty ? "/" : path
        self.hostOnly = hostOnly
        self.expires = expires
        self.secure = secure
    }

    public var isExpired: Bool {
        if let expires { return expires < Foundation.Date() }
        return false
    }

    func matches(host: String, path requestPath: String, isSecure: Bool) -> Bool {
        let host = host.lowercased()
        if hostOnly {
            if host != domain { return false }
        } else if host != domain && !host.hasSuffix("." + domain) {
            return false
        }
        if secure && !isSecure { return false }
        let p = requestPath.isEmpty ? "/" : requestPath
        if path != "/" && !(p == path || p.hasPrefix(path.hasSuffix("/") ? path : path + "/")) { return false }
        return !isExpired
    }
}

extension String {
    func trimmingPrefix(_ prefix: String) -> String {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : self
    }
}

/// Prosty, serializowalny słoik na ciasteczka — niezależny od `HTTPCookieStorage`,
/// dzięki czemu sesje e-dzienników można zapisywać razem z danymi logowania.
public final class CookieJar: Codable, @unchecked Sendable {
    private var storage: [Cookie]
    private let lock = NSLock()

    public init(cookies: [Cookie] = []) {
        self.storage = cookies
    }

    enum CodingKeys: String, CodingKey { case cookies }

    public required init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        storage = try c.decodeIfPresent([Cookie].self, forKey: .cookies) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(cookies, forKey: .cookies)
    }

    public var cookies: [Cookie] {
        lock.lock(); defer { lock.unlock() }
        return storage.filter { !$0.isExpired }
    }

    /// Ustawia (lub zastępuje) ciasteczko.
    public func set(_ cookie: Cookie) {
        lock.lock(); defer { lock.unlock() }
        storage.removeAll { $0.name == cookie.name && $0.domain == cookie.domain && $0.path == cookie.path }
        if !cookie.isExpired {
            storage.append(cookie)
        }
    }

    public func set(name: String, value: String, domain: String, path: String = "/") {
        set(Cookie(name: name, value: value, domain: domain, path: path))
    }

    /// Wartość ciasteczka o podanej nazwie (opcjonalnie dla danej domeny / jej poddomen).
    public func get(_ name: String, domain: String? = nil) -> String? {
        cookies.last { c in
            c.name == name && (domain == nil || c.domain == domain!.lowercased().trimmingPrefix(".")
                               || domain!.lowercased().hasSuffix("." + c.domain))
        }?.value
    }

    public func remove(name: String, domain: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        storage.removeAll { $0.name == name && (domain == nil || $0.domain == domain!.lowercased().trimmingPrefix(".")) }
    }

    /// Usuwa ciasteczka danej domeny i jej poddomen.
    public func clear(domain: String) {
        let d = domain.lowercased().trimmingPrefix(".")
        lock.lock(); defer { lock.unlock() }
        storage.removeAll { $0.domain == d || $0.domain.hasSuffix("." + d) }
    }

    public func clearAll() {
        lock.lock(); defer { lock.unlock() }
        storage.removeAll()
    }

    /// Wartość nagłówka `Cookie` dla danego adresu.
    public func header(for url: URL) -> String? {
        guard let host = url.host else { return nil }
        let isSecure = url.scheme?.lowercased() == "https"
        let path = url.path
        let matching = cookies.filter { $0.matches(host: host, path: path, isSecure: isSecure) }
            .sorted { $0.path.count > $1.path.count }
        guard !matching.isEmpty else { return nil }
        return matching.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    /// Przetwarza nagłówki `Set-Cookie` z odpowiedzi.
    public func store(setCookieHeaders headers: [String], for url: URL) {
        for header in headers {
            for single in CookieJar.splitSetCookie(header) {
                if let cookie = CookieJar.parse(setCookie: single, url: url) {
                    if cookie.isExpired {
                        remove(name: cookie.name, domain: cookie.domain)
                    } else {
                        set(cookie)
                    }
                }
            }
        }
    }

    /// Rozdziela nagłówek `Set-Cookie` sklejony przecinkami (tak robi `HTTPURLResponse`).
    static func splitSetCookie(_ header: String) -> [String] {
        var result: [String] = []
        var current = ""
        let chars = Array(header)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "," {
                // przecinek rozdziela ciasteczka tylko, gdy dalej jest `nazwa=` (a nie np. data w Expires)
                var j = i + 1
                while j < chars.count && chars[j] == " " { j += 1 }
                var k = j
                while k < chars.count && chars[k] != "=" && chars[k] != ";" && chars[k] != "," && chars[k] != " " { k += 1 }
                if k < chars.count && chars[k] == "=" && k > j {
                    result.append(current)
                    current = ""
                    i = j
                    continue
                }
            }
            current.append(ch)
            i += 1
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { result.append(current) }
        return result.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func parse(setCookie: String, url: URL) -> Cookie? {
        let parts = setCookie.split(separator: ";", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard let first = parts.first, let eq = first.firstIndex(of: "=") else { return nil }
        let name = String(first[..<eq]).trimmingCharacters(in: .whitespaces)
        var value = String(first[first.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
            value = String(value.dropFirst().dropLast())
        }
        guard !name.isEmpty else { return nil }
        var domain = url.host?.lowercased() ?? ""
        var hostOnly = true
        var path = "/"
        var expires: Foundation.Date?
        var secure = false
        for attr in parts.dropFirst() {
            let kv = attr.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            let key = kv[0].lowercased()
            let val = kv.count > 1 ? kv[1] : ""
            switch key {
            case "domain":
                if !val.isEmpty {
                    domain = val.lowercased().trimmingPrefix(".")
                    hostOnly = false
                }
            case "path":
                if val.hasPrefix("/") { path = val }
            case "max-age":
                if let s = Int(val) {
                    expires = Foundation.Date(timeIntervalSinceNow: TimeInterval(s))
                }
            case "expires":
                if expires == nil { expires = CookieJar.parseHttpDate(val) }
            case "secure":
                secure = true
            default: break
            }
        }
        return Cookie(name: name, value: value, domain: domain, path: path, hostOnly: hostOnly, expires: expires, secure: secure)
    }

    static func parseHttpDate(_ s: String) -> Foundation.Date? {
        let formats = ["EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, dd-MMM-yyyy HH:mm:ss zzz", "EEE, dd-MMM-yy HH:mm:ss zzz",
                       "EEEE, dd-MMM-yy HH:mm:ss zzz", "EEE MMM d HH:mm:ss yyyy"]
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        for format in formats {
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }
}
