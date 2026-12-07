//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Minimalny DOM XML dla modułu wiadomości Librusa (`wiadomosci.librus.pl/module`).
// Zastępuje `Jsoup.parse(text, "", Parser.xmlParser())` oraz `org.json.XML.toJSONObject`:
// najpierw ścisłe parsowanie `XMLParser`, a dla niepoprawnego XML — tolerancyjne `HTMLDocument.parseXML`.
//

import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import SzkolnyKit

final class LibrusXMLElement {
    enum Node {
        case text(String)
        case element(LibrusXMLElement)
    }

    let name: String
    var attributes: [String: String]
    var nodes: [Node] = []
    weak var parent: LibrusXMLElement?

    init(name: String, attributes: [String: String] = [:]) {
        self.name = name
        self.attributes = attributes
    }

    var children: [LibrusXMLElement] {
        nodes.compactMap { if case .element(let e) = $0 { return e } else { return nil } }
    }

    /// Tekst bezpośrednio w elemencie (bez potomków), przycięty.
    var ownText: String {
        nodes.compactMap { if case .text(let t) = $0 { return t } else { return nil } }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Cały tekst elementu i potomków (białe znaki znormalizowane — jak `Element.text()` w Jsoup).
    var text: String { rawText.fixWhiteSpaces() }

    private var rawText: String {
        var s = ""
        for n in nodes {
            switch n {
            case .text(let t): s += t
            case .element(let e): s += e.rawText
            }
        }
        return s
    }

    /// Potomkowie (opcjonalnie wraz z tym elementem) o danej nazwie (bez rozróżniania wielkości liter).
    func descendants(named name: String, includeSelf: Bool = true) -> [LibrusXMLElement] {
        var out: [LibrusXMLElement] = []
        let lower = name.lowercased()
        func walk(_ e: LibrusXMLElement, _ isSelf: Bool) {
            if (!isSelf || includeSelf) && e.name.lowercased() == lower { out.append(e) }
            for c in e.children { walk(c, false) }
        }
        walk(self, true)
        return out
    }

    /// Prosty selektor potomków: `"GetList data"` (kolejne nazwy = kombinator potomka).
    func select(_ path: String) -> [LibrusXMLElement] {
        let parts = path.split(separator: " ").map(String.init)
        var current: [LibrusXMLElement] = [self]
        for (i, part) in parts.enumerated() {
            var next: [LibrusXMLElement] = []
            var seen = Set<ObjectIdentifier>()
            for el in current {
                for d in el.descendants(named: part, includeSelf: i == 0) where !seen.contains(ObjectIdentifier(d)) {
                    seen.insert(ObjectIdentifier(d))
                    next.append(d)
                }
            }
            current = next
        }
        return current
    }

    func first(_ path: String) -> LibrusXMLElement? { select(path).first }

    /// Tekst wszystkich pasujących elementów (jak `Elements.text()` w Jsoup).
    func selectText(_ path: String) -> String {
        select(path).map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
    }

    // MARK: XML → JSON (jak `org.json.XML.toJSONObject`)

    func toJSONValue() -> JSON {
        let kids = children
        if kids.isEmpty && attributes.isEmpty {
            return .string(ownText)
        }
        var obj: [String: JSON] = [:]
        for (k, v) in attributes { obj[k] = .string(v) }
        for child in kids {
            let value = child.toJSONValue()
            if let existing = obj[child.name] {
                if case .array(var arr) = existing {
                    arr.append(value)
                    obj[child.name] = .array(arr)
                } else {
                    obj[child.name] = .array([existing, value])
                }
            } else {
                obj[child.name] = value
            }
        }
        let own = ownText
        if !own.isEmpty { obj["content"] = .string(own) }
        return .object(obj)
    }
}

/// Dokument XML: element-korzeń „wirtualny”, którego dziećmi są elementy najwyższego poziomu.
enum LibrusXML {
    static func parse(_ text: String) throws -> LibrusXMLElement {
        if let doc = parseStrict(text) { return doc }
        return parseLenient(text)
    }

    /// Parsowanie `XMLParser` (Foundation / FoundationXML).
    static func parseStrict(_ text: String) -> LibrusXMLElement? {
        let builder = Builder()
        let parser = XMLParser(data: Data(text.utf8))
        parser.delegate = builder
        guard parser.parse(), builder.stack.count == 1 else { return nil }
        return builder.root
    }

    /// Tolerancyjne parsowanie (`HTMLDocument.parseXML`, jak Jsoup w trybie XML) — gdy odpowiedź
    /// nie jest poprawnym XML-em (np. niezakodowany `&`, niedomknięte znaczniki).
    static func parseLenient(_ text: String) -> LibrusXMLElement {
        let doc = HTMLDocument.parseXML(text)
        let root = LibrusXMLElement(name: "#document")
        func convert(_ node: HTMLNode, into parent: LibrusXMLElement) {
            if let t = node as? HTMLTextNode {
                parent.nodes.append(.text(t.wholeText))
            } else if let d = node as? HTMLDataNode {
                parent.nodes.append(.text(d.data))
            } else if let e = node as? HTMLElement {
                var attrs: [String: String] = [:]
                for attr in e.attributes { attrs[attr.name] = attr.value }
                let el = LibrusXMLElement(name: e.tagName, attributes: attrs)
                el.parent = parent
                parent.nodes.append(.element(el))
                for child in e.childNodes { convert(child, into: el) }
            }
        }
        for child in doc.childNodes { convert(child, into: root) }
        return root
    }

    /// Konwersja całego dokumentu XML do JSON (`XML.toJSONObject`).
    static func toJSON(_ doc: LibrusXMLElement) -> JSON {
        var obj: [String: JSON] = [:]
        for child in doc.children {
            obj[child.name] = child.toJSONValue()
        }
        return .object(obj)
    }

    /// Treść żądania modułu wiadomości: `<service><header/><data>…</data></service>`.
    static func requestBody(_ parameters: [(String, String)]) -> String {
        var s = "<service><header/><data>"
        for (k, v) in parameters {
            s += "<\(k)>\(escape(v))</\(k)>"
        }
        s += "</data></service>"
        return s
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private final class Builder: NSObject, XMLParserDelegate {
        let root = LibrusXMLElement(name: "#document")
        lazy var stack: [LibrusXMLElement] = [root]

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let el = LibrusXMLElement(name: elementName, attributes: attributeDict)
            el.parent = stack.last
            stack.last?.nodes.append(.element(el))
            stack.append(el)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            if stack.count > 1 { stack.removeLast() }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            stack.last?.nodes.append(.text(string))
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            stack.last?.nodes.append(.text(String(decoding: CDATABlock, as: UTF8.self)))
        }
    }
}
