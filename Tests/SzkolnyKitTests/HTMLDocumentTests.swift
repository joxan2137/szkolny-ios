//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Testy parsera HTML/XML (`HTMLDocument`): budowanie drzewa, selektory CSS, tekst i serializacja
// (oczekiwane wyniki jak w Jsoup 1.14, którego używa aplikacja na Androida).
//

import XCTest
@testable import SzkolnyKit

final class HTMLTreeBuildingTests: XCTestCase {
    private func body(_ html: String) -> String {
        HTMLDocument.parse(html).body?.html ?? "<brak body>"
    }

    func testImplicitDocumentStructure() {
        let doc = HTMLDocument.parse("<p>x")
        XCTAssertEqual(doc.outerHtml, "<html><head></head><body><p>x</p></body></html>")
        XCTAssertEqual(doc.documentElement?.tagName, "html")
        XCTAssertEqual(HTMLDocument.parse("").outerHtml, "<html><head></head><body></body></html>")
        XCTAssertEqual(HTMLDocument.parse("tekst").body?.text, "tekst")
    }

    func testHeadElements() {
        let doc = HTMLDocument.parse("<title>Tytuł &amp; coś</title><meta charset=utf-8><link rel=stylesheet href=a.css><p>x</p>")
        XCTAssertEqual(doc.head?.children.map(\.tagName), ["title", "meta", "link"])
        XCTAssertEqual(doc.title, "Tytuł & coś")
        XCTAssertEqual(doc.body?.html, "<p>x</p>")
        // element „head” po rozpoczęciu body trafia do body
        let late = HTMLDocument.parse("<html><head></head><body><div>a</div><meta name=x></body></html>")
        XCTAssertEqual(late.body?.html, #"<div>a</div><meta name="x">"#)
    }

    func testImplicitTbody() {
        let doc = HTMLDocument.parse("<table class=t><tr><td>a</td></tr></table>")
        XCTAssertEqual(doc.body?.html, #"<table class="t"><tbody><tr><td>a</td></tr></tbody></table>"#)
        XCTAssertEqual(doc.select("table.t tbody > tr").count, 1)
        XCTAssertEqual(doc.select("table > tr").count, 0)
        // komórka bezpośrednio w tabeli → niejawne <tbody> i <tr>
        XCTAssertEqual(body("<table><td>a</table>"), "<table><tbody><tr><td>a</td></tr></tbody></table>")
        // jawne thead, potem wiersz bez tbody
        XCTAssertEqual(body("<table><thead><tr><th>h</th></tr></thead><tr><td>x</td></tr></table>"),
                       "<table><thead><tr><th>h</th></tr></thead><tbody><tr><td>x</td></tr></tbody></table>")
    }

    func testUnclosedTableCells() {
        let doc = HTMLDocument.parse("<table><tr><td>a<td>b<tr><td>c</table><p>po")
        let rows = doc.select("tr")
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].children.map(\.text), ["a", "b"])
        XCTAssertEqual(rows[1].children.map(\.text), ["c"])
        XCTAssertEqual(doc.body?.children.map(\.tagName), ["table", "p"])
        // znacznik zamykający tabelę domyka też komórkę i wiersz
        XCTAssertEqual(body("<table><tr><td><div>x</table>y"),
                       "<table><tbody><tr><td><div>x</div></td></tr></tbody></table>y")
    }

    func testNestedTables() {
        let doc = HTMLDocument.parse("<table id=a><tr><td><table id=b><tr><td>in</td></tr></table></td><td>out</td></tr></table>")
        XCTAssertEqual(doc.select("#a > tbody > tr > td").map(\.text), ["in", "out"])
        XCTAssertEqual(doc.select("#b td").map(\.text), ["in"])
    }

    func testFosterParenting() {
        XCTAssertEqual(body("<table>x<tr><td>a</td></tr></table>"),
                       "x<table><tbody><tr><td>a</td></tr></tbody></table>")
        XCTAssertEqual(body("<table><tr><div>d</div><td>a</td></tr></table>"),
                       "<div>d</div><table><tbody><tr><td>a</td></tr></tbody></table>")
        // białe znaki zostają w tabeli
        XCTAssertEqual(body("<table>\n<tr><td>a</td></tr></table>"), "<table>\n<tbody><tr><td>a</td></tr></tbody></table>")
    }

    func testImpliedEndTags() {
        XCTAssertEqual(body("<p>a<p>b<div>c</div>"), "<p>a</p><p>b</p><div>c</div>")
        XCTAssertEqual(body("<ul><li>a<li>b</ul>"), "<ul><li>a</li><li>b</li></ul>")
        XCTAssertEqual(body("<dl><dt>t<dd>d<dt>t2</dl>"), "<dl><dt>t</dt><dd>d</dd><dt>t2</dt></dl>")
        XCTAssertEqual(body("<select><option>1<option>2</select>"), "<select><option>1</option><option>2</option></select>")
        XCTAssertEqual(body("<p>a<table><tr><td>b</td></tr></table>"),
                       "<p>a</p><table><tbody><tr><td>b</td></tr></tbody></table>")
        XCTAssertEqual(body("<h1>a<h2>b"), "<h1>a</h1><h2>b</h2>")
    }

    func testMismatchedEndTags() {
        // znacznik zamykający domyka elementy do pasującego
        XCTAssertEqual(body("<div><span>a</div>b"), "<div><span>a</span></div>b")
        // niepasujący jest ignorowany
        XCTAssertEqual(body("<div>a</span>b</div>"), "<div>ab</div>")
        XCTAssertEqual(body("<div>a</table></td></div>"), "<div>a</div>")
        // `</p>` bez otwartego akapitu tworzy pusty akapit (HTML5, Jsoup)
        XCTAssertEqual(body("<div></p></div>"), "<div><p></p></div>")
        XCTAssertEqual(body("a</br>b"), "a<br>b")
        // `</div>` w komórce nie zamyka elementów spoza tabeli
        XCTAssertEqual(body("<div><table><tr><td>x</div>y</td></tr></table></div>"),
                       "<div><table><tbody><tr><td>xy</td></tr></tbody></table></div>")
    }

    func testMisnestedFormatting() {
        XCTAssertEqual(body("<b>1<p>2</b>3</p>"), "<b>1</b><p><b>2</b>3</p>")
        XCTAssertEqual(body("<b><i>x</b>y</i>"), "<b><i>x</i></b><i>y</i>")
        XCTAssertEqual(body("<p><b>a</p><p>b</b></p>"), "<p><b>a</b></p><p><b>b</b></p>")
        XCTAssertEqual(body("<a href=1>x<a href=2>y"), #"<a href="1">x</a><a href="2">y</a>"#)
    }

    func testVoidAndSelfClosingElements() {
        let doc = HTMLDocument.parse("<p>a<br>b<br/>c<img src=x.png><input type=checkbox/>d</p>")
        let p = doc.selectFirst("p")
        XCTAssertEqual(p?.children.map(\.tagName), ["br", "br", "img", "input"])
        XCTAssertTrue(p?.children.allSatisfy { $0.childNodes.isEmpty } ?? false)
        XCTAssertEqual(p?.html, #"a<br>b<br>c<img src="x.png"><input type="checkbox/">d"#)
        // `<div/>` jak w Jsoup — pusty element; nieznany znacznik zapisany tak samo
        XCTAssertEqual(body("<div/>x"), "<div></div>x")
        XCTAssertEqual(body("<foo/>x"), "<foo />x")
        XCTAssertEqual(body("<p>a</p><script src=a.js /><p>x</p>"), #"<p>a</p><script src="a.js"></script><p>x</p>"#)
        // skrypt przed treścią trafia do <head>
        XCTAssertEqual(HTMLDocument.parse("<script src=a.js /><p>x</p>").head?.html, #"<script src="a.js"></script>"#)
    }

    func testRawTextElements() {
        let doc = HTMLDocument.parse(#"<script>if (a < b && c > d) { x = "</div>"; }</script><style>p > b { }</style><p>tekst</p>"#)
        let script = doc.getElementsByTag("script").first
        XCTAssertEqual(script?.data, #"if (a < b && c > d) { x = "</div>"; }"#)
        XCTAssertEqual(script?.childNodes.first is HTMLDataNode, true)
        XCTAssertEqual(doc.getElementsByTag("style").first?.data, "p > b { }")
        XCTAssertEqual(doc.select("p").count, 1)
        // treść skryptów nie wchodzi do tekstu
        XCTAssertEqual(doc.text, "tekst")
        // serializacja bez escapowania
        XCTAssertEqual(script?.outerHtml, #"<script>if (a < b && c > d) { x = "</div>"; }</script>"#)
        // wielkość liter w znaczniku zamykającym
        XCTAssertEqual(HTMLDocument.parse("<SCRIPT>a</b></Script><p>x").select("p").count, 1)
        // niezamknięty skrypt — do końca dokumentu
        XCTAssertEqual(HTMLDocument.parse("<script>var a = '<p>';").getElementsByTag("script").first?.data, "var a = '<p>';")
    }

    func testRcdataElements() {
        let doc = HTMLDocument.parse("<textarea>\na &amp; <b>pogrubienie</b></textarea><title>a<b</title>")
        let textarea = doc.getElementsByTag("textarea").first
        XCTAssertEqual(textarea?.wholeText, "a & <b>pogrubienie</b>")
        XCTAssertTrue(textarea?.children.isEmpty ?? false)
        XCTAssertEqual(doc.title, "a<b")
    }

    func testEntities() {
        let p = HTMLDocument.parse("<p>&amp; &lt; &gt; &quot; &apos; &oacute; &Oacute; &aogon; &#243; &#x105; &#X17C; &euro; &hellip; &nbsp;</p>").selectFirst("p")
        XCTAssertEqual(p?.wholeText, "& < > \" ' ó Ó ą ó ą ż € … \u{a0}")
        // encje bazowe bez średnika, nieznane encje bez zmian
        XCTAssertEqual(HTMLDocument.parse("<p>&copy 2024 &amp &foo; &hellip &copy=1</p>").selectFirst("p")?.wholeText,
                       "© 2024 & &foo; &hellip ©=1")
        // odwołania numeryczne jak w przeglądarkach
        XCTAssertEqual(HTMLEntities.decode("&#150;&#0;&#x110000;&#65"), "–\u{FFFD}\u{FFFD}A")
        XCTAssertEqual(HTMLEntities.decode("a & b &; &#; &#x;"), "a & b &; &#; &#x;")
        XCTAssertEqual(HTMLEntities.decode("&Lstrok;&lstrok;&Zdot;&zdot;&Sacute;&cacute;&nacute;&eogon;&zacute;&times;&yuml;"),
                       "ŁłŻżŚćńęź×ÿ")
        XCTAssertEqual(HTMLEntities.character(named: "Aogon"), "Ą")
    }

    func testAttributes() {
        let doc = HTMLDocument.parse(#"<a HREF="?a=1&copy=2&amp;b=3&lt" data-x='y "z"' checked id=link1 title=a&amp;b id=dup>x</a>"#)
        let a = doc.selectFirst("a")
        XCTAssertEqual(a?.attributes.map(\.name), ["href", "data-x", "checked", "id", "title"])
        XCTAssertEqual(a?.attr("href"), "?a=1&copy=2&b=3<")
        XCTAssertEqual(a?.attr("HREF"), "?a=1&copy=2&b=3<")
        XCTAssertEqual(a?.attr("data-x"), #"y "z""#)
        XCTAssertEqual(a?.attr("title"), "a&b")
        XCTAssertEqual(a?.id, "link1") // powtórzony atrybut — liczy się pierwszy
        XCTAssertEqual(a?.attr("brak"), "")
        XCTAssertTrue(a?.hasAttr("checked") ?? false)
        XCTAssertEqual(a?.attr("checked"), "")
        XCTAssertFalse(a?.hasAttr("brak") ?? true)
    }

    func testCommentsAndDoctype() {
        let doc = HTMLDocument.parse("<!DOCTYPE html><!-- c1 --><html><body><!--c2--><p>x</p><!-->a</body></html>")
        XCTAssertEqual(doc.childNodes.count, 3)
        XCTAssertTrue(doc.childNodes[0] is HTMLDocumentTypeNode)
        XCTAssertEqual((doc.childNodes[1] as? HTMLCommentNode)?.data, " c1 ")
        XCTAssertEqual(doc.outerHtml, "<!doctype html><!-- c1 --><html><head></head><body><!--c2--><p>x</p><!---->a</body></html>")
        XCTAssertEqual(doc.body?.text, "xa")
        // instrukcja <?…?> w HTML — komentarz
        XCTAssertEqual(body("<p>a</p><?php echo 1; ?><p>x</p>"), "<p>a</p><!--?php echo 1; ?--><p>x</p>")
        let legacy = HTMLDocument.parse(#"<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.01 Transitional//EN" "http://www.w3.org/TR/html4/loose.dtd"><p>x"#)
        let doctype = legacy.childNodes.first as? HTMLDocumentTypeNode
        XCTAssertEqual(doctype?.name, "html")
        XCTAssertEqual(doctype?.publicId, "-//W3C//DTD HTML 4.01 Transitional//EN")
        XCTAssertEqual(doctype?.systemId, "http://www.w3.org/TR/html4/loose.dtd")
    }

    func testCaseAndLiteralLessThan() {
        XCTAssertEqual(body("<TABLE><TR><TD CLASS=X>a</TD></TR></TABLE>"),
                       #"<table><tbody><tr><td class="X">a</td></tr></tbody></table>"#)
        XCTAssertEqual(HTMLDocument.parse("<p>a < b <3 c</p>").selectFirst("p")?.text, "a < b <3 c")
        XCTAssertEqual(body("<p>a</p></>b"), "<p>a</p>b")
        // znacznik urwany końcem dokumentu jest pomijany
        XCTAssertEqual(body("<p>a</p><div class="), "<p>a</p>")
    }

    func testPreAndTextareaLeadingNewline() {
        let doc = HTMLDocument.parse("<pre>\n  a\n  b</pre>")
        XCTAssertEqual(doc.selectFirst("pre")?.wholeText, "  a\n  b")
        XCTAssertEqual(doc.selectFirst("pre")?.text, "a\n  b")
    }

    func testDeepNestingDoesNotOverflow() {
        let depth = 20_000
        let html = String(repeating: "<div><span>", count: depth) + "x" + String(repeating: "</span></div>", count: depth)
        let doc = HTMLDocument.parse(html)
        XCTAssertEqual(doc.text, "x")
        XCTAssertEqual(doc.select("div").count, depth)
        XCTAssertFalse(doc.outerHtml.isEmpty)
        var maxDepth = 0
        var node: HTMLElement? = doc.select("span").last
        while let n = node {
            maxDepth += 1
            node = n.parent
        }
        XCTAssertLessThan(maxDepth, 600)
    }

    func testLargeDocument() {
        var html = "<html><body><table class=spis>"
        for i in 0..<3000 {
            html += "<tr class=podswietl rel=\(i)><td>Temat \(i) <a href=#>z</a></td><td>x</td><td>y</td><td>Nadawca</td><td>data</td></tr>\n"
        }
        html += "</table></body></html>"
        let start = Date()
        let doc = HTMLDocument.parse(html)
        let rows = doc.getElementsByClass("spis").first?.getElementsByClass("podswietl") ?? []
        XCTAssertEqual(rows.count, 3000)
        XCTAssertEqual(rows[1234].selectFirst("td:eq(0)")?.ownText, "Temat 1234")
        XCTAssertEqual(doc.select("tr:has(a) td:eq(3)").count, 3000)
        // pomiar orientacyjny (kompilacja debug); w praktyce ułamek sekundy
        XCTAssertLessThan(Date().timeIntervalSince(start), 30)
    }
}

final class HTMLSelectorTests: XCTestCase {
    private let doc = HTMLDocument.parse("""
    <div id="main" class="Content box">
      <table class="decorated stretch">
        <tr class="head"><th>H1</th><th>H2</th></tr>
        <tr><td>a1</td><td data-x="Foo">a2</td><td>a3</td></tr>
        <tr><td>b1</td><td>b2<span>s</span></td></tr>
      </table>
      <p class="a b">P1</p><p class="a">P2</p><span>S1</span>
      <ul><li>L1</li><li>L2</li><li>L3</li><li>L4</li></ul>
      <div class="empty"> <!-- komentarz --> </div>
    </div>
    """)

    private func texts(_ query: String) -> [String] {
        doc.select(query).map(\.text)
    }

    func testTypeIdClass() {
        XCTAssertEqual(doc.select("td").count, 5)
        XCTAssertEqual(doc.select("TD").count, 5)
        XCTAssertEqual(doc.select("#main").count, 1)
        XCTAssertEqual(doc.select("#MAIN").count, 0)
        XCTAssertEqual(doc.select(".content").count, 1) // klasy bez rozróżniania wielkości liter (Jsoup)
        XCTAssertEqual(doc.select("table.decorated").count, 1)
        XCTAssertEqual(doc.select(".decorated.stretch").count, 1)
        XCTAssertEqual(doc.select(".decorated.other").count, 0)
        XCTAssertEqual(texts("p.a.b"), ["P1"])
        XCTAssertEqual(doc.select("*").first?.tagName, "html")
        XCTAssertEqual(doc.select("*").count, doc.allElements.count)
    }

    func testCombinators() {
        XCTAssertEqual(doc.select("table.decorated tbody > tr").count, 3)
        XCTAssertEqual(doc.select(".decorated.stretch tbody > tr").count, 3)
        XCTAssertEqual(doc.select("div td").count, 5)
        XCTAssertEqual(doc.select("div > td").count, 0)
        XCTAssertEqual(doc.select("tr > td > span").count, 1)
        XCTAssertEqual(texts("p + p"), ["P2"])
        XCTAssertEqual(texts("p ~ span"), ["S1"])
        XCTAssertEqual(texts("th + th"), ["H2"])
        XCTAssertEqual(texts("li ~ li"), ["L2", "L3", "L4"])
        XCTAssertEqual(texts("#main > p"), ["P1", "P2"])
        XCTAssertEqual(texts("#main>p+p"), ["P2"])
    }

    func testGroupsInDocumentOrder() {
        // kolejność dokumentu, bez powtórzeń
        XCTAssertEqual(texts("p, td:eq(0)"), ["a1", "b1", "P1", "P2"])
        XCTAssertEqual(texts("p.a, p.b, .b"), ["P1", "P2"])
        XCTAssertEqual(doc.select("table a, table span, table div").map(\.tagName), ["span"])
    }

    func testAttributeSelectors() {
        XCTAssertEqual(texts("[data-x]"), ["a2"])
        XCTAssertEqual(texts("[data-x=foo]"), ["a2"])
        XCTAssertEqual(texts("td[data-x='Foo']"), ["a2"])
        XCTAssertEqual(texts("td[data-x!=foo]"), ["a1", "a3", "b1", "b2s"])
        XCTAssertEqual(doc.select("[class^=decor]").first?.tagName, "table")
        XCTAssertEqual(doc.select("[class$=box]").first?.id, "main")
        XCTAssertEqual(doc.select("[class*=ntent]").first?.id, "main")
        XCTAssertEqual(doc.select("[class~=^a$]").map(\.text), ["P2"])
        XCTAssertEqual(doc.select("[^data-]").map(\.text), ["a2"])
    }

    func testIndexPseudoClasses() {
        XCTAssertEqual(texts("td:eq(1)"), ["a2", "b2s"])
        XCTAssertEqual(texts("td:lt(1)"), ["a1", "b1"])
        XCTAssertEqual(texts("td:gt(0)"), ["a2", "a3", "b2s"])
        XCTAssertEqual(texts("tr:eq(2) td:eq(0)"), ["b1"])
        XCTAssertEqual(texts("td:eq(5)"), [])
    }

    func testHasNotContains() {
        XCTAssertEqual(doc.select("tr:has(td)").count, 2)
        XCTAssertEqual(doc.select("tr:has(> th)").count, 1)
        XCTAssertEqual(doc.select("tr:has(span)").count, 1)
        XCTAssertEqual(doc.select("table:has(tr > td[data-x])").count, 1)
        XCTAssertEqual(texts("p:not(.b)"), ["P2"])
        XCTAssertEqual(texts("li:not(:first-child):not(:last-child)"), ["L2", "L3"])
        XCTAssertEqual(texts("td:contains(A2)"), ["a2"])
        XCTAssertEqual(texts("td:contains(s)"), ["b2s"])
        XCTAssertEqual(texts("td:containsOwn(s)"), [])
        XCTAssertEqual(texts("td:containsOwn(b2)"), ["b2s"])
        XCTAssertEqual(texts("td:contains(\"a3\")"), ["a3"])
        XCTAssertEqual(texts("td:matches(^[ab]1$)"), ["a1", "b1"])
    }

    func testStructuralPseudoClasses() {
        XCTAssertEqual(texts("li:first-child"), ["L1"])
        XCTAssertEqual(texts("li:last-child"), ["L4"])
        XCTAssertEqual(texts("li:nth-child(2n)"), ["L2", "L4"])
        XCTAssertEqual(texts("li:nth-child(odd)"), ["L1", "L3"])
        XCTAssertEqual(texts("li:nth-child(3)"), ["L3"])
        XCTAssertEqual(texts("li:nth-child(-n+2)"), ["L1", "L2"])
        XCTAssertEqual(texts("li:nth-last-child(1)"), ["L4"])
        XCTAssertEqual(texts("p:first-of-type"), ["P1"])
        XCTAssertEqual(texts("p:last-of-type"), ["P2"])
        XCTAssertEqual(doc.select("ul:only-of-type").count, 1)
        XCTAssertEqual(doc.select("div.empty:empty").count, 1)
        XCTAssertEqual(doc.select(":root").first?.tagName, "html")
        // element najwyższego poziomu nie jest „pierwszym dzieckiem” (jak w Jsoup)
        XCTAssertFalse(doc.select("html:first-child").contains { $0.tagName == "html" })
    }

    func testSelectFromElementIsBounded() throws {
        let tbody = try XCTUnwrap(doc.selectFirst("tbody"))
        // wyszukiwanie obejmuje sam element (Jsoup)
        XCTAssertEqual(tbody.select("tbody").count, 1)
        XCTAssertEqual(tbody.select("tbody td").count, 5)
        // przodkowie spoza elementu nie są brani pod uwagę
        XCTAssertEqual(tbody.select("div td").count, 0)
        XCTAssertEqual(tbody.select("table > tbody").count, 0)
        let row = try XCTUnwrap(doc.select("tr")[safe: 1])
        XCTAssertEqual(row.select("td:eq(2)").map(\.text), ["a3"])
        XCTAssertEqual(row.selectFirst("td")?.text, "a1")
        XCTAssertTrue(row.is("tr:has(td)"))
        XCTAssertFalse(row.is(".head"))
    }

    func testInvalidSelectors() {
        XCTAssertEqual(doc.select("td:foo").count, 0)
        XCTAssertEqual(doc.select("").count, 0)
        XCTAssertNil(doc.selectFirst("a["))
        XCTAssertThrowsError(try HTMLSelector("a["))
        XCTAssertThrowsError(try HTMLSelector("td:eq(x)"))
        XCTAssertThrowsError(try HTMLSelector("p >"))
        XCTAssertThrowsError(try HTMLSelector("p::before"))
        XCTAssertNoThrow(try HTMLSelector("  div  >  p , span  "))
    }

    func testElementListHelpers() {
        XCTAssertEqual(doc.select("tr").select("td").count, 5)
        XCTAssertEqual(doc.select("li").text, "L1 L2 L3 L4")
        XCTAssertEqual(doc.select("td").attr("data-x"), "Foo")
        XCTAssertEqual(doc.select("li").attr("data-x"), "")
        XCTAssertEqual(doc.select("tr:eq(2) td").html, "b1\nb2<span>s</span>")
        XCTAssertTrue(doc.select("p").hasClass("B"))
        XCTAssertEqual(doc.select("th, li").eachText, ["H1", "H2", "L1", "L2", "L3", "L4"])
        XCTAssertEqual(doc.getElementsByClass("A").count, 2)
        XCTAssertEqual(doc.getElementsByTag("LI").count, 4)
        XCTAssertEqual(doc.getElementById("main")?.tagName, "div")
        XCTAssertNil(doc.getElementById("brak"))
    }

    func testRemove() {
        let doc = HTMLDocument.parse(#"<div class="wiadomosc_tresc"><div>Nadawca<br>czas</div><p>Treść</p></div>"#)
        let body = doc.selectFirst(".wiadomosc_tresc")
        // `select` obejmuje sam element — usunięcie go z drzewa nie zmienia jego zawartości
        body?.select("div").remove()
        XCTAssertEqual(body?.html, "<p>Treść</p>")
        XCTAssertNil(body?.parent)
        XCTAssertEqual(doc.body?.html, "")
    }
}

final class HTMLTextTests: XCTestCase {
    private func element(_ html: String, _ query: String = "body") -> HTMLElement? {
        HTMLDocument.parse(html).selectFirst(query)
    }

    func testTextNormalisation() {
        XCTAssertEqual(element("<p>  a \n\t b  </p>", "p")?.text, "a b")
        XCTAssertEqual(element("<p>Hello<b>there</b>now</p>", "p")?.text, "Hellotherenow")
        XCTAssertEqual(element("<p>Hello <b> there </b> now</p>", "p")?.text, "Hello there now")
        XCTAssertEqual(element("<div><p>Hello</p><p>World</p></div>", "div")?.text, "Hello World")
        XCTAssertEqual(element("<div>One</div>Two")?.text, "One Two")
        XCTAssertEqual(element("<p>a<br>b<br>c</p>", "p")?.text, "a b c")
        XCTAssertEqual(element("<table><tr><td>a<div>b</div>c</td></tr></table>", "td")?.text, "a b c")
        // <td> poza tabelą jest ignorowany (HTML5, Jsoup)
        XCTAssertNil(element("<td>a</td>", "td"))
        XCTAssertEqual(element("<table><tr><td>a</td><td>b</td></tr><tr><td>c</td></tr></table>", "table")?.text, "a b c")
        // &nbsp; traktowane jak spacja, znaki niewidoczne pomijane (Jsoup)
        XCTAssertEqual(element("<p>&nbsp;a&nbsp;&nbsp;b&shy;c\u{200B}d </p>", "p")?.text, "a bcd")
        // script i style są w Jsoup elementami blokowymi — dają odstęp, ale ich treść jest pomijana
        XCTAssertEqual(element("<p><script>var x;</script>a<style>p{}</style><!-- c -->b</p>", "p")?.text, "a b")
        XCTAssertEqual(element("<p>a<!-- c -->b</p>", "p")?.text, "ab")
    }

    func testOwnText() {
        let td = element(##"<table><tr><td>Wycieczka klasowa <a href="#"><img src="spinacz.png"></a></td></tr></table>"##, "td")
        XCTAssertEqual(td?.ownText, "Wycieczka klasowa")
        XCTAssertEqual(element("<p>a <b>x</b> b<br>c</p>", "p")?.ownText, "a b c")
        XCTAssertEqual(element("<p><b>x</b></p>", "p")?.ownText, "")
    }

    func testWholeTextAndData() {
        let p = element("<p> a\n<b> b </b><![CDATA[ c ]]><script>s</script></p>", "p")
        XCTAssertEqual(p?.wholeText, " a\n b  c ")
        XCTAssertEqual(p?.text, "a b  c")
        XCTAssertEqual(p?.data, " c s")
        XCTAssertEqual((p?.childNodes.first as? HTMLTextNode)?.text, " a ")
        XCTAssertTrue(HTMLTextNode(" \n\t").isBlank)
        XCTAssertFalse(HTMLTextNode("\u{a0}").isBlank)
    }

    func testPreservedWhitespace() {
        XCTAssertEqual(element("<div><pre>a\n   b</pre></div>", "div")?.text, "a\n   b")
        XCTAssertEqual(element("<pre><b>  x  </b></pre>", "pre")?.text, "x")
        XCTAssertEqual(element("<textarea>  a\n b </textarea>", "textarea")?.text, "a\n b")
    }
}

final class HTMLSerializationTests: XCTestCase {
    func testHtmlAndOuterHtml() {
        let doc = HTMLDocument.parse(#"<p class="x" hidden>a &amp; b<br/>c&nbsp;d &lt;e&gt; "f"</p>"#)
        let p = doc.selectFirst("p")
        XCTAssertEqual(p?.outerHtml, #"<p class="x" hidden>a &amp; b<br>c&nbsp;d &lt;e&gt; "f"</p>"#)
        XCTAssertEqual(p?.html, #"a &amp; b<br>c&nbsp;d &lt;e&gt; "f""#)
    }

    func testAttributeSerialization() {
        let doc = HTMLDocument.parse(#"<a title='say "hi" &amp; <b>' data-empty="" data-flag selected="selected" disabled="">x</a>"#)
        XCTAssertEqual(doc.selectFirst("a")?.outerHtml,
                       #"<a title="say &quot;hi&quot; &amp; <b>" data-empty="" data-flag selected disabled>x</a>"#)
    }

    func testCompactOutputKeepsWhitespace() {
        let html = "<div>\n  <span>a</span>\n  <span>b</span>\n</div>"
        XCTAssertEqual(HTMLDocument.parse(html).body?.html, html)
    }

    func testModifications() {
        let doc = HTMLDocument.parse("<div><p>a</p></div>")
        let div = doc.selectFirst("div")
        div?.appendChild(HTMLTextNode("b < c"))
        div?.setAttr("id", "x")
        div?.appendChild(HTMLElement(tagName: "BR"))
        XCTAssertEqual(div?.outerHtml, #"<div id="x"><p>a</p>b &lt; c<br></div>"#)
        div?.removeAttr("id")
        doc.selectFirst("p")?.remove()
        XCTAssertEqual(div?.outerHtml, "<div>b &lt; c<br></div>")
    }
}

final class HTMLXMLTests: XCTestCase {
    func testXMLParsing() throws {
        let doc = HTMLDocument.parseXML(#"""
        <?xml version="1.0" encoding="UTF-8"?>
        <Response><Data a="1"><Item/><Item>x &amp; y</Item><![CDATA[<raw> & ]]><br>t</br></Data></Response>
        """#)
        XCTAssertEqual(doc.syntax, .xml)
        XCTAssertEqual(doc.children.map(\.tagName), ["Response"])
        let data = try XCTUnwrap(doc.selectFirst("Response > Data"))
        XCTAssertEqual(data.tagName, "Data")
        XCTAssertEqual(data.children.map(\.tagName), ["Item", "Item", "br"])
        XCTAssertTrue(data.children[0].childNodes.isEmpty)
        XCTAssertEqual(data.children[1].text, "x & y")
        XCTAssertEqual(data.children[2].text, "t")
        let cdata = data.childNodes.compactMap { $0 as? HTMLTextNode }.first { $0.isCData }
        XCTAssertEqual(cdata?.wholeText, "<raw> & ")
        XCTAssertEqual(data.outerHtml, #"<Data a="1"><Item /><Item>x &amp; y</Item><![CDATA[<raw> & ]]><br>t</br></Data>"#)
        XCTAssertTrue(doc.outerHtml.hasPrefix(#"<?xml version="1.0" encoding="UTF-8"?>"#))
    }

    func testLenientXML() {
        // niezakodowany `&`, niepasujący znacznik zamykający, niedomknięte elementy
        let doc = HTMLDocument.parseXML("<response><data><a>1</a><b>x & y</c></b><d>niedomknięty</data></response>")
        XCTAssertEqual(doc.select("response data a").text, "1")
        XCTAssertEqual(doc.selectFirst("b")?.text, "x & y")
        XCTAssertEqual(doc.selectFirst("d")?.text, "niedomknięty")
        XCTAssertEqual(doc.selectFirst("d")?.parent?.tagName, "data")
        // bez reguł HTML: <p> nie zamyka się samo, <table> nie dostaje <tbody>
        let html = HTMLDocument.parseXML("<p><p>a</p></p><table><tr/></table>")
        XCTAssertEqual(html.outerHtml, "<p><p>a</p></p><table><tr /></table>")
    }
}
