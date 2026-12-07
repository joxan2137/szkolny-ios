//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Tokenizer HTML/XML działający na bajtach UTF-8 (wszystkie znaki składni są ASCII), w przybliżeniu
// zgodny z HTML5 / Jsoup: znaczniki, atrybuty (w cudzysłowach, bez, bez wartości), komentarze, DOCTYPE,
// CDATA, encje oraz elementy z surową treścią (`script`, `style`, `textarea`, `title`…).
//

struct HTMLTokenizer {
    enum Token {
        case startTag(name: String, attributes: [HTMLAttribute], selfClosing: Bool)
        case endTag(name: String)
        case text(String)
        case cdata(String)
        /// `bogus` — komentarz „awaryjny” (`<?…>`, `<!…>`); w XML z `<?…?>` powstaje deklaracja.
        case comment(String, bogus: Bool)
        case doctype(name: String, publicId: String, systemId: String)
        case eof
    }

    private enum RawState {
        case none
        /// Tekst bez encji do `</nazwa` (script, style, xmp, iframe, noembed, noframes).
        case rawText([UInt8])
        /// Tekst z encjami do `</nazwa` (title, textarea).
        case rcdata([UInt8])
        /// Wszystko do końca dokumentu.
        case plaintext
    }

    private enum MarkupResult {
        case token(Token)
        /// Konstrukcja pominięta (np. `</>` albo znacznik urwany końcem dokumentu).
        case skip
        /// `<` jest zwykłym znakiem tekstu.
        case literal
    }

    private let b: [UInt8]
    private let n: Int
    private var pos = 0
    private let xml: Bool
    private var raw: RawState = .none

    init(_ input: String, xml: Bool) {
        b = Array(input.utf8)
        n = b.count
        self.xml = xml
    }

    // MARK: - Strumień tokenów

    mutating func next() -> Token {
        switch raw {
        case .none:
            break
        case .plaintext:
            raw = .none
            guard pos < n else { return .eof }
            let text = string(pos, n)
            pos = n
            return .text(text)
        case .rawText(let name), .rcdata(let name):
            var decode = false
            if case .rcdata = raw { decode = true }
            raw = .none
            let end = rawTextEnd(name, from: pos)
            if end > pos {
                let text = decode ? decoded(pos, end, inAttribute: false) : string(pos, end)
                pos = end
                return .text(text)
            }
        }
        while pos < n {
            if b[pos] == lt {
                switch readMarkup() {
                case .token(let token): return token
                case .skip: continue
                case .literal: break
                }
            }
            return .text(readText())
        }
        return .eof
    }

    // MARK: - Tekst

    private func isMarkupStart(_ i: Int) -> Bool {
        guard i + 1 < n else { return false }
        let c = b[i + 1]
        return isLetter(c) || c == UInt8(ascii: "!") || c == UInt8(ascii: "?") || (c == slash && i + 2 < n)
    }

    /// Tekst do następnego znacznika (pierwszy bajt zawsze jest pobierany — także dosłowny `<`).
    private mutating func readText() -> String {
        let start = pos
        var out: [UInt8]?
        var run = pos
        pos += 1
        if b[start] == amp {
            pos = start
        }
        while pos < n {
            let c = b[pos]
            if c == lt, pos > start, isMarkupStart(pos) { break }
            if c == amp, let reference = HTMLEntities.reference(in: b, at: pos, end: n, inAttribute: false) {
                var bytes = out ?? []
                bytes.append(contentsOf: b[run..<pos])
                HTMLEntities.appendUTF8(reference.scalar, to: &bytes)
                out = bytes
                pos = reference.next
                run = pos
                continue
            }
            pos += 1
        }
        guard var bytes = out else { return string(start, pos) }
        bytes.append(contentsOf: b[run..<pos])
        return String(decoding: bytes, as: UTF8.self)
    }

    // MARK: - Znaczniki

    private mutating func readMarkup() -> MarkupResult {
        guard pos + 1 < n else { return .literal }
        let c = b[pos + 1]
        if c == UInt8(ascii: "!") {
            if matches("<!--", at: pos) { return .token(readComment()) }
            if matchesIgnoringCase("<!doctype", at: pos) { return .token(readDoctype()) }
            if matches("<![CDATA[", at: pos) {
                let start = pos + 9
                let end = find("]]>", from: start) ?? n
                pos = min(end + 3, n)
                return .token(.cdata(string(start, end)))
            }
            return .token(readBogusComment(from: pos + 2))
        }
        if c == slash {
            guard pos + 2 < n else { return .literal }
            let d = b[pos + 2]
            if isLetter(d) { return readEndTag() }
            if d == gt {
                pos += 3
                return .skip
            }
            return .token(readBogusComment(from: pos + 2))
        }
        if c == UInt8(ascii: "?") {
            return .token(readBogusComment(from: pos + 1))
        }
        if isLetter(c) { return readStartTag() }
        return .literal
    }

    private mutating func readComment() -> Token {
        let start = pos + 4
        if start < n, b[start] == gt {
            pos = start + 1
            return .comment("", bogus: false)
        }
        if start + 1 < n, b[start] == dash, b[start + 1] == gt {
            pos = start + 2
            return .comment("", bogus: false)
        }
        var i = start
        while i < n {
            if b[i] == dash, i + 2 < n, b[i + 1] == dash {
                if b[i + 2] == gt {
                    pos = i + 3
                    return .comment(string(start, i), bogus: false)
                }
                if b[i + 2] == UInt8(ascii: "!"), i + 3 < n, b[i + 3] == gt {
                    pos = i + 4
                    return .comment(string(start, i), bogus: false)
                }
            }
            i += 1
        }
        pos = n
        return .comment(string(start, n), bogus: false)
    }

    private mutating func readBogusComment(from start: Int) -> Token {
        var end = start
        while end < n, b[end] != gt { end += 1 }
        pos = min(end + 1, n)
        return .comment(string(start, end), bogus: true)
    }

    private mutating func readDoctype() -> Token {
        let start = pos + 9
        var end = start
        while end < n, b[end] != gt { end += 1 }
        pos = min(end + 1, n)
        // nazwa, potem opcjonalnie PUBLIC "…" "…" / SYSTEM "…"
        var i = start
        skipWhitespace(&i, end)
        let nameStart = i
        while i < end, !isWhitespace(b[i]) { i += 1 }
        let name = xml ? string(nameStart, i) : lowercased(nameStart, i)
        skipWhitespace(&i, end)
        var publicId = ""
        var systemId = ""
        if matchesIgnoringCase("public", at: i) {
            i += 6
            publicId = quotedString(&i, end) ?? ""
            systemId = quotedString(&i, end) ?? ""
        } else if matchesIgnoringCase("system", at: i) {
            i += 6
            systemId = quotedString(&i, end) ?? ""
        }
        return .doctype(name: name, publicId: publicId, systemId: systemId)
    }

    /// Tekst w cudzysłowie (identyfikatory w DOCTYPE).
    private func quotedString(_ i: inout Int, _ end: Int) -> String? {
        skipWhitespace(&i, end)
        guard i < end, b[i] == quote || b[i] == apostrophe else { return nil }
        let q = b[i]
        let start = i + 1
        var e = start
        while e < end, b[e] != q { e += 1 }
        i = min(e + 1, end)
        return string(start, e)
    }

    private mutating func readStartTag() -> MarkupResult {
        var i = pos + 1
        let nameStart = i
        while i < n, !isWhitespace(b[i]), b[i] != slash, b[i] != gt { i += 1 }
        let name = xml ? string(nameStart, i) : lowercased(nameStart, i)
        guard let tag = readAttributes(from: i) else {
            // znacznik urwany końcem dokumentu — pomijany (jak w HTML5)
            pos = n
            return .skip
        }
        pos = tag.end
        let selfClosing = tag.selfClosing
        let attributes = tag.attributes
        if !xml && !selfClosing {
            switch name {
            case "script", "style", "xmp", "iframe", "noembed", "noframes": raw = .rawText(Array(name.utf8))
            case "title", "textarea": raw = .rcdata(Array(name.utf8))
            case "plaintext": raw = .plaintext
            default: break
            }
        }
        return .token(.startTag(name: name, attributes: attributes, selfClosing: selfClosing))
    }

    private mutating func readEndTag() -> MarkupResult {
        var i = pos + 2
        let nameStart = i
        while i < n, !isWhitespace(b[i]), b[i] != slash, b[i] != gt { i += 1 }
        let name = xml ? string(nameStart, i) : lowercased(nameStart, i)
        // atrybuty znacznika zamykającego są ignorowane
        guard let tag = readAttributes(from: i) else {
            pos = n
            return .skip
        }
        pos = tag.end
        return .token(.endTag(name: name))
    }

    /// Atrybuty od pozycji `i` do `>` włącznie. `nil`, gdy dokument kończy się wewnątrz znacznika.
    private func readAttributes(from start: Int) -> (attributes: [HTMLAttribute], selfClosing: Bool, end: Int)? {
        var attributes: [HTMLAttribute] = []
        var i = start
        while true {
            skipWhitespace(&i, n)
            guard i < n else { return nil }
            if b[i] == gt {
                return (attributes, false, i + 1)
            }
            if b[i] == slash {
                if i + 1 < n, b[i + 1] == gt { return (attributes, true, i + 2) }
                i += 1
                continue
            }
            // nazwa (pierwszy znak może być `=`)
            let nameStart = i
            i += 1
            while i < n, !isWhitespace(b[i]), b[i] != slash, b[i] != gt, b[i] != equals { i += 1 }
            let name = xml ? string(nameStart, i) : lowercased(nameStart, i)
            var j = i
            skipWhitespace(&j, n)
            var value: String?
            if j < n, b[j] == equals {
                j += 1
                skipWhitespace(&j, n)
                guard j < n else { return nil }
                if b[j] == quote || b[j] == apostrophe {
                    let q = b[j]
                    let valueStart = j + 1
                    var valueEnd = valueStart
                    while valueEnd < n, b[valueEnd] != q { valueEnd += 1 }
                    guard valueEnd < n else { return nil }
                    value = decoded(valueStart, valueEnd, inAttribute: true)
                    i = valueEnd + 1
                } else {
                    let valueStart = j
                    var valueEnd = j
                    while valueEnd < n, !isWhitespace(b[valueEnd]), b[valueEnd] != gt { valueEnd += 1 }
                    value = decoded(valueStart, valueEnd, inAttribute: true)
                    i = valueEnd
                }
            }
            // powtórzony atrybut — liczy się pierwszy
            if !attributes.contains(where: { $0.name == name }) {
                attributes.append(HTMLAttribute(name: name, value: value))
            }
        }
    }

    // MARK: - Surowy tekst

    /// Pozycja `</nazwa` (bez rozróżniania wielkości liter, z białym znakiem, `/` lub `>` po nazwie) albo koniec.
    private func rawTextEnd(_ name: [UInt8], from start: Int) -> Int {
        var i = start
        while i + 1 < n {
            if b[i] == lt, b[i + 1] == slash {
                let k = i + 2
                if k + name.count < n {
                    var same = true
                    for (offset, c) in name.enumerated() where b[k + offset] | 0x20 != c | 0x20 {
                        same = false
                        break
                    }
                    let after = b[k + name.count]
                    if same, isWhitespace(after) || after == slash || after == gt { return i }
                }
            }
            i += 1
        }
        return n
    }

    // MARK: - Pomocnicze

    private let lt = UInt8(ascii: "<")
    private let gt = UInt8(ascii: ">")
    private let slash = UInt8(ascii: "/")
    private let amp = UInt8(ascii: "&")
    private let equals = UInt8(ascii: "=")
    private let quote = UInt8(ascii: "\"")
    private let apostrophe = UInt8(ascii: "'")
    private let dash = UInt8(ascii: "-")

    private func isWhitespace(_ c: UInt8) -> Bool { HTMLTextBuilder.isWhitespace(c) }
    private func isLetter(_ c: UInt8) -> Bool { (c | 0x20) >= 0x61 && (c | 0x20) <= 0x7A }

    private func skipWhitespace(_ i: inout Int, _ end: Int) {
        while i < end, isWhitespace(b[i]) { i += 1 }
    }

    private func string(_ start: Int, _ end: Int) -> String {
        String(decoding: b[start..<max(start, end)], as: UTF8.self)
    }

    private func lowercased(_ start: Int, _ end: Int) -> String {
        var bytes = Array(b[start..<max(start, end)])
        for k in bytes.indices where bytes[k] >= 0x41 && bytes[k] <= 0x5A { bytes[k] |= 0x20 }
        return String(decoding: bytes, as: UTF8.self)
    }

    private func decoded(_ start: Int, _ end: Int, inAttribute: Bool) -> String {
        guard b[start..<end].contains(amp) else { return string(start, end) }
        return String(decoding: HTMLEntities.decode(b, start, end, inAttribute: inAttribute), as: UTF8.self)
    }

    private func matches(_ literal: StaticString, at i: Int) -> Bool {
        let count = literal.utf8CodeUnitCount
        guard i + count <= n else { return false }
        return literal.withUTF8Buffer { buffer in
            for k in 0..<count where b[i + k] != buffer[k] { return false }
            return true
        }
    }

    private func matchesIgnoringCase(_ literal: StaticString, at i: Int) -> Bool {
        let count = literal.utf8CodeUnitCount
        guard i + count <= n else { return false }
        return literal.withUTF8Buffer { buffer in
            for k in 0..<count where b[i + k] | 0x20 != buffer[k] | 0x20 { return false }
            return true
        }
    }

    private func find(_ literal: StaticString, from start: Int) -> Int? {
        var i = start
        while i < n {
            if matches(literal, at: i) { return i }
            i += 1
        }
        return nil
    }
}
