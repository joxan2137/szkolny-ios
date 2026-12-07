//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Budowanie drzewa dokumentu z tokenów — uproszczony algorytm HTML5 (jak w Jsoup / przeglądarkach):
// tryby wstawiania, niejawne `html`/`head`/`body`/`tbody`/`tr`, domykanie `p`, `li`, `td`…, zakresy,
// lista aktywnych elementów formatujących (algorytm „adoption agency”) i „foster parenting” w tabelach.
// Pominięte: szablony (`template` jest zwykłym elementem), `frameset`, treść obca (SVG/MathML).
//

final class HTMLTreeBuilder {
    private typealias Token = HTMLTokenizer.Token

    private enum Mode {
        case initial, beforeHtml, beforeHead, inHead, inHeadNoscript, afterHead, inBody, text
        case inTable, inCaption, inColumnGroup, inTableBody, inRow, inCell, inSelect, inSelectInTable
        case afterBody, afterAfterBody
    }

    /// Maksymalna głębokość drzewa (jak w Blink) — głębsze elementy trafiają do przodka.
    private static let maxDepth = 512

    private let document: HTMLDocument
    private var tokenizer: HTMLTokenizer
    private var mode: Mode = .initial
    private var originalMode: Mode = .inBody
    private var stack: [HTMLElement] = []
    /// Aktywne elementy formatujące; `nil` — znacznik (marker).
    private var formatting: [HTMLElement?] = []
    private var headElement: HTMLElement?
    private var formElement: HTMLElement?
    private var fosterParenting = false
    private var skipNextNewline = false
    /// Element utworzony z bieżącego tokenu (dla samozamykających się znaczników `<x/>`).
    private var lastInserted: HTMLElement?

    init(document: HTMLDocument, input: String) {
        self.document = document
        self.tokenizer = HTMLTokenizer(input, xml: false)
    }

    func build() {
        while true {
            var token = tokenizer.next()
            if skipNextNewline {
                skipNextNewline = false
                if case .text(let text) = token, text.hasPrefix("\n") {
                    let rest = String(text.dropFirst())
                    if rest.isEmpty { continue }
                    token = .text(rest)
                }
            }
            lastInserted = nil
            process(token)
            if case .eof = token { break }
            // nieznany znacznik zapisany jako `<x/>` — serializowany tak samo (jak w Jsoup)
            if case .startTag(let name, _, true) = token, let inserted = lastInserted, inserted.normalName == name,
               !HTMLTags.known.contains(name) {
                inserted.isSelfClosing = true
            }
            // `<x/>` (poza elementami pustymi) — jak w Jsoup: element od razu zamykany
            if case .startTag(let name, _, true) = token, !HTMLTags.void.contains(name), name != "image",
               let inserted = lastInserted, stack.last === inserted {
                process(.endTag(name: name))
            }
        }
    }

    // MARK: - Tryby wstawiania

    private func process(_ token: Token) {
        switch mode {
        case .initial: initial(token)
        case .beforeHtml: beforeHtml(token)
        case .beforeHead: beforeHead(token)
        case .inHead: inHead(token)
        case .inHeadNoscript: inHeadNoscript(token)
        case .afterHead: afterHead(token)
        case .inBody: inBody(token)
        case .text: textMode(token)
        case .inTable: inTable(token)
        case .inCaption: inCaption(token)
        case .inColumnGroup: inColumnGroup(token)
        case .inTableBody: inTableBody(token)
        case .inRow: inRow(token)
        case .inCell: inCell(token)
        case .inSelect: inSelect(token)
        case .inSelectInTable: inSelectInTable(token)
        case .afterBody: afterBody(token)
        case .afterAfterBody: afterAfterBody(token)
        }
    }

    private func initial(_ token: Token) {
        switch token {
        case .text(let text):
            let rest = dropLeadingWhitespace(text)
            if rest.isEmpty { return }
            mode = .beforeHtml
            process(.text(rest))
        case .comment(let data, _):
            document.appendChild(HTMLCommentNode(data))
        case .doctype(let name, let publicId, let systemId):
            document.appendChild(HTMLDocumentTypeNode(name: name, publicId: publicId, systemId: systemId))
            mode = .beforeHtml
        default:
            mode = .beforeHtml
            process(token)
        }
    }

    private func beforeHtml(_ token: Token) {
        switch token {
        case .doctype:
            return
        case .comment(let data, _):
            document.appendChild(HTMLCommentNode(data))
        case .text(let text):
            let rest = dropLeadingWhitespace(text)
            if rest.isEmpty { return }
            createHtmlElement([])
            process(.text(rest))
        case .startTag("html", let attributes, _):
            createHtmlElement(attributes)
        case .endTag(let name) where !["head", "body", "html", "br"].contains(name):
            return
        default:
            createHtmlElement([])
            process(token)
        }
    }

    private func createHtmlElement(_ attributes: [HTMLAttribute]) {
        let html = HTMLElement(tagName: "html", attributes: attributes, isXML: false)
        document.appendChild(html)
        stack.append(html)
        mode = .beforeHead
    }

    private func beforeHead(_ token: Token) {
        switch token {
        case .text(let text):
            let rest = dropLeadingWhitespace(text)
            if rest.isEmpty { return }
            headElement = insertElement("head", [])
            mode = .inHead
            process(.text(rest))
        case .comment(let data, _):
            insertComment(data)
        case .doctype:
            return
        case .startTag("html", _, _):
            inBody(token)
        case .startTag("head", let attributes, _):
            headElement = insertElement("head", attributes)
            mode = .inHead
        case .endTag(let name) where !["head", "body", "html", "br"].contains(name):
            return
        default:
            headElement = insertElement("head", [])
            mode = .inHead
            process(token)
        }
    }

    private func inHead(_ token: Token) {
        switch token {
        case .text(let text):
            let (whitespace, rest) = splitLeadingWhitespace(text)
            insertText(whitespace)
            if rest.isEmpty { return }
            popHeadAndReprocess(.text(rest))
        case .comment(let data, _):
            insertComment(data)
        case .doctype:
            return
        case .startTag(let name, let attributes, _):
            switch name {
            case "html":
                inBody(token)
            case "base", "basefont", "bgsound", "link", "meta":
                insertVoid(name, attributes)
            case "title", "noframes", "style", "script":
                insertRawText(name, attributes)
            case "noscript":
                insertElement(name, attributes)
                mode = .inHeadNoscript
            case "head":
                return
            default:
                popHeadAndReprocess(token)
            }
        case .endTag(let name):
            switch name {
            case "head":
                stack.removeLast()
                mode = .afterHead
            case "body", "html", "br":
                popHeadAndReprocess(token)
            default:
                return
            }
        default:
            popHeadAndReprocess(token)
        }
    }

    private func popHeadAndReprocess(_ token: Token) {
        if let current = stack.last, current.normalName == "head" { stack.removeLast() }
        mode = .afterHead
        process(token)
    }

    private func inHeadNoscript(_ token: Token) {
        switch token {
        case .doctype:
            return
        case .startTag("html", _, _):
            inBody(token)
        case .endTag("noscript"):
            stack.removeLast()
            mode = .inHead
        case .comment:
            inHead(token)
        case .text(let text):
            let (whitespace, rest) = splitLeadingWhitespace(text)
            insertText(whitespace)
            if rest.isEmpty { return }
            stack.removeLast()
            mode = .inHead
            process(.text(rest))
        case .startTag(let name, _, _) where ["basefont", "bgsound", "link", "meta", "noframes", "style"].contains(name):
            inHead(token)
        case .startTag("head", _, _), .startTag("noscript", _, _):
            return
        case .endTag(let name) where name != "br":
            return
        default:
            stack.removeLast()
            mode = .inHead
            process(token)
        }
    }

    private func afterHead(_ token: Token) {
        switch token {
        case .text(let text):
            let (whitespace, rest) = splitLeadingWhitespace(text)
            insertText(whitespace)
            if rest.isEmpty { return }
            insertElement("body", [])
            mode = .inBody
            process(.text(rest))
        case .comment(let data, _):
            insertComment(data)
        case .doctype:
            return
        case .startTag(let name, let attributes, _):
            switch name {
            case "html":
                inBody(token)
            case "body", "frameset":
                insertElement(name, attributes)
                mode = .inBody
            case "base", "basefont", "bgsound", "link", "meta", "noframes", "script", "style", "title":
                // element należący do `head` po jego zamknięciu
                guard let head = headElement else { return }
                stack.append(head)
                inHead(token)
                if let i = stack.lastIndex(where: { $0 === head }) { stack.remove(at: i) }
            case "head":
                return
            default:
                insertElement("body", [])
                mode = .inBody
                process(token)
            }
        case .endTag(let name) where !["body", "html", "br"].contains(name):
            return
        default:
            insertElement("body", [])
            mode = .inBody
            process(token)
        }
    }

    private func textMode(_ token: Token) {
        switch token {
        case .text(let text):
            insertText(text)
        case .eof:
            stack.removeLast()
            mode = originalMode
            process(token)
        default:
            stack.removeLast()
            mode = originalMode
        }
    }

    // MARK: in body

    private func inBody(_ token: Token) {
        switch token {
        case .text(let text):
            reconstructFormatting()
            insertText(text)
        case .cdata(let text):
            reconstructFormatting()
            insertText(text, cdata: true)
        case .comment(let data, _):
            insertComment(data)
        case .doctype, .eof:
            return
        case .startTag(let name, let attributes, _):
            inBodyStartTag(name, attributes, token)
        case .endTag(let name):
            inBodyEndTag(name, token)
        }
    }

    private static let closesParagraph: Set<String> = [
        "address", "article", "aside", "blockquote", "center", "details", "dialog", "dir", "div", "dl", "fieldset",
        "figcaption", "figure", "footer", "header", "hgroup", "main", "menu", "nav", "ol", "p", "section", "summary", "ul",
    ]
    private static let blockEndTags: Set<String> = [
        "address", "article", "aside", "blockquote", "button", "center", "details", "dialog", "dir", "div", "dl",
        "fieldset", "figcaption", "figure", "footer", "header", "hgroup", "listing", "main", "menu", "nav", "ol", "pre",
        "section", "summary", "ul",
    ]
    private static let headings: Set<String> = ["h1", "h2", "h3", "h4", "h5", "h6"]
    private static let formattingTags: Set<String> = [
        "a", "b", "big", "code", "em", "font", "i", "nobr", "s", "small", "strike", "strong", "tt", "u",
    ]

    private func inBodyStartTag(_ name: String, _ attributes: [HTMLAttribute], _ token: Token) {
        switch name {
        case "html":
            if let html = stack.first { addMissingAttributes(attributes, to: html) }
        case "base", "basefont", "bgsound", "link", "meta", "noframes", "script", "style", "title":
            inHead(token)
        case "body":
            guard stack.count >= 2, stack[1].normalName == "body" else { return }
            addMissingAttributes(attributes, to: stack[1])
        case "frameset":
            return
        case _ where Self.closesParagraph.contains(name):
            closeParagraphIfInButtonScope()
            insertElement(name, attributes)
        case _ where Self.headings.contains(name):
            closeParagraphIfInButtonScope()
            if let current = stack.last, Self.headings.contains(current.normalName) { stack.removeLast() }
            insertElement(name, attributes)
        case "pre", "listing":
            closeParagraphIfInButtonScope()
            insertElement(name, attributes)
            skipNextNewline = true
        case "form":
            guard formElement == nil else { return }
            closeParagraphIfInButtonScope()
            formElement = insertElement(name, attributes)
        case "li", "dd", "dt":
            let closes: Set<String> = name == "li" ? ["li"] : ["dd", "dt"]
            for node in stack.reversed() {
                if closes.contains(node.normalName) {
                    generateImpliedEndTags(except: node.normalName)
                    popUntil(node.normalName)
                    break
                }
                if isSpecial(node) && !["address", "div", "p"].contains(node.normalName) { break }
            }
            closeParagraphIfInButtonScope()
            insertElement(name, attributes)
        case "plaintext":
            closeParagraphIfInButtonScope()
            insertElement(name, attributes)
        case "button":
            if inScope("button") {
                generateImpliedEndTags()
                popUntil("button")
            }
            reconstructFormatting()
            insertElement(name, attributes)
        case "a":
            if let a = lastFormattingElement(named: "a") {
                adoptionAgency("a")
                removeFromFormatting(a)
                if let i = stack.lastIndex(where: { $0 === a }) { stack.remove(at: i) }
            }
            reconstructFormatting()
            pushFormatting(insertElement(name, attributes))
        case "nobr":
            reconstructFormatting()
            if inScope("nobr") {
                adoptionAgency("nobr")
                reconstructFormatting()
            }
            pushFormatting(insertElement(name, attributes))
        case _ where Self.formattingTags.contains(name):
            reconstructFormatting()
            pushFormatting(insertElement(name, attributes))
        case "applet", "marquee", "object":
            reconstructFormatting()
            insertElement(name, attributes)
            formatting.append(nil)
        case "table":
            closeParagraphIfInButtonScope()
            insertElement(name, attributes)
            mode = .inTable
        case "area", "br", "embed", "img", "keygen", "wbr", "input":
            reconstructFormatting()
            insertVoid(name, attributes)
        case "param", "source", "track":
            insertVoid(name, attributes)
        case "hr":
            closeParagraphIfInButtonScope()
            insertVoid(name, attributes)
        case "image":
            inBodyStartTag("img", attributes, .startTag(name: "img", attributes: attributes, selfClosing: false))
        case "textarea":
            insertRawText(name, attributes)
            skipNextNewline = true
        case "xmp":
            closeParagraphIfInButtonScope()
            reconstructFormatting()
            insertRawText(name, attributes)
        case "iframe", "noembed":
            insertRawText(name, attributes)
        case "select":
            reconstructFormatting()
            insertElement(name, attributes)
            switch mode {
            case .inTable, .inCaption, .inTableBody, .inRow, .inCell: mode = .inSelectInTable
            default: mode = .inSelect
            }
        case "optgroup", "option":
            if let current = stack.last, current.normalName == "option" { stack.removeLast() }
            reconstructFormatting()
            insertElement(name, attributes)
        case "rb", "rtc", "rp", "rt":
            if inScope("ruby") { generateImpliedEndTags(except: name == "rp" || name == "rt" ? "rtc" : nil) }
            insertElement(name, attributes)
        case "caption", "col", "colgroup", "frame", "head", "tbody", "td", "tfoot", "th", "thead", "tr":
            return
        default:
            reconstructFormatting()
            insertElement(name, attributes)
        }
    }

    private func inBodyEndTag(_ name: String, _ token: Token) {
        switch name {
        case "body":
            guard inScope("body") else { return }
            mode = .afterBody
        case "html":
            guard inScope("body") else { return }
            mode = .afterBody
            process(token)
        case _ where Self.blockEndTags.contains(name):
            guard inScope(name) else { return }
            generateImpliedEndTags()
            popUntil(name)
        case "form":
            let node = formElement
            formElement = nil
            guard let node, inScope(node) else { return }
            generateImpliedEndTags()
            if let i = stack.lastIndex(where: { $0 === node }) { stack.remove(at: i) }
        case "p":
            if !inScope("p", extra: ["button"]) { insertElement("p", []) }
            closeParagraph()
        case "li":
            guard inScope("li", extra: ["ol", "ul"]) else { return }
            generateImpliedEndTags(except: "li")
            popUntil("li")
        case "dd", "dt":
            guard inScope(name) else { return }
            generateImpliedEndTags(except: name)
            popUntil(name)
        case _ where Self.headings.contains(name):
            guard inScope(anyOf: Self.headings) else { return }
            generateImpliedEndTags()
            popUntil(anyOf: Self.headings)
        case _ where Self.formattingTags.contains(name):
            adoptionAgency(name)
        case "applet", "marquee", "object":
            guard inScope(name) else { return }
            generateImpliedEndTags()
            popUntil(name)
            clearFormattingToMarker()
        case "br":
            inBodyStartTag("br", [], .startTag(name: "br", attributes: [], selfClosing: false))
        default:
            anyOtherEndTag(name)
        }
    }

    private func anyOtherEndTag(_ name: String) {
        for i in stride(from: stack.count - 1, through: 0, by: -1) {
            let node = stack[i]
            if node.normalName == name {
                generateImpliedEndTags(except: name)
                if i < stack.count { stack.removeSubrange(i...) }
                return
            }
            if isSpecial(node) { return }
        }
    }

    // MARK: tabele

    private static let tableContext: Set<String> = ["table", "tbody", "tfoot", "thead", "tr"]

    private func inTable(_ token: Token) {
        switch token {
        case .text(let text) where Self.tableContext.contains(stack.last?.normalName ?? ""):
            if isWhitespaceOnly(text) {
                insertText(text)
            } else {
                // tekst w tabeli (poza komórką) trafia przed tabelę
                fosterParenting = true
                inBody(token)
                fosterParenting = false
            }
        case .comment(let data, _):
            insertComment(data)
        case .doctype:
            return
        case .startTag(let name, let attributes, _):
            switch name {
            case "caption":
                clearStack(toAnyOf: ["table", "html"])
                formatting.append(nil)
                insertElement(name, attributes)
                mode = .inCaption
            case "colgroup":
                clearStack(toAnyOf: ["table", "html"])
                insertElement(name, attributes)
                mode = .inColumnGroup
            case "col":
                clearStack(toAnyOf: ["table", "html"])
                insertElement("colgroup", [])
                mode = .inColumnGroup
                process(token)
            case "tbody", "tfoot", "thead":
                clearStack(toAnyOf: ["table", "html"])
                insertElement(name, attributes)
                mode = .inTableBody
            case "td", "th", "tr":
                // niejawne <tbody>
                clearStack(toAnyOf: ["table", "html"])
                insertElement("tbody", [])
                mode = .inTableBody
                process(token)
            case "table":
                guard inTableScope("table") else { return }
                popUntil("table")
                resetInsertionMode()
                process(token)
            case "style", "script":
                inHead(token)
            case "input" where attributes.first(where: { $0.name == "type" })?.value.lowercased() == "hidden":
                insertVoid(name, attributes)
            case "form":
                guard formElement == nil else { return }
                formElement = insertElement(name, attributes)
                stack.removeLast()
            default:
                fosterAnythingElse(token)
            }
        case .endTag(let name):
            switch name {
            case "table":
                guard inTableScope("table") else { return }
                popUntil("table")
                resetInsertionMode()
            case "body", "caption", "col", "colgroup", "html", "tbody", "td", "tfoot", "th", "thead", "tr":
                return
            default:
                fosterAnythingElse(token)
            }
        case .eof:
            return
        default:
            fosterAnythingElse(token)
        }
    }

    private func fosterAnythingElse(_ token: Token) {
        fosterParenting = true
        inBody(token)
        fosterParenting = false
    }

    private func inCaption(_ token: Token) {
        switch token {
        case .endTag("caption"):
            closeCaption()
        case _ where isStartTag(token, ["caption", "col", "colgroup", "tbody", "td", "tfoot", "th", "thead", "tr"])
            || isEndTag(token, ["table"]):
            guard closeCaption() else { return }
            process(token)
        case .endTag(let name) where ["body", "col", "colgroup", "html", "tbody", "td", "tfoot", "th", "thead", "tr"].contains(name):
            return
        default:
            inBody(token)
        }
    }

    @discardableResult
    private func closeCaption() -> Bool {
        guard inTableScope("caption") else { return false }
        generateImpliedEndTags()
        popUntil("caption")
        clearFormattingToMarker()
        mode = .inTable
        return true
    }

    private func inColumnGroup(_ token: Token) {
        switch token {
        case .text(let text):
            let (whitespace, rest) = splitLeadingWhitespace(text)
            insertText(whitespace)
            if rest.isEmpty { return }
            closeColumnGroupAndReprocess(.text(rest))
        case .comment(let data, _):
            insertComment(data)
        case .doctype:
            return
        case .startTag("html", _, _):
            inBody(token)
        case .startTag("col", let attributes, _):
            insertVoid("col", attributes)
        case .endTag("colgroup"):
            guard stack.last?.normalName == "colgroup" else { return }
            stack.removeLast()
            mode = .inTable
        case .endTag("col"), .eof:
            return
        default:
            closeColumnGroupAndReprocess(token)
        }
    }

    private func closeColumnGroupAndReprocess(_ token: Token) {
        guard stack.last?.normalName == "colgroup" else { return }
        stack.removeLast()
        mode = .inTable
        process(token)
    }

    private func inTableBody(_ token: Token) {
        switch token {
        case .startTag("tr", let attributes, _):
            clearStack(toAnyOf: ["tbody", "tfoot", "thead", "html"])
            insertElement("tr", attributes)
            mode = .inRow
        case .startTag("th", _, _), .startTag("td", _, _):
            // niejawne <tr>
            clearStack(toAnyOf: ["tbody", "tfoot", "thead", "html"])
            insertElement("tr", [])
            mode = .inRow
            process(token)
        case .endTag(let name) where ["tbody", "tfoot", "thead"].contains(name):
            guard inTableScope(name) else { return }
            clearStack(toAnyOf: ["tbody", "tfoot", "thead", "html"])
            stack.removeLast()
            mode = .inTable
        case _ where isStartTag(token, ["caption", "col", "colgroup", "tbody", "tfoot", "thead"]) || isEndTag(token, ["table"]):
            guard inTableScope("tbody") || inTableScope("thead") || inTableScope("tfoot") else { return }
            clearStack(toAnyOf: ["tbody", "tfoot", "thead", "html"])
            stack.removeLast()
            mode = .inTable
            process(token)
        case .endTag(let name) where ["body", "caption", "col", "colgroup", "html", "td", "th", "tr"].contains(name):
            return
        default:
            inTable(token)
        }
    }

    private func inRow(_ token: Token) {
        switch token {
        case .startTag(let name, let attributes, _) where name == "td" || name == "th":
            clearStack(toAnyOf: ["tr", "html"])
            insertElement(name, attributes)
            mode = .inCell
            formatting.append(nil)
        case .endTag("tr"):
            closeRow()
        case _ where isStartTag(token, ["caption", "col", "colgroup", "tbody", "tfoot", "thead", "tr"]) || isEndTag(token, ["table"]):
            guard closeRow() else { return }
            process(token)
        case .endTag(let name) where ["tbody", "tfoot", "thead"].contains(name):
            guard inTableScope(name), closeRow() else { return }
            process(token)
        case .endTag(let name) where ["body", "caption", "col", "colgroup", "html", "td", "th"].contains(name):
            return
        default:
            inTable(token)
        }
    }

    @discardableResult
    private func closeRow() -> Bool {
        guard inTableScope("tr") else { return false }
        clearStack(toAnyOf: ["tr", "html"])
        stack.removeLast()
        mode = .inTableBody
        return true
    }

    private func inCell(_ token: Token) {
        switch token {
        case .endTag(let name) where name == "td" || name == "th":
            guard inTableScope(name) else { return }
            generateImpliedEndTags()
            popUntil(name)
            clearFormattingToMarker()
            mode = .inRow
        case .startTag(let name, _, _) where ["caption", "col", "colgroup", "tbody", "td", "tfoot", "th", "thead", "tr"].contains(name):
            guard inTableScope("td") || inTableScope("th") else { return }
            closeCell()
            process(token)
        case .endTag(let name) where ["body", "caption", "col", "colgroup", "html"].contains(name):
            return
        case .endTag(let name) where ["table", "tbody", "tfoot", "thead", "tr"].contains(name):
            guard inTableScope(name) else { return }
            closeCell()
            process(token)
        default:
            inBody(token)
        }
    }

    private func closeCell() {
        generateImpliedEndTags()
        popUntil(anyOf: ["td", "th"])
        clearFormattingToMarker()
        mode = .inRow
    }

    // MARK: select

    private func inSelect(_ token: Token) {
        switch token {
        case .text(let text):
            insertText(text)
        case .comment(let data, _):
            insertComment(data)
        case .doctype, .eof, .cdata:
            return
        case .startTag(let name, let attributes, _):
            switch name {
            case "html":
                inBody(token)
            case "option":
                if stack.last?.normalName == "option" { stack.removeLast() }
                insertElement(name, attributes)
            case "optgroup":
                if stack.last?.normalName == "option" { stack.removeLast() }
                if stack.last?.normalName == "optgroup" { stack.removeLast() }
                insertElement(name, attributes)
            case "select":
                closeSelect()
            case "input", "keygen", "textarea":
                guard closeSelect() else { return }
                process(token)
            case "script":
                inHead(token)
            default:
                return
            }
        case .endTag(let name):
            switch name {
            case "optgroup":
                if stack.last?.normalName == "option", stack.count >= 2, stack[stack.count - 2].normalName == "optgroup" {
                    stack.removeLast()
                }
                if stack.last?.normalName == "optgroup" { stack.removeLast() }
            case "option":
                if stack.last?.normalName == "option" { stack.removeLast() }
            case "select":
                closeSelect()
            default:
                return
            }
        }
    }

    @discardableResult
    private func closeSelect() -> Bool {
        guard inSelectScope("select") else { return false }
        popUntil("select")
        resetInsertionMode()
        return true
    }

    private func inSelectInTable(_ token: Token) {
        let tableTags: Set<String> = ["caption", "table", "tbody", "tfoot", "thead", "tr", "td", "th"]
        switch token {
        case .startTag(let name, _, _) where tableTags.contains(name):
            popUntil("select")
            resetInsertionMode()
            process(token)
        case .endTag(let name) where tableTags.contains(name):
            guard inTableScope(name) else { return }
            popUntil("select")
            resetInsertionMode()
            process(token)
        default:
            inSelect(token)
        }
    }

    // MARK: po body

    private func afterBody(_ token: Token) {
        switch token {
        case .text(let text) where isWhitespaceOnly(text):
            inBody(token)
        case .comment(let data, _):
            (stack.first ?? document).appendChild(HTMLCommentNode(data))
        case .doctype, .eof:
            return
        case .startTag("html", _, _):
            inBody(token)
        case .endTag("html"):
            mode = .afterAfterBody
        default:
            mode = .inBody
            process(token)
        }
    }

    private func afterAfterBody(_ token: Token) {
        switch token {
        case .comment(let data, _):
            document.appendChild(HTMLCommentNode(data))
        case .text(let text) where isWhitespaceOnly(text):
            inBody(token)
        case .doctype, .eof:
            return
        case .startTag("html", _, _):
            inBody(token)
        default:
            mode = .inBody
            process(token)
        }
    }

    // MARK: - Wstawianie węzłów

    /// Miejsce wstawienia: bieżący węzeł albo (przy „foster parenting”) miejsce przed tabelą.
    private func insertionLocation(override target: HTMLElement? = nil) -> (parent: HTMLElement, before: HTMLNode?) {
        var target: HTMLElement = target ?? stack.last ?? document
        if stack.count > Self.maxDepth, let parent = target.parent {
            target = parent
        }
        if fosterParenting && Self.tableContext.contains(target.normalName) {
            if let tableIndex = stack.lastIndex(where: { $0.normalName == "table" }) {
                let table = stack[tableIndex]
                if let parent = table.parent { return (parent, table) }
                if tableIndex > 0 { return (stack[tableIndex - 1], nil) }
            }
            return (stack.first ?? document, nil)
        }
        return (target, nil)
    }

    private func insert(_ node: HTMLNode, override target: HTMLElement? = nil) {
        let location = insertionLocation(override: target)
        location.parent.insertChild(node, before: location.before)
    }

    @discardableResult
    private func insertElement(_ name: String, _ attributes: [HTMLAttribute]) -> HTMLElement {
        let element = HTMLElement(tagName: name, attributes: attributes, isXML: false)
        insert(element)
        stack.append(element)
        lastInserted = element
        return element
    }

    private func insertVoid(_ name: String, _ attributes: [HTMLAttribute]) {
        insert(HTMLElement(tagName: name, attributes: attributes, isXML: false))
    }

    /// Element z surową treścią (script, style, title, textarea…) — tekst zbiera tryb `text`.
    private func insertRawText(_ name: String, _ attributes: [HTMLAttribute]) {
        insertElement(name, attributes)
        originalMode = mode
        mode = .text
    }

    private func insertComment(_ data: String) {
        insert(HTMLCommentNode(data))
    }

    private func insertText(_ text: String, cdata: Bool = false) {
        guard !text.isEmpty else { return }
        let location = insertionLocation()
        let parent = location.parent
        guard !(parent is HTMLDocument) else { return }
        let previous: HTMLNode?
        if let before = location.before, let i = parent.childNodes.firstIndex(where: { $0 === before }) {
            previous = i > 0 ? parent.childNodes[i - 1] : nil
        } else {
            previous = parent.childNodes.last
        }
        let isData = !cdata && (parent.normalName == "script" || parent.normalName == "style")
        if isData {
            if let dataNode = previous as? HTMLDataNode {
                dataNode.data += text
            } else {
                parent.insertChild(HTMLDataNode(text), before: location.before)
            }
        } else if !cdata, let textNode = previous as? HTMLTextNode, !textNode.isCData {
            textNode.wholeText += text
        } else {
            parent.insertChild(HTMLTextNode(text, isCData: cdata), before: location.before)
        }
    }

    private func addMissingAttributes(_ attributes: [HTMLAttribute], to element: HTMLElement) {
        for attribute in attributes where !element.hasAttr(attribute.name) {
            element.attributes.append(attribute)
        }
    }

    // MARK: - Stos otwartych elementów

    private static let defaultScope: Set<String> = ["applet", "caption", "html", "table", "td", "th", "marquee", "object", "template"]
    private static let impliedEndTags: Set<String> = ["dd", "dt", "li", "optgroup", "option", "p", "rb", "rp", "rt", "rtc"]
    private static let special: Set<String> = [
        "address", "applet", "area", "article", "aside", "base", "basefont", "bgsound", "blockquote", "body", "br",
        "button", "caption", "center", "col", "colgroup", "dd", "details", "dir", "div", "dl", "dt", "embed",
        "fieldset", "figcaption", "figure", "footer", "form", "frame", "frameset", "h1", "h2", "h3", "h4", "h5", "h6",
        "head", "header", "hgroup", "hr", "html", "iframe", "img", "input", "keygen", "li", "link", "listing", "main",
        "marquee", "menu", "meta", "nav", "noembed", "noframes", "noscript", "object", "ol", "p", "param",
        "plaintext", "pre", "script", "section", "select", "source", "style", "summary", "table", "tbody", "td",
        "template", "textarea", "tfoot", "th", "thead", "title", "tr", "track", "ul", "wbr", "xmp",
    ]

    private func isSpecial(_ element: HTMLElement) -> Bool {
        Self.special.contains(element.normalName)
    }

    /// Jak w Jsoup (`MaxScopeSearchDepth`): sprawdzanie zasięgu obejmuje najwyżej 100 elementów od szczytu
    /// stosu — inaczej bardzo głęboko zagnieżdżone (zepsute) strony dają czas kwadratowy.
    private static let maxScopeSearchDepth = 100

    /// Elementy stosu od szczytu w dół, z limitem `maxScopeSearchDepth`.
    private var scopeSearchRange: StrideThrough<Int> {
        let bottom = stack.count - 1
        return stride(from: bottom, through: max(bottom - Self.maxScopeSearchDepth, 0), by: -1)
    }

    private func inScope(_ name: String, extra: Set<String> = []) -> Bool {
        for i in scopeSearchRange {
            let element = stack[i]
            if element.normalName == name { return true }
            if Self.defaultScope.contains(element.normalName) || extra.contains(element.normalName) { return false }
        }
        return false
    }

    private func inScope(anyOf names: Set<String>) -> Bool {
        for i in scopeSearchRange {
            let element = stack[i]
            if names.contains(element.normalName) { return true }
            if Self.defaultScope.contains(element.normalName) { return false }
        }
        return false
    }

    private func inScope(_ target: HTMLElement) -> Bool {
        for i in scopeSearchRange {
            let element = stack[i]
            if element === target { return true }
            if Self.defaultScope.contains(element.normalName) { return false }
        }
        return false
    }

    private func inTableScope(_ name: String) -> Bool {
        for i in scopeSearchRange {
            let element = stack[i]
            if element.normalName == name { return true }
            if element.normalName == "html" || element.normalName == "table" || element.normalName == "template" { return false }
        }
        return false
    }

    private func inSelectScope(_ name: String) -> Bool {
        for i in scopeSearchRange {
            let element = stack[i]
            if element.normalName == name { return true }
            if element.normalName != "optgroup" && element.normalName != "option" { return false }
        }
        return false
    }

    /// Zdejmuje elementy ze stosu aż do elementu o danej nazwie (włącznie); nic, gdy go brak.
    private func popUntil(_ name: String) {
        guard let i = stack.lastIndex(where: { $0.normalName == name }) else { return }
        stack.removeSubrange(i...)
    }

    private func popUntil(anyOf names: Set<String>) {
        guard let i = stack.lastIndex(where: { names.contains($0.normalName) }) else { return }
        stack.removeSubrange(i...)
    }

    private func clearStack(toAnyOf names: Set<String>) {
        while let current = stack.last, !names.contains(current.normalName) { stack.removeLast() }
    }

    private func generateImpliedEndTags(except excluded: String? = nil) {
        while let current = stack.last, Self.impliedEndTags.contains(current.normalName), current.normalName != excluded {
            stack.removeLast()
        }
    }

    private func closeParagraphIfInButtonScope() {
        if inScope("p", extra: ["button"]) { closeParagraph() }
    }

    private func closeParagraph() {
        generateImpliedEndTags(except: "p")
        popUntil("p")
    }

    private func resetInsertionMode() {
        for i in stride(from: stack.count - 1, through: 0, by: -1) {
            let last = i == 0
            switch stack[i].normalName {
            case "select":
                mode = stack[..<i].contains(where: { $0.normalName == "table" }) ? .inSelectInTable : .inSelect
                return
            case "td" where !last, "th" where !last:
                mode = .inCell
                return
            case "tr":
                mode = .inRow
                return
            case "tbody", "thead", "tfoot":
                mode = .inTableBody
                return
            case "caption":
                mode = .inCaption
                return
            case "colgroup":
                mode = .inColumnGroup
                return
            case "table":
                mode = .inTable
                return
            case "head" where !last:
                mode = .inHead
                return
            case "body", "frameset":
                mode = .inBody
                return
            case "html":
                mode = headElement == nil ? .beforeHead : .afterHead
                return
            default:
                if last {
                    mode = .inBody
                    return
                }
            }
        }
        mode = .inBody
    }

    // MARK: - Elementy formatujące

    private func isInStack(_ element: HTMLElement) -> Bool {
        stack.contains { $0 === element }
    }

    private func lastFormattingElement(named name: String) -> HTMLElement? {
        for entry in formatting.reversed() {
            guard let element = entry else { return nil }
            if element.normalName == name { return element }
        }
        return nil
    }

    private func removeFromFormatting(_ element: HTMLElement) {
        if let i = formatting.lastIndex(where: { $0 === element }) { formatting.remove(at: i) }
    }

    private func clearFormattingToMarker() {
        while let entry = formatting.popLast(), entry != nil {}
    }

    /// Dodaje element do listy aktywnych elementów formatujących (z „klauzulą arki Noego” — max 3 identyczne).
    private func pushFormatting(_ element: HTMLElement) {
        var identical: [Int] = []
        for i in stride(from: formatting.count - 1, through: 0, by: -1) {
            guard let entry = formatting[i] else { break }
            if entry.normalName == element.normalName && Set(entry.attributes) == Set(element.attributes) {
                identical.append(i)
            }
        }
        if identical.count >= 3, let earliest = identical.last {
            formatting.remove(at: earliest)
        }
        formatting.append(element)
    }

    /// Odtwarza elementy formatujące zamknięte przez inne elementy (np. `<b>1<p>2</b>3</p>`).
    private func reconstructFormatting() {
        guard let lastEntry = formatting.last, let last = lastEntry, !isInStack(last) else { return }
        var i = formatting.count - 1
        while i > 0 {
            guard let previous = formatting[i - 1], !isInStack(previous) else { break }
            i -= 1
        }
        for k in i..<formatting.count {
            guard let entry = formatting[k] else { continue }
            let clone = insertElement(entry.tagName, entry.attributes)
            formatting[k] = clone
        }
    }

    /// Algorytm „adoption agency” z HTML5 — domykanie źle zagnieżdżonych elementów formatujących.
    private func adoptionAgency(_ subject: String) {
        if let current = stack.last, current.normalName == subject, !formatting.contains(where: { $0 === current }) {
            stack.removeLast()
            return
        }
        for _ in 0..<8 {
            guard let formattingElement = lastFormattingElement(named: subject) else {
                anyOtherEndTag(subject)
                return
            }
            guard let feStackIndex = stack.lastIndex(where: { $0 === formattingElement }) else {
                removeFromFormatting(formattingElement)
                return
            }
            guard inScope(formattingElement) else { return }

            var furthestBlock: HTMLElement?
            var furthestBlockIndex = 0
            for k in (feStackIndex + 1)..<stack.count where isSpecial(stack[k]) {
                furthestBlock = stack[k]
                furthestBlockIndex = k
                break
            }
            guard let block = furthestBlock else {
                stack.removeSubrange(feStackIndex...)
                removeFromFormatting(formattingElement)
                return
            }

            let commonAncestor = stack[feStackIndex - 1]
            var bookmark = formatting.lastIndex(where: { $0 === formattingElement }) ?? formatting.count
            var node = block
            var lastNode = block
            var nodeIndex = furthestBlockIndex
            var innerCounter = 0
            while true {
                innerCounter += 1
                nodeIndex -= 1
                node = stack[nodeIndex]
                if node === formattingElement { break }
                var nodeFormattingIndex = formatting.lastIndex(where: { $0 === node })
                if innerCounter > 3, let index = nodeFormattingIndex {
                    formatting.remove(at: index)
                    if index < bookmark { bookmark -= 1 }
                    nodeFormattingIndex = nil
                }
                guard let formattingIndex = nodeFormattingIndex else {
                    stack.remove(at: nodeIndex)
                    continue
                }
                let clone = node.shallowClone()
                formatting[formattingIndex] = clone
                stack[nodeIndex] = clone
                node = clone
                if lastNode === block { bookmark = formattingIndex + 1 }
                node.appendChild(lastNode)
                lastNode = node
            }

            insert(lastNode, override: commonAncestor)

            let clone = formattingElement.shallowClone()
            for child in block.takeChildNodes() { clone.appendChild(child) }
            block.appendChild(clone)

            if let index = formatting.lastIndex(where: { $0 === formattingElement }) {
                formatting.remove(at: index)
                if index < bookmark { bookmark -= 1 }
            }
            formatting.insert(clone, at: min(max(bookmark, 0), formatting.count))

            if let index = stack.lastIndex(where: { $0 === formattingElement }) { stack.remove(at: index) }
            if let blockIndex = stack.lastIndex(where: { $0 === block }) {
                stack.insert(clone, at: blockIndex + 1)
            }
        }
    }

    // MARK: - Pomocnicze

    private func isStartTag(_ token: Token, _ names: Set<String>) -> Bool {
        if case .startTag(let name, _, _) = token { return names.contains(name) }
        return false
    }

    private func isEndTag(_ token: Token, _ names: Set<String>) -> Bool {
        if case .endTag(let name) = token { return names.contains(name) }
        return false
    }

    private func isWhitespaceOnly(_ text: String) -> Bool {
        text.utf8.allSatisfy { HTMLTextBuilder.isWhitespace($0) }
    }

    private func dropLeadingWhitespace(_ text: String) -> String {
        splitLeadingWhitespace(text).rest
    }

    private func splitLeadingWhitespace(_ text: String) -> (whitespace: String, rest: String) {
        let utf8 = text.utf8
        guard let first = utf8.firstIndex(where: { !HTMLTextBuilder.isWhitespace($0) }) else { return (text, "") }
        return (String(text[..<first]), String(text[first...]))
    }
}

// MARK: - XML

/// Budowanie drzewa XML (jak `XmlTreeBuilder` w Jsoup): bez reguł HTML, znaczniki zamykające
/// domykają najbliższy pasujący element, niepasujące są ignorowane.
final class XMLTreeBuilder {
    private let document: HTMLDocument
    private var tokenizer: HTMLTokenizer

    init(document: HTMLDocument, input: String) {
        self.document = document
        self.tokenizer = HTMLTokenizer(input, xml: true)
    }

    func build() {
        var stack: [HTMLElement] = [document]
        while true {
            let token = tokenizer.next()
            let current = stack.last ?? document
            switch token {
            case .startTag(let name, let attributes, let selfClosing):
                let element = HTMLElement(tagName: name, attributes: attributes, isXML: true)
                element.isSelfClosing = selfClosing
                current.appendChild(element)
                if !selfClosing { stack.append(element) }
            case .endTag(let name):
                if let i = stack.lastIndex(where: { $0 !== document && $0.tagName == name }) {
                    stack.removeSubrange(i...)
                }
            case .text(let text):
                if let last = current.childNodes.last as? HTMLTextNode, !last.isCData {
                    last.wholeText += text
                } else {
                    current.appendChild(HTMLTextNode(text))
                }
            case .cdata(let text):
                current.appendChild(HTMLTextNode(text, isCData: true))
            case .comment(let data, let bogus):
                // `<?xml …?>` / `<!…>` — deklaracja XML (jak `XmlDeclaration` w Jsoup)
                let declaration = bogus && (data.hasPrefix("?") || data.hasPrefix("!"))
                current.appendChild(HTMLCommentNode(data, isXMLDeclaration: declaration))
            case .doctype(let name, let publicId, let systemId):
                current.appendChild(HTMLDocumentTypeNode(name: name, publicId: publicId, systemId: systemId))
            case .eof:
                return
            }
        }
    }
}
