//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Selektory CSS dla `HTMLDocument` (składnia i semantyka jak w Jsoup):
// `*`, `tag`, `#id`, `.klasa`, `[attr]`, `[attr=v]`, `[attr!=v]`, `[attr^=v]`, `[attr$=v]`, `[attr*=v]`, `[attr~=regex]`,
// `[^prefiks]`, selektory złożone, kombinatory ` `, `>`, `+`, `~`, grupy `,` oraz pseudoklasy
// `:eq(n)`, `:lt(n)`, `:gt(n)`, `:has(sel)`, `:not(sel)`, `:contains(tekst)`, `:containsOwn(tekst)`,
// `:containsData(tekst)`, `:matches(regex)`, `:matchesOwn(regex)`, `:first-child`, `:last-child`, `:only-child`,
// `:nth-child(an+b)`, `:nth-last-child`, `:first-of-type`, `:last-of-type`, `:only-of-type`, `:nth-of-type`,
// `:nth-last-of-type`, `:empty`, `:root`.
//

import Foundation

/// Błąd składni selektora CSS.
public struct HTMLSelectorError: Error, CustomStringConvertible, Sendable {
    public let query: String
    public let message: String

    public var description: String { "Niepoprawny selektor „\(query)”: \(message)" }
}

/// Skompilowany selektor CSS.
///
/// Wyszukiwanie obejmuje element, od którego się zaczyna, i jego potomków; kombinatory nie wychodzą poza ten
/// element (jak w Jsoup). `:eq(n)`, `:lt(n)`, `:gt(n)` porównują indeks elementu wśród elementów rodzeństwa.
public struct HTMLSelector {
    let alternatives: [Complex]
    public let query: String

    public init(_ query: String) throws {
        self.query = query
        var parser = Parser(query)
        alternatives = try parser.parseGroup(relative: false)
    }

    /// Elementy pasujące do selektora w poddrzewie `root` (w kolejności dokumentu, bez powtórzeń).
    public func select(in root: HTMLElement) -> [HTMLElement] {
        var result: [HTMLElement] = []
        root.forEachElement { element in
            if matches(element, root: root) { result.append(element) }
        }
        return result
    }

    /// Pierwszy pasujący element w poddrzewie `root`.
    public func selectFirst(in root: HTMLElement) -> HTMLElement? {
        var found: HTMLElement?
        root.forEachElementWhile { element in
            if matches(element, root: root) { found = element }
            return found == nil
        }
        return found
    }

    /// Czy element pasuje do selektora (przy wyszukiwaniu od `root`).
    public func matches(_ element: HTMLElement, root: HTMLElement) -> Bool {
        alternatives.contains { $0.matches(element, root: root) }
    }
}

// MARK: - Model

extension HTMLSelector {
    enum Combinator {
        /// ` ` — potomek
        case descendant
        /// `>` — dziecko
        case child
        /// `+` — bezpośrednio następne rodzeństwo
        case adjacent
        /// `~` — dowolne następne rodzeństwo
        case sibling
    }

    enum AttributeOperator {
        case equals, notEquals, prefix, suffix, contains
        case regex(NSRegularExpression)
    }

    enum Simple {
        case any
        case tag(String)
        case id(String)
        case className(String)
        case attributeExists(String)
        case attributePrefix(String)
        case attribute(String, AttributeOperator, String)
        case indexEquals(Int), indexLessThan(Int), indexGreaterThan(Int)
        case has([Complex])
        case not([Complex])
        case contains(String), containsOwn(String), containsData(String)
        case matchesText(NSRegularExpression), matchesOwnText(NSRegularExpression)
        case nth(a: Int, b: Int, fromEnd: Bool, ofType: Bool)
        case onlyChild, onlyOfType, empty, root
    }

    /// Selektor złożony: sekwencje prostych selektorów połączone kombinatorami.
    struct Complex {
        var compounds: [[Simple]]
        /// `combinators[i]` łączy `compounds[i]` z `compounds[i + 1]`.
        var combinators: [Combinator]
        /// Kombinator wiodący w selektorze względnym (`:has(> td)`) — względem elementu-korzenia.
        var leading: Combinator?

        func matches(_ element: HTMLElement, root: HTMLElement) -> Bool {
            match(compounds.count - 1, element, root)
        }

        private func match(_ index: Int, _ element: HTMLElement, _ root: HTMLElement) -> Bool {
            guard !(element is HTMLDocument), compounds[index].allSatisfy({ $0.matches(element, root: root) }) else {
                return false
            }
            if index == 0 {
                guard let leading else { return true }
                return Self.related(element, to: root, by: leading)
            }
            // kombinatory nie wychodzą poza element, od którego zaczęto wyszukiwanie
            if element === root { return false }
            switch combinators[index - 1] {
            case .descendant:
                var ancestor = element.parent
                while let candidate = ancestor {
                    if match(index - 1, candidate, root) { return true }
                    if candidate === root { break }
                    ancestor = candidate.parent
                }
                return false
            case .child:
                guard let parent = element.parent else { return false }
                return match(index - 1, parent, root)
            case .adjacent:
                guard let previous = element.previousElementSibling else { return false }
                return match(index - 1, previous, root)
            case .sibling:
                guard let parent = element.parent else { return false }
                for sibling in parent.children {
                    if sibling === element { break }
                    if match(index - 1, sibling, root) { return true }
                }
                return false
            }
        }

        private static func related(_ element: HTMLElement, to root: HTMLElement, by combinator: Combinator) -> Bool {
            guard element !== root else { return false }
            switch combinator {
            case .descendant:
                var ancestor = element.parent
                while let candidate = ancestor {
                    if candidate === root { return true }
                    ancestor = candidate.parent
                }
                return false
            case .child:
                return element.parent === root
            case .adjacent:
                return element.previousElementSibling === root
            case .sibling:
                guard let parent = element.parent, root.parent === parent else { return false }
                return root.elementSiblingIndex < element.elementSiblingIndex
            }
        }
    }
}

extension HTMLSelector.Simple {
    func matches(_ element: HTMLElement, root: HTMLElement) -> Bool {
        switch self {
        case .any:
            return true
        case .tag(let name):
            return element.normalName == name
        case .id(let id):
            return element.id == id
        case .className(let name):
            return element.hasClass(name)
        case .attributeExists(let name):
            return element.hasAttr(name)
        case .attributePrefix(let prefix):
            return element.attributes.contains { $0.name.lowercased().hasPrefix(prefix) }
        case .attribute(let name, let op, let value):
            if case .notEquals = op {
                return element.attr(name).lowercased() != value
            }
            guard element.hasAttr(name) else { return false }
            let actual = element.attr(name)
            switch op {
            case .equals:
                return actual.trimmingCharacters(in: .whitespaces).lowercased() == value
            case .notEquals:
                return true
            case .prefix:
                return actual.lowercased().hasPrefix(value)
            case .suffix:
                return actual.lowercased().hasSuffix(value)
            case .contains:
                return value.isEmpty || actual.lowercased().contains(value)
            case .regex(let regex):
                return regex.firstMatch(in: actual, range: NSRange(actual.startIndex..., in: actual)) != nil
            }
        case .indexEquals(let index):
            return element.elementSiblingIndex == index
        case .indexLessThan(let index):
            return element !== root && element.elementSiblingIndex < index
        case .indexGreaterThan(let index):
            return element.elementSiblingIndex > index
        case .has(let selectors):
            var found = false
            element.forEachElementWhile { descendant in
                if descendant !== element, selectors.contains(where: { $0.matches(descendant, root: element) }) {
                    found = true
                }
                return !found
            }
            return found
        case .not(let selectors):
            return !selectors.contains { $0.matches(element, root: root) }
        case .contains(let text):
            return element.text.lowercased().contains(text)
        case .containsOwn(let text):
            return element.ownText.lowercased().contains(text)
        case .containsData(let text):
            return element.data.lowercased().contains(text)
        case .matchesText(let regex):
            let text = element.text
            return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        case .matchesOwnText(let regex):
            let text = element.ownText
            return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        case .nth(let a, let b, let fromEnd, let ofType):
            guard let parent = element.parent, !(parent is HTMLDocument) else { return false }
            let siblings = ofType ? parent.children.filter { $0.normalName == element.normalName } : parent.children
            guard let index = siblings.firstIndex(where: { $0 === element }) else { return false }
            let position = fromEnd ? siblings.count - index : index + 1
            if a == 0 { return position == b }
            return (position - b) * a >= 0 && (position - b) % a == 0
        case .onlyChild:
            guard let parent = element.parent, !(parent is HTMLDocument) else { return false }
            return parent.children.count == 1
        case .onlyOfType:
            guard let parent = element.parent, !(parent is HTMLDocument) else { return false }
            return parent.children.filter { $0.normalName == element.normalName }.count == 1
        case .empty:
            for node in element.childNodes {
                if let text = node as? HTMLTextNode {
                    if !text.isBlank { return false }
                } else if !(node is HTMLCommentNode || node is HTMLDocumentTypeNode) {
                    return false
                }
            }
            return true
        case .root:
            let top = root is HTMLDocument ? root.children.first : root
            return element === top
        }
    }
}

// MARK: - Parser

extension HTMLSelector {
    struct Parser {
        private let query: String
        private let chars: [Character]
        private var i = 0

        init(_ query: String) {
            self.query = query
            self.chars = Array(query)
        }

        private var atEnd: Bool { i >= chars.count }
        private var peek: Character? { i < chars.count ? chars[i] : nil }

        private func error(_ message: String) -> HTMLSelectorError {
            HTMLSelectorError(query: query, message: message)
        }

        @discardableResult
        private mutating func skipWhitespace() -> Bool {
            let start = i
            while let c = peek, c.isWhitespace { i += 1 }
            return i > start
        }

        mutating func parseGroup(relative: Bool) throws -> [Complex] {
            var result: [Complex] = []
            repeat {
                skipWhitespace()
                result.append(try parseComplex(relative: relative))
                skipWhitespace()
                if peek == "," {
                    i += 1
                    continue
                }
                break
            } while true
            guard atEnd else { throw error("nieoczekiwany znak „\(chars[i])”") }
            return result
        }

        private mutating func parseComplex(relative: Bool) throws -> Complex {
            var leading: Combinator?
            if relative, let c = peek, let combinator = Self.combinator(c) {
                leading = combinator
                i += 1
                skipWhitespace()
            }
            var compounds = [try parseCompound()]
            var combinators: [Combinator] = []
            while true {
                let hadWhitespace = skipWhitespace()
                guard let c = peek, c != "," else { break }
                var combinator = Combinator.descendant
                if let explicit = Self.combinator(c) {
                    combinator = explicit
                    i += 1
                    skipWhitespace()
                } else if !hadWhitespace {
                    throw error("nieoczekiwany znak „\(c)”")
                }
                combinators.append(combinator)
                compounds.append(try parseCompound())
            }
            return Complex(compounds: compounds, combinators: combinators, leading: leading)
        }

        private static func combinator(_ c: Character) -> Combinator? {
            switch c {
            case ">": return .child
            case "+": return .adjacent
            case "~": return .sibling
            default: return nil
            }
        }

        private mutating func parseCompound() throws -> [Simple] {
            var parts: [Simple] = []
            if peek == "*" {
                i += 1
                parts.append(.any)
            } else if let c = peek, Self.isIdentifierCharacter(c) || c == "\\" {
                let name = try identifier(allowNamespace: true)
                parts.append(.tag(name.lowercased()))
            }
            loop: while let c = peek {
                switch c {
                case "#":
                    i += 1
                    parts.append(.id(try identifier()))
                case ".":
                    i += 1
                    parts.append(.className(try identifier()))
                case "[":
                    i += 1
                    parts.append(try attribute())
                case ":":
                    i += 1
                    parts.append(try pseudo())
                default:
                    break loop
                }
            }
            guard !parts.isEmpty else {
                throw error(atEnd ? "brak selektora" : "nieoczekiwany znak „\(chars[i])”")
            }
            return parts
        }

        private static func isIdentifierCharacter(_ c: Character) -> Bool {
            c.isLetter || c.isNumber || c == "-" || c == "_" || !c.isASCII
        }

        private mutating func identifier(allowNamespace: Bool = false) throws -> String {
            var result = ""
            while let c = peek {
                if c == "\\" {
                    i += 1
                    guard let escaped = peek else { break }
                    result.append(escaped)
                    i += 1
                } else if Self.isIdentifierCharacter(c) {
                    result.append(c)
                    i += 1
                } else if allowNamespace && c == "|" {
                    // `ns|tag` → `ns:tag`
                    result.append(":")
                    i += 1
                } else {
                    break
                }
            }
            guard !result.isEmpty else { throw error("oczekiwano identyfikatora") }
            return result
        }

        /// `[nazwa]`, `[nazwa op wartość]`, `[^prefiks]` (bez `[` — już pobrany).
        private mutating func attribute() throws -> Simple {
            skipWhitespace()
            var prefixMatch = false
            if peek == "^" {
                prefixMatch = true
                i += 1
            }
            var name = ""
            while let c = peek, !c.isWhitespace, !"=!^$*~]".contains(c) {
                name.append(c)
                i += 1
            }
            guard !name.isEmpty else { throw error("brak nazwy atrybutu") }
            let key = name.lowercased()
            skipWhitespace()
            if peek == "]" {
                i += 1
                return prefixMatch ? .attributePrefix(key) : .attributeExists(key)
            }
            guard !prefixMatch else { throw error("oczekiwano „]”") }
            // operator: `=` albo jeden znak z `!^$*~` i `=` (wartość może zaczynać się od `^`, np. `[a~=^x]`)
            var op = ""
            if let c = peek, "!^$*~".contains(c) {
                op.append(c)
                i += 1
            }
            if peek == "=" {
                op.append("=")
                i += 1
            }
            skipWhitespace()
            var value = ""
            var quoted = false
            if let q = peek, q == "\"" || q == "'" {
                quoted = true
                i += 1
                while let c = peek, c != q {
                    if c == "\\", i + 1 < chars.count {
                        i += 1
                    }
                    value.append(chars[i])
                    i += 1
                }
                guard peek == q else { throw error("niezamknięty cudzysłów") }
                i += 1
                skipWhitespace()
            } else {
                while let c = peek, c != "]" {
                    value.append(c)
                    i += 1
                }
                value = value.trimmingCharacters(in: .whitespaces)
            }
            guard peek == "]" else { throw error("oczekiwano „]”") }
            i += 1
            if !quoted && value.isEmpty { throw error("brak wartości atrybutu") }
            let lowered = value.lowercased()
            switch op {
            case "=": return .attribute(key, .equals, quoted ? lowered : lowered.trimmingCharacters(in: .whitespaces))
            case "!=": return .attribute(key, .notEquals, lowered)
            case "^=": return .attribute(key, .prefix, lowered)
            case "$=": return .attribute(key, .suffix, lowered)
            case "*=": return .attribute(key, .contains, lowered)
            case "~=": return .attribute(key, .regex(try regex(value)), value)
            default: throw error("nieznany operator „\(op)”")
            }
        }

        private mutating func pseudo() throws -> Simple {
            guard peek != ":" else { throw error("pseudoelementy nie są obsługiwane") }
            var name = ""
            while let c = peek, c.isLetter || c == "-" {
                name.append(c)
                i += 1
            }
            name = name.lowercased()
            var argument: String?
            if peek == "(" { argument = try balancedArgument() }
            func required() throws -> String {
                guard let argument else { throw error(":\(name) wymaga argumentu") }
                return argument
            }
            func index() throws -> Int {
                guard let value = Int(try required().trimmingCharacters(in: .whitespaces)) else {
                    throw error(":\(name) wymaga liczby")
                }
                return value
            }
            switch name {
            case "eq": return .indexEquals(try index())
            case "lt": return .indexLessThan(try index())
            case "gt": return .indexGreaterThan(try index())
            case "has":
                var parser = Parser(try required())
                return .has(try parser.parseGroup(relative: true))
            case "not":
                var parser = Parser(try required())
                return .not(try parser.parseGroup(relative: false))
            case "contains": return .contains(Self.searchText(try required()))
            case "containsown": return .containsOwn(Self.searchText(try required()))
            case "containsdata": return .containsData(Self.searchText(try required()))
            case "matches": return .matchesText(try regex(try required()))
            case "matchesown": return .matchesOwnText(try regex(try required()))
            case "first-child": return .nth(a: 0, b: 1, fromEnd: false, ofType: false)
            case "last-child": return .nth(a: 0, b: 1, fromEnd: true, ofType: false)
            case "first-of-type": return .nth(a: 0, b: 1, fromEnd: false, ofType: true)
            case "last-of-type": return .nth(a: 0, b: 1, fromEnd: true, ofType: true)
            case "only-child": return .onlyChild
            case "only-of-type": return .onlyOfType
            case "empty": return .empty
            case "root": return .root
            case "nth-child", "nth-last-child", "nth-of-type", "nth-last-of-type":
                let (a, b) = try nth(try required())
                return .nth(a: a, b: b, fromEnd: name.contains("last"), ofType: name.hasSuffix("of-type"))
            default:
                throw error("nieznana pseudoklasa „:\(name)”")
            }
        }

        /// Zawartość nawiasów (z uwzględnieniem zagnieżdżeń i cudzysłowów), bez nawiasów.
        private mutating func balancedArgument() throws -> String {
            i += 1 // „(”
            var depth = 1
            var quote: Character?
            var result = ""
            while let c = peek {
                i += 1
                if let q = quote {
                    if c == "\\", let next = peek {
                        result.append(c)
                        result.append(next)
                        i += 1
                        continue
                    }
                    if c == q { quote = nil }
                } else if c == "\"" || c == "'" {
                    quote = c
                } else if c == "(" {
                    depth += 1
                } else if c == ")" {
                    depth -= 1
                    if depth == 0 { return result }
                }
                result.append(c)
            }
            throw error("niezamknięty nawias")
        }

        /// Tekst do wyszukania: bez cudzysłowów, ze znormalizowanymi białymi znakami, małymi literami.
        private static func searchText(_ argument: String) -> String {
            var text = argument.trimmingCharacters(in: .whitespaces)
            if text.count >= 2, let first = text.first, first == "\"" || first == "'", text.last == first {
                text = String(text.dropFirst().dropLast())
            }
            text = text.replacingOccurrences(of: "\\", with: "")
            var builder = HTMLTextBuilder()
            builder.appendNormalised(text, stripLeading: false)
            return builder.string.lowercased()
        }

        private func regex(_ pattern: String) throws -> NSRegularExpression {
            var pattern = pattern.trimmingCharacters(in: .whitespaces)
            if pattern.count >= 2, let first = pattern.first, first == "\"" || first == "'", pattern.last == first {
                pattern = String(pattern.dropFirst().dropLast())
            }
            do {
                return try NSRegularExpression(pattern: pattern)
            } catch {
                throw self.error("niepoprawne wyrażenie regularne „\(pattern)”")
            }
        }

        /// `an+b`, `odd`, `even`, `n`, liczba.
        private func nth(_ argument: String) throws -> (Int, Int) {
            let s = argument.lowercased().filter { !$0.isWhitespace }
            switch s {
            case "odd": return (2, 1)
            case "even": return (2, 0)
            default: break
            }
            if let n = s.firstIndex(of: "n") {
                let aPart = String(s[..<n])
                let bPart = String(s[s.index(after: n)...])
                let a: Int?
                switch aPart {
                case "", "+": a = 1
                case "-": a = -1
                default: a = Int(aPart)
                }
                let b = bPart.isEmpty ? 0 : Int(bPart)
                guard let a, let b else { throw error("niepoprawne wyrażenie „\(argument)”") }
                return (a, b)
            }
            guard let b = Int(s) else { throw error("niepoprawne wyrażenie „\(argument)”") }
            return (0, b)
        }
    }
}
