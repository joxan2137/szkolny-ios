//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Żądanie HTTP.
public struct HTTPRequest: Sendable {
    public var method: String
    public var url: URL
    public var headers: [String: String]
    public var body: Data?
    /// Czy automatycznie podążać za przekierowaniami (z obsługą ciasteczek na każdym kroku).
    public var followRedirects: Bool
    public var maxRedirects: Int
    public var timeout: TimeInterval?

    public init(method: String = "GET", url: URL, headers: [String: String] = [:], body: Data? = nil,
                followRedirects: Bool = true, maxRedirects: Int = 20, timeout: TimeInterval? = nil) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.followRedirects = followRedirects
        self.maxRedirects = maxRedirects
        self.timeout = timeout
    }

    /// Żądanie GET z parametrami zapytania.
    public static func get(_ url: String, query: [(String, String)] = [], headers: [String: String] = [:],
                           followRedirects: Bool = true) throws -> HTTPRequest {
        HTTPRequest(method: "GET", url: try HTTPRequest.buildURL(url, query: query), headers: headers,
                    followRedirects: followRedirects)
    }

    /// Żądanie POST z treścią `application/x-www-form-urlencoded`.
    public static func postForm(_ url: String, form: [(String, String)], query: [(String, String)] = [],
                                headers: [String: String] = [:], followRedirects: Bool = true) throws -> HTTPRequest {
        var h = headers
        if h.first(where: { $0.key.lowercased() == "content-type" }) == nil {
            h["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        }
        return HTTPRequest(method: "POST", url: try HTTPRequest.buildURL(url, query: query), headers: h,
                           body: Data(HTTPRequest.formEncode(form).utf8), followRedirects: followRedirects)
    }

    /// Żądanie z treścią JSON (domyślnie POST).
    public static func postJSON(_ url: String, json: JSON, method: String = "POST", query: [(String, String)] = [],
                                headers: [String: String] = [:]) throws -> HTTPRequest {
        var h = headers
        if h.first(where: { $0.key.lowercased() == "content-type" }) == nil {
            h["Content-Type"] = "application/json; charset=UTF-8"
        }
        return HTTPRequest(method: method, url: try HTTPRequest.buildURL(url, query: query), headers: h,
                           body: json.serialized())
    }

    public static func buildURL(_ string: String, query: [(String, String)]) throws -> URL {
        guard var comps = URLComponents(string: string) else { throw ApiError(.invalidUrl, message: string) }
        if !query.isEmpty {
            let existing = comps.percentEncodedQuery.map { $0 + "&" } ?? ""
            comps.percentEncodedQuery = existing + query.map {
                "\(HTTPRequest.percentEncode($0.0))=\(HTTPRequest.percentEncode($0.1))"
            }.joined(separator: "&")
        }
        guard let url = comps.url else { throw ApiError(.invalidUrl, message: string) }
        return url
    }

    /// Kodowanie procentowe zgodne z `application/x-www-form-urlencoded` (spacja → `%20`).
    public static func percentEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    public static func formEncode(_ form: [(String, String)]) -> String {
        form.map { "\(percentEncode($0.0))=\(percentEncode($0.1))" }.joined(separator: "&")
    }
}

/// Odpowiedź HTTP.
public struct HTTPResponse: Sendable {
    public let status: Int
    /// Nagłówki (klucze małymi literami).
    public let headers: [String: String]
    public let body: Data
    /// Adres, z którego pochodzi odpowiedź (po przekierowaniach).
    public let url: URL
    /// Wszystkie adresy odwiedzone podczas przekierowań (łącznie z ostatnim).
    public let redirectChain: [URL]

    public init(status: Int, headers: [String: String], body: Data, url: URL, redirectChain: [URL] = []) {
        self.status = status
        self.headers = headers
        self.body = body
        self.url = url
        self.redirectChain = redirectChain.isEmpty ? [url] : redirectChain
    }

    public func header(_ name: String) -> String? { headers[name.lowercased()] }

    public var location: String? { header("location") }

    public var isSuccess: Bool { (200..<300).contains(status) }
    public var isRedirect: Bool { [301, 302, 303, 307, 308].contains(status) }

    /// Treść jako tekst (UTF-8, z awaryjnym ISO-8859-2 / Windows-1250).
    public var text: String {
        if let s = String(data: body, encoding: .utf8) { return s }
        let cp1250 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncodingCompat(0x0501))
        if let s = String(data: body, encoding: cp1250) { return s }
        if let s = String(data: body, encoding: .isoLatin2) { return s }
        return String(decoding: body, as: UTF8.self)
    }

    public func json() throws -> JSON {
        do {
            return try JSON.parse(body)
        } catch {
            throw ApiError(.invalidResponse, message: "Nieprawidłowa odpowiedź JSON", response: text)
        }
    }
}

/// Windows-1250 bez zależności od CoreFoundation (Linux nie zawsze go udostępnia).
@inline(__always)
func CFStringConvertEncodingToNSStringEncodingCompat(_ cf: UInt32) -> UInt {
    #if canImport(Darwin)
    return CFStringConvertEncodingToNSStringEncoding(cf)
    #else
    return String.Encoding.windowsCP1250.rawValue
    #endif
}

/// Delegat blokujący automatyczne przekierowania — obsługujemy je ręcznie, by zachować ciasteczka.
private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Klient HTTP z własnym słoikiem na ciasteczka i ręczną obsługą przekierowań.
public final class HTTPClient: @unchecked Sendable {
    public static let defaultUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    public var cookies: CookieJar
    public var userAgent: String
    public var timeout: TimeInterval = 30
    /// Opcjonalny logger żądań (np. do ekranu debugowania).
    public var logger: ((String) -> Void)?

    private let session: URLSession
    private let delegate = NoRedirectDelegate()

    public init(cookies: CookieJar = CookieJar(), userAgent: String = HTTPClient.defaultUserAgent) {
        self.cookies = cookies
        self.userAgent = userAgent
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    /// Wysyła żądanie. Przekierowania (jeśli włączone) są obsługiwane ręcznie.
    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var current = request
        var chain: [URL] = []
        var redirects = 0
        while true {
            try Task.checkCancellation()
            let response = try await sendOnce(current)
            chain.append(response.url)
            guard current.followRedirects, response.isRedirect, let location = response.location,
                  let next = URL(string: location, relativeTo: current.url)?.absoluteURL,
                  ["http", "https"].contains(next.scheme?.lowercased() ?? "") else {
                return HTTPResponse(status: response.status, headers: response.headers, body: response.body,
                                    url: response.url, redirectChain: chain)
            }
            redirects += 1
            if redirects > current.maxRedirects {
                throw ApiError(.network, message: "Zbyt wiele przekierowań")
            }
            if response.status == 303 || ((response.status == 301 || response.status == 302) && current.method != "GET" && current.method != "HEAD") {
                current.method = "GET"
                current.body = nil
                current.headers = current.headers.filter { $0.key.lowercased() != "content-type" }
            }
            current.url = next
        }
    }

    private func sendOnce(_ request: HTTPRequest) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.timeoutInterval = request.timeout ?? timeout
        urlRequest.httpShouldHandleCookies = false
        var hasUA = false
        var hasCookie = false
        for (k, v) in request.headers {
            urlRequest.setValue(v, forHTTPHeaderField: k)
            if k.lowercased() == "user-agent" { hasUA = true }
            if k.lowercased() == "cookie" { hasCookie = true }
        }
        if !hasUA { urlRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        if !hasCookie, let cookieHeader = cookies.header(for: request.url) {
            urlRequest.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }
        urlRequest.httpBody = request.body
        logger?("→ \(request.method) \(request.url.absoluteString)")

        let (data, response): (Data, URLResponse) = try await withCheckedThrowingContinuation { cont in
            let task = session.dataTask(with: urlRequest) { data, response, error in
                if let error {
                    cont.resume(throwing: HTTPClient.mapError(error))
                } else if let response {
                    cont.resume(returning: (data ?? Data(), response))
                } else {
                    cont.resume(throwing: ApiError(.network, message: "Brak odpowiedzi serwera"))
                }
            }
            task.resume()
        }
        guard let http = response as? HTTPURLResponse else {
            throw ApiError(.network, message: "Nieprawidłowa odpowiedź serwera")
        }
        var headers: [String: String] = [:]
        var setCookies: [String] = []
        for (k, v) in http.allHeaderFields {
            let key = String(describing: k).lowercased()
            let value = String(describing: v)
            if key == "set-cookie" {
                setCookies.append(value)
            }
            if let existing = headers[key] {
                headers[key] = existing + ", " + value
            } else {
                headers[key] = value
            }
        }
        cookies.store(setCookieHeaders: setCookies, for: request.url)
        logger?("← \(http.statusCode) \(request.url.absoluteString) (\(data.count) B)")
        return HTTPResponse(status: http.statusCode, headers: headers, body: data, url: request.url)
    }

    static func mapError(_ error: Error) -> Error {
        if let e = error as? URLError {
            switch e.code {
            case .timedOut: return ApiError(.timeout, message: "Przekroczono czas oczekiwania na serwer")
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return ApiError(.noInternet, message: "Brak połączenia z internetem")
            case .cancelled: return ApiError(.cancelled, message: "Anulowano")
            case .serverCertificateUntrusted, .secureConnectionFailed, .serverCertificateHasBadDate:
                return ApiError(.network, message: "Błąd bezpiecznego połączenia: \(e.localizedDescription)")
            default: return ApiError(.network, message: e.localizedDescription)
            }
        }
        if error is CancellationError { return ApiError(.cancelled, message: "Anulowano") }
        return ApiError(.network, message: error.localizedDescription)
    }

    // MARK: Skróty

    public func get(_ url: String, query: [(String, String)] = [], headers: [String: String] = [:],
                    followRedirects: Bool = true) async throws -> HTTPResponse {
        try await send(.get(url, query: query, headers: headers, followRedirects: followRedirects))
    }

    public func postForm(_ url: String, form: [(String, String)], query: [(String, String)] = [],
                         headers: [String: String] = [:], followRedirects: Bool = true) async throws -> HTTPResponse {
        try await send(.postForm(url, form: form, query: query, headers: headers, followRedirects: followRedirects))
    }

    public func postJSON(_ url: String, json: JSON, method: String = "POST", query: [(String, String)] = [],
                         headers: [String: String] = [:]) async throws -> HTTPResponse {
        try await send(.postJSON(url, json: json, method: method, query: query, headers: headers))
    }

    /// Pobiera plik do katalogu tymczasowego i zwraca jego adres.
    public func download(_ request: HTTPRequest, fileName: String, to directory: URL? = nil) async throws -> URL {
        let response = try await send(request)
        guard response.isSuccess else {
            throw ApiError(.fileDownload, message: "Nie udało się pobrać pliku (HTTP \(response.status))")
        }
        let dir = directory ?? FileManager.default.temporaryDirectory.appendingPathComponent("attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safeName = fileName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let target = dir.appendingPathComponent(safeName.isEmpty ? "plik" : safeName)
        try? FileManager.default.removeItem(at: target)
        try response.body.write(to: target)
        return target
    }
}
