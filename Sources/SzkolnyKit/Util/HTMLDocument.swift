//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Parser HTML/XML w czystym Swifcie (zamiennik Jsoup / SwiftSoup): drzewo DOM, wyciąganie tekstu,
// serializacja i selektory CSS. Semantyka metod (`text`, `ownText`, `select`, `:eq(n)`…) odpowiada Jsoup,
// którego używa aplikacja na Androida — dzięki temu przeniesione parsery stron działają tak samo.
//
// Uwaga: węzły trzymają rodzica słabą referencją (jak w SwiftSoup) — dokument musi pozostać w pamięci,
// dopóki korzysta się z relacji z przodkami (`parent`, `:eq`, kombinatory selektorów).
//

import Foundation

// MARK: - Atrybut

/// Atrybut elementu (kolejność atrybutów w elemencie jest zachowywana).
public struct HTMLAttribute: Hashable, Sendable {
    public let name: String
    public internal(set) var value: String
    /// Atrybut zapisany bez wartości (`<input disabled>`).
    public let isValueless: Bool

    public init(name: String, value: String) {
        self.name = name
        self.value = value
        self.isValueless = false
    }

    init(name: String, value: String?) {
        self.name = name
        self.value = value ?? ""
        self.isValueless = value == nil
    }
}

// MARK: - Węzły

/// Węzeł drzewa dokumentu: element, tekst, dane skryptu, komentarz lub deklaracja typu dokumentu.
public class HTMLNode {
    /// Rodzic węzła (dla elementów najwyższego poziomu — dokument).
    public internal(set) weak var parent: HTMLElement?

    init() {}

    /// Kod HTML węzła wraz z nim samym (bez formatowania).
    public var outerHtml: String { HTMLSerializer.serialize(self, includeSelf: true) }

    /// Indeks wśród wszystkich węzłów rodzica.
    public var siblingIndex: Int? { parent?.childNodes.firstIndex { $0 === self } }

    /// Następny węzeł rodzeństwa.
    public var nextSibling: HTMLNode? {
        guard let parent, let i = siblingIndex, i + 1 < parent.childNodes.count else { return nil }
        return parent.childNodes[i + 1]
    }

    /// Poprzedni węzeł rodzeństwa.
    public var previousSibling: HTMLNode? {
        guard let parent, let i = siblingIndex, i > 0 else { return nil }
        return parent.childNodes[i - 1]
    }

    /// Dokument, do którego należy węzeł.
    public var ownerDocument: HTMLDocument? {
        var node: HTMLNode? = self
        while let n = node {
            if let doc = n as? HTMLDocument { return doc }
            node = n.parent
        }
        return nil
    }

    /// Odłącza węzeł od rodzica (`Node.remove()` w Jsoup).
    public func remove() {
        parent?.removeChild(self)
    }

    /// Przejście poddrzewa w głąb bez rekurencji (odporne na bardzo głębokie dokumenty).
    /// `head` — przy wejściu do węzła, `tail` — przy wyjściu (z następnym węzłem rodzeństwa, o ile jest
    /// w obrębie przechodzonego poddrzewa).
    func traverse(_ head: (HTMLNode) -> Void, _ tail: (HTMLNode, HTMLNode?) -> Void) {
        head(self)
        guard let root = self as? HTMLElement else {
            tail(self, nil)
            return
        }
        var stack: [(element: HTMLElement, next: Int)] = [(root, 0)]
        while let top = stack.last {
            let element = top.element, i = top.next
            let kids = element.childNodes
            if i < kids.count {
                stack[stack.count - 1].next = i + 1
                let child = kids[i]
                head(child)
                if let childElement = child as? HTMLElement {
                    stack.append((childElement, 0))
                } else {
                    tail(child, i + 1 < kids.count ? kids[i + 1] : nil)
                }
            } else {
                stack.removeLast()
                if let parentEntry = stack.last {
                    let siblings = parentEntry.element.childNodes
                    tail(element, parentEntry.next < siblings.count ? siblings[parentEntry.next] : nil)
                } else {
                    tail(element, nil)
                }
            }
        }
    }
}

/// Węzeł tekstowy (encje są już zdekodowane).
public final class HTMLTextNode: HTMLNode {
    /// Tekst bez normalizacji białych znaków (`getWholeText()` w Jsoup).
    public internal(set) var wholeText: String
    /// Sekcja `<![CDATA[…]]>`.
    public let isCData: Bool

    public init(_ text: String, isCData: Bool = false) {
        self.wholeText = text
        self.isCData = isCData
    }

    /// Tekst ze znormalizowanymi białymi znakami, bez przycinania (`TextNode.text()` w Jsoup).
    public var text: String {
        var builder = HTMLTextBuilder()
        builder.appendNormalised(wholeText, stripLeading: false)
        return builder.string
    }

    /// Czy węzeł zawiera wyłącznie białe znaki (spacja, tabulator, nowe linie).
    public var isBlank: Bool {
        wholeText.utf8.allSatisfy { HTMLTextBuilder.isWhitespace($0) }
    }
}

/// Surowa treść elementów `<script>` i `<style>` (nie wchodzi do `text`, jak `DataNode` w Jsoup).
public final class HTMLDataNode: HTMLNode {
    public internal(set) var data: String

    public init(_ data: String) {
        self.data = data
    }
}

/// Komentarz `<!--…-->` (w trybie XML także deklaracja `<?xml …?>`).
public final class HTMLCommentNode: HTMLNode {
    public let data: String
    /// Deklaracja / instrukcja przetwarzania XML (`<?xml version="1.0"?>`); `data` bez `<` i `>`.
    public let isXMLDeclaration: Bool

    public init(_ data: String, isXMLDeclaration: Bool = false) {
        self.data = data
        self.isXMLDeclaration = isXMLDeclaration
    }
}

/// Deklaracja `<!DOCTYPE …>`.
public final class HTMLDocumentTypeNode: HTMLNode {
    public let name: String
    public let publicId: String
    public let systemId: String

    public init(name: String, publicId: String = "", systemId: String = "") {
        self.name = name
        self.publicId = publicId
        self.systemId = systemId
    }
}

// MARK: - Element

/// Element HTML/XML.
public class HTMLElement: HTMLNode {
    /// Nazwa znacznika (w trybie HTML małymi literami, w trybie XML bez zmian).
    public let tagName: String
    /// Nazwa znacznika małymi literami (do porównań).
    public let normalName: String
    /// Atrybuty w kolejności wystąpienia.
    public internal(set) var attributes: [HTMLAttribute]
    /// Wszystkie węzły potomne (elementy, tekst, komentarze…).
    public internal(set) var childNodes: [HTMLNode] = [] {
        didSet { childElementCache = nil }
    }

    /// Element pochodzi z dokumentu XML (wpływa na serializację).
    let isXML: Bool
    /// Element zapisany jako `<x/>` (nieznany znacznik HTML lub XML) — serializowany jako `<x />`, gdy jest pusty.
    var isSelfClosing = false
    /// Element blokowy (wg listy Jsoup) — wpływa na odstępy w `text`.
    let isBlock: Bool

    private var childElementCache: [HTMLElement]?
    private var elementIndexInParent = 0

    /// Tworzy samodzielny element HTML (nazwa znacznika jest zamieniana na małe litery).
    public convenience init(tagName: String, attributes: [HTMLAttribute] = []) {
        self.init(tagName: tagName.lowercased(), attributes: attributes, isXML: false)
    }

    init(tagName: String, attributes: [HTMLAttribute], isXML: Bool) {
        self.tagName = tagName
        let normal = isXML ? tagName.lowercased() : tagName
        self.normalName = normal
        self.attributes = attributes
        self.isXML = isXML
        self.isBlock = HTMLTags.block.contains(normal)
    }

    // MARK: Atrybuty

    /// Wartość atrybutu (bez rozróżniania wielkości liter w nazwie); pusty tekst, gdy brak (jak w Jsoup).
    public func attr(_ name: String) -> String {
        attributeIndex(name).map { attributes[$0].value } ?? ""
    }

    /// Czy element ma dany atrybut (bez rozróżniania wielkości liter w nazwie).
    public func hasAttr(_ name: String) -> Bool {
        attributeIndex(name) != nil
    }

    /// Ustawia (lub dodaje) atrybut.
    public func setAttr(_ name: String, _ value: String) {
        if let i = attributeIndex(name) {
            attributes[i].value = value
        } else {
            attributes.append(HTMLAttribute(name: name, value: value))
        }
    }

    /// Usuwa atrybut.
    public func removeAttr(_ name: String) {
        if let i = attributeIndex(name) { attributes.remove(at: i) }
    }

    func attributeIndex(_ name: String) -> Int? {
        attributes.firstIndex { $0.name == name } ?? attributes.firstIndex { asciiCaseInsensitiveEquals($0.name, name) }
    }

    /// Atrybut `id`.
    public var id: String { attr("id") }

    /// Atrybut `class`.
    public var className: String { attr("class") }

    /// Klasy elementu.
    public var classNames: [String] {
        className.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" || $0 == "\u{0C}" })
            .map(String.init)
    }

    /// Czy element ma daną klasę (bez rozróżniania wielkości liter, jak w Jsoup).
    public func hasClass(_ name: String) -> Bool {
        guard !name.isEmpty, let i = attributeIndex("class") else { return false }
        let target = Array(name.utf8)
        var token: [UInt8] = []
        for c in attributes[i].value.utf8 {
            if HTMLTextBuilder.isWhitespace(c) {
                if asciiCaseInsensitiveEquals(token, target) { return true }
                token.removeAll(keepingCapacity: true)
            } else {
                token.append(c)
            }
        }
        return asciiCaseInsensitiveEquals(token, target)
    }

    // MARK: Relacje

    /// Elementy potomne (bez węzłów tekstowych).
    public var children: [HTMLElement] {
        if let cache = childElementCache { return cache }
        var result: [HTMLElement] = []
        for node in childNodes {
            if let element = node as? HTMLElement {
                element.elementIndexInParent = result.count
                result.append(element)
            }
        }
        childElementCache = result
        return result
    }

    /// Element potomny o danym indeksie lub `nil` (poza zakresem).
    public func child(_ index: Int) -> HTMLElement? {
        children[safe: index]
    }

    public var firstElementChild: HTMLElement? { children.first }
    public var lastElementChild: HTMLElement? { children.last }

    /// Indeks wśród elementów rodzeństwa (`elementSiblingIndex()` w Jsoup — używany przez `:eq(n)`).
    public var elementSiblingIndex: Int {
        guard let parent else { return 0 }
        _ = parent.children // odświeża indeksy
        return elementIndexInParent
    }

    public var nextElementSibling: HTMLElement? {
        guard let parent else { return nil }
        return parent.children[safe: elementSiblingIndex + 1]
    }

    public var previousElementSibling: HTMLElement? {
        guard let parent else { return nil }
        return parent.children[safe: elementSiblingIndex - 1]
    }

    /// Elementy rodzeństwa (bez tego elementu).
    public var siblingElements: [HTMLElement] {
        parent?.children.filter { $0 !== self } ?? []
    }

    /// Przodkowie od rodzica w górę (bez dokumentu).
    public var parents: [HTMLElement] {
        var result: [HTMLElement] = []
        var node = parent
        while let n = node, !(n is HTMLDocument) {
            result.append(n)
            node = n.parent
        }
        return result
    }

    // MARK: Tekst

    /// Tekst elementu i potomków ze znormalizowanymi białymi znakami (`Element.text()` w Jsoup):
    /// elementy blokowe i `<br>` rozdzielane spacją, treść `<script>`/`<style>` pomijana, `&nbsp;` → spacja.
    public var text: String {
        var builder = HTMLTextBuilder()
        traverse({ node in
            if let textNode = node as? HTMLTextNode {
                builder.append(textNode)
            } else if let element = node as? HTMLElement {
                if !builder.isEmpty && (element.isBlock || element.normalName == "br") && !builder.lastIsSpace {
                    builder.appendSpace()
                }
            }
        }, { node, next in
            if let element = node as? HTMLElement, element.isBlock, next is HTMLTextNode, !builder.lastIsSpace {
                builder.appendSpace()
            }
        })
        return builder.trimmed
    }

    /// Tekst tylko z bezpośrednich węzłów tekstowych (`Element.ownText()` w Jsoup).
    public var ownText: String {
        var builder = HTMLTextBuilder()
        for node in childNodes {
            if let textNode = node as? HTMLTextNode {
                builder.append(textNode)
            } else if let element = node as? HTMLElement, element.normalName == "br", !builder.lastIsSpace {
                builder.appendSpace()
            }
        }
        return builder.trimmed
    }

    /// Cały tekst potomków bez normalizacji (`Element.wholeText()` w Jsoup).
    public var wholeText: String {
        var result = ""
        traverse({ node in
            if let textNode = node as? HTMLTextNode { result += textNode.wholeText }
        }, { _, _ in })
        return result
    }

    /// Czy element zawiera niepusty tekst.
    public var hasText: Bool {
        var found = false
        traverse({ node in
            if !found, let textNode = node as? HTMLTextNode, !textNode.isBlank { found = true }
        }, { _, _ in })
        return found
    }

    /// Dane skryptów/stylów i komentarzy (`Element.data()` w Jsoup).
    public var data: String {
        var result = ""
        traverse({ node in
            if let dataNode = node as? HTMLDataNode {
                result += dataNode.data
            } else if let comment = node as? HTMLCommentNode, !comment.isXMLDeclaration {
                result += comment.data
            } else if let textNode = node as? HTMLTextNode, textNode.isCData {
                result += textNode.wholeText
            }
        }, { _, _ in })
        return result
    }

    // MARK: HTML

    /// Kod HTML zawartości elementu (bez formatowania; `<br>` w składni HTML).
    public var html: String { HTMLSerializer.serialize(self, includeSelf: false) }

    // MARK: Wyszukiwanie

    /// Elementy pasujące do selektora CSS (w kolejności dokumentu, łącznie z tym elementem — jak w Jsoup).
    /// Niepoprawny selektor daje pustą listę (zob. `HTMLSelector` dla wersji zgłaszającej błąd).
    public func select(_ query: String) -> [HTMLElement] {
        guard let selector = try? HTMLSelector(query) else { return [] }
        return selector.select(in: self)
    }

    /// Pierwszy element pasujący do selektora CSS.
    public func selectFirst(_ query: String) -> HTMLElement? {
        guard let selector = try? HTMLSelector(query) else { return nil }
        return selector.selectFirst(in: self)
    }

    /// Czy element pasuje do selektora CSS (`Element.is()` w Jsoup).
    public func `is`(_ query: String) -> Bool {
        guard let selector = try? HTMLSelector(query) else { return false }
        var root: HTMLElement = self
        while let p = root.parent { root = p }
        return selector.matches(self, root: root)
    }

    /// Wszystkie elementy poddrzewa (łącznie z tym elementem, bez dokumentu) w kolejności dokumentu.
    public var allElements: [HTMLElement] {
        var result: [HTMLElement] = []
        forEachElement { result.append($0) }
        return result
    }

    /// Elementy o danej nazwie znacznika (łącznie z tym elementem).
    public func getElementsByTag(_ name: String) -> [HTMLElement] {
        let normal = name.trimmingCharacters(in: .whitespaces).lowercased()
        var result: [HTMLElement] = []
        forEachElement { if $0.normalName == normal { result.append($0) } }
        return result
    }

    /// Elementy z daną klasą (łącznie z tym elementem).
    public func getElementsByClass(_ name: String) -> [HTMLElement] {
        var result: [HTMLElement] = []
        forEachElement { if $0.hasClass(name) { result.append($0) } }
        return result
    }

    /// Pierwszy element o danym `id` (łącznie z tym elementem).
    public func getElementById(_ id: String) -> HTMLElement? {
        var found: HTMLElement?
        forEachElementWhile { element in
            if element.id == id { found = element }
            return found == nil
        }
        return found
    }

    /// Odwiedza elementy poddrzewa w kolejności dokumentu (łącznie z tym elementem, bez dokumentu).
    func forEachElement(_ body: (HTMLElement) -> Void) {
        forEachElementWhile { element in
            body(element)
            return true
        }
    }

    /// Jak `forEachElement`; `body` zwraca `false`, aby przerwać przeglądanie.
    func forEachElementWhile(_ body: (HTMLElement) -> Bool) {
        var stack: [HTMLElement] = [self]
        while let element = stack.popLast() {
            if !(element is HTMLDocument), !body(element) { return }
            for node in element.childNodes.reversed() {
                if let childElement = node as? HTMLElement { stack.append(childElement) }
            }
        }
    }

    // MARK: Modyfikacja

    /// Dołącza węzeł na końcu (odłączając go od poprzedniego rodzica).
    public func appendChild(_ node: HTMLNode) {
        insertChild(node, at: childNodes.count)
    }

    /// Usuwa węzeł potomny.
    public func removeChild(_ node: HTMLNode) {
        guard node.parent === self, let i = childNodes.firstIndex(where: { $0 === node }) else { return }
        childNodes.remove(at: i)
        node.parent = nil
    }

    /// Wstawia węzeł na danej pozycji (odłączając go od poprzedniego rodzica).
    func insertChild(_ node: HTMLNode, at index: Int) {
        // nie pozwalamy wstawić przodka (pętla w drzewie); element bez dzieci może być co najwyżej nami samymi
        if node === self { return }
        if let element = node as? HTMLElement, !element.childNodes.isEmpty {
            var ancestor: HTMLElement? = parent
            while let a = ancestor {
                if a === node { return }
                ancestor = a.parent
            }
        }
        var index = index
        if let oldParent = node.parent {
            if oldParent === self, let old = childNodes.firstIndex(where: { $0 === node }), old < index { index -= 1 }
            oldParent.removeChild(node)
        }
        node.parent = self
        childNodes.insert(node, at: min(max(index, 0), childNodes.count))
    }

    /// Wstawia węzeł przed `reference` (lub na końcu, gdy `nil`).
    func insertChild(_ node: HTMLNode, before reference: HTMLNode?) {
        if let reference, let i = childNodes.firstIndex(where: { $0 === reference }) {
            insertChild(node, at: i)
        } else {
            appendChild(node)
        }
    }

    /// Odłącza i zwraca wszystkie węzły potomne.
    func takeChildNodes() -> [HTMLNode] {
        let nodes = childNodes
        childNodes = []
        for node in nodes { node.parent = nil }
        return nodes
    }

    /// Płytka kopia elementu (nazwa i atrybuty, bez dzieci).
    func shallowClone() -> HTMLElement {
        let copy = HTMLElement(tagName: tagName, attributes: attributes, isXML: isXML)
        copy.isSelfClosing = isSelfClosing
        return copy
    }
}

// MARK: - Dokument

/// Dokument HTML lub XML — korzeń drzewa.
///
/// ```swift
/// let doc = HTMLDocument.parse(html)
/// for row in doc.select("table.spis tr:has(td)") {
///     let subject = row.selectFirst("td:eq(0)")?.ownText ?? ""
/// }
/// ```
public final class HTMLDocument: HTMLElement {
    /// Składnia dokumentu.
    public enum Syntax: Sendable {
        case html, xml
    }

    public let syntax: Syntax

    init(syntax: Syntax) {
        self.syntax = syntax
        super.init(tagName: "#root", attributes: [], isXML: syntax == .xml)
    }

    /// Parsuje dokument HTML tolerancyjnie, jak przeglądarka / Jsoup (niejawne `html`/`head`/`body`/`tbody`,
    /// domykanie znaczników, encje). Nigdy nie zgłasza błędu.
    public static func parse(_ html: String) -> HTMLDocument {
        let document = HTMLDocument(syntax: .html)
        HTMLTreeBuilder(document: document, input: html).build()
        return document
    }

    /// Parsuje dokument XML tolerancyjnie (jak `Parser.xmlParser()` w Jsoup): wielkość liter w nazwach
    /// zachowana, bez reguł HTML, `<x/>` jako pusty element, sekcje CDATA jako tekst.
    public static func parseXML(_ xml: String) -> HTMLDocument {
        let document = HTMLDocument(syntax: .xml)
        XMLTreeBuilder(document: document, input: xml).build()
        return document
    }

    /// Element główny (`<html>`).
    public var documentElement: HTMLElement? { children.first }

    /// Element `<head>`.
    public var head: HTMLElement? { documentElement?.children.first { $0.normalName == "head" } }

    /// Element `<body>`.
    public var body: HTMLElement? {
        documentElement?.children.first { $0.normalName == "body" || $0.normalName == "frameset" }
    }

    /// Tytuł dokumentu (tekst pierwszego `<title>`).
    public var title: String {
        getElementsByTag("title").first?.text ?? ""
    }

    /// Dla dokumentu — kod HTML całej zawartości (jak `Document.outerHtml()` w Jsoup).
    public override var outerHtml: String { html }
}

// MARK: - Listy elementów (odpowiednik `Elements` z Jsoup)

public extension Array where Element == HTMLElement {
    /// Teksty elementów połączone spacją (`Elements.text()` w Jsoup).
    var text: String {
        var result = ""
        for element in self {
            if !result.isEmpty { result += " " }
            result += element.text
        }
        return result
    }

    /// Niepuste teksty kolejnych elementów.
    var eachText: [String] {
        compactMap { element in
            let text = element.text
            return text.isEmpty ? nil : text
        }
    }

    /// Wartość atrybutu z pierwszego elementu, który go ma; pusty tekst, gdy żaden (`Elements.attr()`).
    func attr(_ name: String) -> String {
        first { $0.hasAttr(name) }?.attr(name) ?? ""
    }

    /// Czy którykolwiek element ma atrybut.
    func hasAttr(_ name: String) -> Bool {
        contains { $0.hasAttr(name) }
    }

    /// Wartości atrybutu ze wszystkich elementów, które go mają.
    func eachAttr(_ name: String) -> [String] {
        compactMap { $0.hasAttr(name) ? $0.attr(name) : nil }
    }

    /// Czy którykolwiek element ma klasę.
    func hasClass(_ name: String) -> Bool {
        contains { $0.hasClass(name) }
    }

    /// Kod HTML zawartości elementów rozdzielony nową linią (`Elements.html()`).
    var html: String {
        map(\.html).joined(separator: "\n")
    }

    /// Kod HTML elementów rozdzielony nową linią (`Elements.outerHtml()`).
    var outerHtml: String {
        map(\.outerHtml).joined(separator: "\n")
    }

    /// Elementy pasujące do selektora w poddrzewach wszystkich elementów (bez powtórzeń).
    func select(_ query: String) -> [HTMLElement] {
        guard let selector = try? HTMLSelector(query) else { return [] }
        var seen = Set<ObjectIdentifier>()
        var result: [HTMLElement] = []
        for root in self {
            for element in selector.select(in: root) where seen.insert(ObjectIdentifier(element)).inserted {
                result.append(element)
            }
        }
        return result
    }

    /// Czy którykolwiek element pasuje do selektora.
    func `is`(_ query: String) -> Bool {
        contains { $0.is(query) }
    }

    /// Usuwa wszystkie elementy z drzewa dokumentu (`Elements.remove()` w Jsoup; tablica pozostaje bez zmian).
    func remove() {
        for element in self { element.remove() }
    }
}

// MARK: - Znaczniki

enum HTMLTags {
    /// Elementy blokowe wg Jsoup (`Tag.blockTags`).
    static let block: Set<String> = [
        "html", "head", "body", "frameset", "script", "noscript", "style", "meta", "link", "title", "frame",
        "noframes", "section", "nav", "aside", "hgroup", "header", "footer", "p", "h1", "h2", "h3", "h4", "h5", "h6",
        "ul", "ol", "pre", "div", "blockquote", "hr", "address", "figure", "figcaption", "form", "fieldset", "ins",
        "del", "dl", "dt", "dd", "li", "table", "caption", "thead", "tfoot", "tbody", "colgroup", "col", "tr", "th",
        "td", "video", "audio", "canvas", "details", "menu", "plaintext", "template", "article", "main",
        "svg", "math", "center",
    ]

    /// Elementy liniowe wg Jsoup (`Tag.inlineTags`).
    static let inline: Set<String> = [
        "object", "base", "font", "tt", "i", "b", "u", "big", "small", "em", "strong", "dfn", "code", "samp", "kbd",
        "var", "cite", "abbr", "time", "acronym", "mark", "ruby", "rt", "rp", "a", "img", "br", "wbr", "map", "q",
        "sub", "sup", "bdo", "iframe", "embed", "span", "input", "select", "textarea", "label", "button", "optgroup",
        "option", "legend", "datalist", "keygen", "output", "progress", "meter", "area", "param", "source", "track",
        "summary", "command", "device", "basefont", "bgsound", "menuitem", "data", "bdi", "s",
    ]

    /// Znane znaczniki HTML (nieznane zapisane jako `<x/>` są serializowane jako `<x />`).
    static let known: Set<String> = block.union(inline)

    /// Elementy puste (bez znacznika zamykającego).
    static let void: Set<String> = [
        "area", "base", "basefont", "bgsound", "br", "col", "command", "device", "embed", "frame", "hr", "img", "input",
        "keygen", "link", "menuitem", "meta", "param", "source", "track", "wbr",
    ]

    /// Elementy, których tekst nie jest escapowany przy serializacji.
    static let rawTextParents: Set<String> = ["script", "style", "xmp", "iframe", "noembed", "noframes", "plaintext"]

    /// Elementy zachowujące białe znaki w `text`.
    static let preserveWhitespace: Set<String> = ["pre", "plaintext", "title", "textarea"]

    /// Atrybuty logiczne (zapisywane bez wartości).
    static let booleanAttributes: Set<String> = [
        "allowfullscreen", "async", "autofocus", "checked", "compact", "declare", "default", "defer", "disabled",
        "formnovalidate", "hidden", "inert", "ismap", "itemscope", "multiple", "muted", "nohref", "noresize",
        "noshade", "novalidate", "nowrap", "open", "readonly", "required", "reversed", "seamless", "selected",
        "sortable", "truespeed", "typemustmatch",
    ]
}

// MARK: - Tekst (normalizacja jak w Jsoup)

/// Bufor tekstu z normalizacją białych znaków zgodną z `StringUtil.appendNormalisedWhitespace` (Jsoup).
struct HTMLTextBuilder {
    private(set) var bytes: [UInt8] = []

    var isEmpty: Bool { bytes.isEmpty }
    var lastIsSpace: Bool { bytes.last == 0x20 }

    /// Biały znak w sensie HTML (spacja, tabulator, LF, FF, CR).
    static func isWhitespace(_ c: UInt8) -> Bool {
        c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0C || c == 0x0D
    }

    mutating func appendSpace() {
        bytes.append(0x20)
    }

    /// Dopisuje tekst węzła (bez normalizacji dla CDATA i wewnątrz `pre`/`textarea`/`title`).
    mutating func append(_ node: HTMLTextNode) {
        if node.isCData || Self.preservesWhitespace(node.parent) {
            bytes.append(contentsOf: node.wholeText.utf8)
        } else {
            appendNormalised(node.wholeText, stripLeading: lastIsSpace)
        }
    }

    /// Ciągi białych znaków (także `&nbsp;`) → jedna spacja; znaki niewidoczne (U+200B, U+00AD) pomijane.
    mutating func appendNormalised(_ text: String, stripLeading: Bool) {
        var lastWasWhite = false
        var reachedNonWhite = false
        let utf8 = Array(text.utf8)
        let n = utf8.count
        var i = 0
        while i < n {
            let c = utf8[i]
            var isWhite = false
            var isInvisible = false
            var length = 1
            if Self.isWhitespace(c) {
                isWhite = true
            } else if c == 0xC2, i + 1 < n, utf8[i + 1] == 0xA0 {
                isWhite = true
                length = 2
            } else if c == 0xC2, i + 1 < n, utf8[i + 1] == 0xAD {
                isInvisible = true
                length = 2
            } else if c == 0xE2, i + 2 < n, utf8[i + 1] == 0x80, utf8[i + 2] == 0x8B {
                isInvisible = true
                length = 3
            }
            if isWhite {
                if !((stripLeading && !reachedNonWhite) || lastWasWhite) {
                    bytes.append(0x20)
                    lastWasWhite = true
                }
            } else if !isInvisible {
                bytes.append(contentsOf: utf8[i..<(i + length)])
                lastWasWhite = false
                reachedNonWhite = true
            }
            i += length
        }
    }

    var string: String { String(decoding: bytes, as: UTF8.self) }

    /// Tekst przycięty jak `String.trim()` w Javie (znaki ≤ U+0020 na obu końcach).
    var trimmed: String {
        var start = 0
        var end = bytes.count
        while start < end, bytes[start] <= 0x20 { start += 1 }
        while end > start, bytes[end - 1] <= 0x20 { end -= 1 }
        return String(decoding: bytes[start..<end], as: UTF8.self)
    }

    /// Czy element lub któryś z 5 przodków zachowuje białe znaki (`Element.preserveWhitespace` w Jsoup).
    static func preservesWhitespace(_ node: HTMLElement?) -> Bool {
        var element = node
        var depth = 0
        while let e = element, depth < 6 {
            if HTMLTags.preserveWhitespace.contains(e.normalName) { return true }
            element = e.parent
            depth += 1
        }
        return false
    }
}

// MARK: - Serializacja

enum HTMLSerializer {
    static func serialize(_ node: HTMLNode, includeSelf: Bool) -> String {
        let xml = (node as? HTMLElement)?.isXML ?? node.parent?.isXML ?? false
        var out: [UInt8] = []
        out.reserveCapacity(256)
        if includeSelf && !(node is HTMLDocument) {
            write(node, into: &out, xml: xml)
        } else if let element = node as? HTMLElement {
            for child in element.childNodes { write(child, into: &out, xml: xml) }
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func write(_ root: HTMLNode, into out: inout [UInt8], xml: Bool) {
        root.traverse({ node in
            switch node {
            case let element as HTMLElement:
                out.append(UInt8(ascii: "<"))
                out.append(contentsOf: element.tagName.utf8)
                for attribute in element.attributes {
                    out.append(0x20)
                    out.append(contentsOf: attribute.name.utf8)
                    if !collapses(attribute, xml: xml) {
                        out.append(contentsOf: "=\"".utf8)
                        escape(attribute.value, inAttribute: true, xml: xml, into: &out)
                        out.append(UInt8(ascii: "\""))
                    }
                }
                if element.childNodes.isEmpty && element.isSelfClosing {
                    out.append(contentsOf: " />".utf8)
                } else if element.childNodes.isEmpty && !xml && HTMLTags.void.contains(element.normalName) {
                    out.append(UInt8(ascii: ">"))
                } else {
                    out.append(UInt8(ascii: ">"))
                }
            case let text as HTMLTextNode:
                if text.isCData {
                    out.append(contentsOf: "<![CDATA[".utf8)
                    out.append(contentsOf: text.wholeText.utf8)
                    out.append(contentsOf: "]]>".utf8)
                } else if !xml, let parent = text.parent, HTMLTags.rawTextParents.contains(parent.normalName) {
                    out.append(contentsOf: text.wholeText.utf8)
                } else {
                    escape(text.wholeText, inAttribute: false, xml: xml, into: &out)
                }
            case let data as HTMLDataNode:
                out.append(contentsOf: data.data.utf8)
            case let comment as HTMLCommentNode:
                if comment.isXMLDeclaration {
                    out.append(UInt8(ascii: "<"))
                    out.append(contentsOf: comment.data.utf8)
                    out.append(UInt8(ascii: ">"))
                } else {
                    out.append(contentsOf: "<!--".utf8)
                    out.append(contentsOf: comment.data.utf8)
                    out.append(contentsOf: "-->".utf8)
                }
            case let doctype as HTMLDocumentTypeNode:
                let html5 = !xml && doctype.publicId.isEmpty && doctype.systemId.isEmpty
                out.append(contentsOf: (html5 ? "<!doctype" : "<!DOCTYPE").utf8)
                if !doctype.name.isEmpty { out.append(contentsOf: " \(doctype.name)".utf8) }
                if !doctype.publicId.isEmpty { out.append(contentsOf: " PUBLIC \"\(doctype.publicId)\"".utf8) }
                if !doctype.systemId.isEmpty {
                    out.append(contentsOf: "\(doctype.publicId.isEmpty ? " SYSTEM" : "") \"\(doctype.systemId)\"".utf8)
                }
                out.append(UInt8(ascii: ">"))
            default:
                break
            }
        }, { node, _ in
            guard let element = node as? HTMLElement, !element.childNodes.isEmpty || !closesItself(element, xml: xml) else {
                return
            }
            out.append(contentsOf: "</".utf8)
            out.append(contentsOf: element.tagName.utf8)
            out.append(UInt8(ascii: ">"))
        })
    }

    /// Pusty element bez znacznika zamykającego (`<br>`, `<x />`).
    private static func closesItself(_ element: HTMLElement, xml: Bool) -> Bool {
        element.isSelfClosing || (!xml && HTMLTags.void.contains(element.normalName))
    }

    /// Atrybut zapisywany bez wartości (tylko HTML): bez wartości w źródle lub atrybut logiczny.
    private static func collapses(_ attribute: HTMLAttribute, xml: Bool) -> Bool {
        guard !xml else { return false }
        if attribute.isValueless { return true }
        let name = attribute.name.lowercased()
        return (attribute.value.isEmpty || attribute.value.lowercased() == name) && HTMLTags.booleanAttributes.contains(name)
    }

    /// Escapowanie jak w Jsoup (tryb „base”, UTF-8): `&`, `<`, `>`, `"` (w atrybutach) i `&nbsp;`.
    static func escape(_ text: String, inAttribute: Bool, xml: Bool, into out: inout [UInt8]) {
        var previous: UInt8 = 0
        for c in text.utf8 {
            switch c {
            case UInt8(ascii: "&"):
                out.append(contentsOf: "&amp;".utf8)
            case UInt8(ascii: "<") where !inAttribute || xml:
                out.append(contentsOf: "&lt;".utf8)
            case UInt8(ascii: ">") where !inAttribute:
                out.append(contentsOf: "&gt;".utf8)
            case UInt8(ascii: "\"") where inAttribute:
                out.append(contentsOf: "&quot;".utf8)
            case 0xA0 where previous == 0xC2:
                // U+00A0 (C2 A0) — bajt C2 został już dopisany
                out.removeLast()
                out.append(contentsOf: (xml ? "&#xa0;" : "&nbsp;").utf8)
            default:
                out.append(c)
            }
            previous = c
        }
    }
}

// MARK: - Pomocnicze

/// Porównanie bez rozróżniania wielkości liter ASCII.
func asciiCaseInsensitiveEquals(_ a: String, _ b: String) -> Bool {
    let au = a.utf8, bu = b.utf8
    guard au.count == bu.count else { return false }
    for (x, y) in zip(au, bu) where x != y {
        guard x | 0x20 == y | 0x20, (x | 0x20) >= 0x61, (x | 0x20) <= 0x7A else { return false }
    }
    return true
}

func asciiCaseInsensitiveEquals(_ a: [UInt8], _ b: [UInt8]) -> Bool {
    guard a.count == b.count else { return false }
    for (x, y) in zip(a, b) where x != y {
        guard x | 0x20 == y | 0x20, (x | 0x20) >= 0x61, (x | 0x20) <= 0x7A else { return false }
    }
    return true
}
