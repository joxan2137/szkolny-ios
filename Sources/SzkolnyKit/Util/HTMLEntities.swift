//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Encje HTML: tabela nazwanych encji i dekodowanie odwołań znakowych
// (zasady jak w tokenizerze Jsoup / HTML5).
//

/// Dekodowanie odwołań znakowych HTML (`&amp;`, `&#243;`, `&#x105;`, `&oacute;`, `&nbsp`…).
public enum HTMLEntities {
    /// Dekoduje odwołania znakowe w tekście (zasady jak dla treści dokumentu).
    public static func decode(_ text: String) -> String {
        guard text.utf8.contains(UInt8(ascii: "&")) else { return text }
        let bytes = Array(text.utf8)
        return String(decoding: decode(bytes, 0, bytes.count, inAttribute: false), as: UTF8.self)
    }

    /// Zwraca znak dla nazwanej encji (bez `&` i `;`), np. `"oacute"` → `"ó"`.
    public static func character(named name: String) -> Character? {
        named[name].flatMap(Unicode.Scalar.init).map(Character.init)
    }

    // MARK: - Dekodowanie na bajtach UTF-8

    /// Dekoduje fragment `b[start..<end]`, zwracając bajty UTF-8.
    static func decode(_ b: [UInt8], _ start: Int, _ end: Int, inAttribute: Bool) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(end - start)
        var i = start
        var run = start
        while i < end {
            if b[i] == ampersand, let ref = reference(in: b, at: i, end: end, inAttribute: inAttribute) {
                out.append(contentsOf: b[run..<i])
                appendUTF8(ref.scalar, to: &out)
                i = ref.next
                run = i
            } else {
                i += 1
            }
        }
        out.append(contentsOf: b[run..<end])
        return out
    }

    /// Próbuje odczytać odwołanie znakowe zaczynające się od `&` na pozycji `i`.
    /// Zwraca zdekodowany znak i pozycję za odwołaniem albo `nil` (wtedy `&` jest zwykłym znakiem).
    static func reference(in b: [UInt8], at i: Int, end: Int, inAttribute: Bool) -> (scalar: Unicode.Scalar, next: Int)? {
        var j = i + 1
        guard j < end else { return nil }
        if b[j] == UInt8(ascii: "#") {
            // odwołanie numeryczne: &#123; / &#x7B;
            j += 1
            var hex = false
            if j < end, b[j] | 0x20 == UInt8(ascii: "x") {
                hex = true
                j += 1
            }
            let digitsStart = j
            var value: UInt32 = 0
            while j < end, let d = digitValue(b[j], hex: hex) {
                if value <= 0x10FFFF { value = value * (hex ? 16 : 10) + d }
                j += 1
            }
            guard j > digitsStart else { return nil }
            if j < end, b[j] == semicolon { j += 1 }
            return (numericScalar(value), j)
        }
        // odwołanie nazwane: litery, potem cyfry (jak `consumeLetterThenDigitSequence` w Jsoup)
        let nameStart = j
        while j < end, isASCIILetter(b[j]) { j += 1 }
        while j < end, isASCIIDigit(b[j]) { j += 1 }
        guard j > nameStart else { return nil }
        let name = String(decoding: b[nameStart..<j], as: UTF8.self)
        let hasSemicolon = j < end && b[j] == semicolon
        guard let value = named[name] else { return nil }
        if hasSemicolon {
            return (Unicode.Scalar(value) ?? replacement, j + 1)
        }
        // bez średnika rozpoznajemy tylko encje „bazowe” (z HTML 4)
        guard legacy.contains(name) else { return nil }
        if inAttribute, j < end, isASCIILetter(b[j]) || isASCIIDigit(b[j]) || b[j] == UInt8(ascii: "=")
            || b[j] == UInt8(ascii: "-") || b[j] == UInt8(ascii: "_") {
            // np. `href="?a=1&copy=2"` — to nie jest encja
            return nil
        }
        return (Unicode.Scalar(value) ?? replacement, j)
    }

    static func appendUTF8(_ scalar: Unicode.Scalar, to out: inout [UInt8]) {
        let v = scalar.value
        switch v {
        case 0..<0x80:
            out.append(UInt8(v))
        case 0x80..<0x800:
            out.append(0xC0 | UInt8(v >> 6))
            out.append(0x80 | UInt8(v & 0x3F))
        case 0x800..<0x10000:
            out.append(0xE0 | UInt8(v >> 12))
            out.append(0x80 | UInt8((v >> 6) & 0x3F))
            out.append(0x80 | UInt8(v & 0x3F))
        default:
            out.append(0xF0 | UInt8(v >> 18))
            out.append(0x80 | UInt8((v >> 12) & 0x3F))
            out.append(0x80 | UInt8((v >> 6) & 0x3F))
            out.append(0x80 | UInt8(v & 0x3F))
        }
    }

    private static let ampersand = UInt8(ascii: "&")
    private static let semicolon = UInt8(ascii: ";")
    private static let replacement: Unicode.Scalar = "\u{FFFD}"

    private static func isASCIILetter(_ c: UInt8) -> Bool { (c | 0x20) >= 0x61 && (c | 0x20) <= 0x7A }
    private static func isASCIIDigit(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }

    private static func digitValue(_ c: UInt8, hex: Bool) -> UInt32? {
        if isASCIIDigit(c) { return UInt32(c - 0x30) }
        if hex {
            let l = c | 0x20
            if l >= 0x61 && l <= 0x66 { return UInt32(l - 0x61 + 10) }
        }
        return nil
    }

    /// Znak dla odwołania numerycznego — jak przeglądarki: 0x80–0x9F według Windows-1252,
    /// wartości niepoprawne → U+FFFD.
    private static func numericScalar(_ value: UInt32) -> Unicode.Scalar {
        if value == 0 || value > 0x10FFFF || (0xD800...0xDFFF).contains(value) { return replacement }
        if (0x80...0x9F).contains(value) {
            return Unicode.Scalar(windows1252[Int(value - 0x80)]) ?? replacement
        }
        return Unicode.Scalar(value) ?? replacement
    }

    private static let windows1252: [UInt32] = [
        0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
        0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
    ]

    // MARK: - Tabela encji

    /// Encje Latin-1 (U+00A0…U+00FF) w kolejności kodów.
    private static let latin1Names: [String] = [
        "nbsp", "iexcl", "cent", "pound", "curren", "yen", "brvbar", "sect", "uml", "copy", "ordf", "laquo", "not", "shy",
        "reg", "macr", "deg", "plusmn", "sup2", "sup3", "acute", "micro", "para", "middot", "cedil", "sup1", "ordm", "raquo",
        "frac14", "frac12", "frac34", "iquest", "Agrave", "Aacute", "Acirc", "Atilde", "Auml", "Aring", "AElig", "Ccedil",
        "Egrave", "Eacute", "Ecirc", "Euml", "Igrave", "Iacute", "Icirc", "Iuml", "ETH", "Ntilde", "Ograve", "Oacute",
        "Ocirc", "Otilde", "Ouml", "times", "Oslash", "Ugrave", "Uacute", "Ucirc", "Uuml", "Yacute", "THORN", "szlig",
        "agrave", "aacute", "acirc", "atilde", "auml", "aring", "aelig", "ccedil", "egrave", "eacute", "ecirc", "euml",
        "igrave", "iacute", "icirc", "iuml", "eth", "ntilde", "ograve", "oacute", "ocirc", "otilde", "ouml", "divide",
        "oslash", "ugrave", "uacute", "ucirc", "uuml", "yacute", "thorn", "yuml",
    ]

    /// Pozostałe encje: HTML 4 (symbole, grecki, interpunkcja), Latin Extended-A (m.in. polskie litery)
    /// i najczęściej spotykane nazwy z HTML5.
    private static let otherEntities: [(String, UInt32)] = [
        // podstawowe
        ("quot", 0x22), ("amp", 0x26), ("apos", 0x27), ("lt", 0x3C), ("gt", 0x3E),
        ("QUOT", 0x22), ("AMP", 0x26), ("LT", 0x3C), ("GT", 0x3E), ("COPY", 0xA9), ("REG", 0xAE),
        // ASCII (HTML5)
        ("Tab", 0x09), ("NewLine", 0x0A), ("excl", 0x21), ("num", 0x23), ("dollar", 0x24), ("percnt", 0x25),
        ("lpar", 0x28), ("rpar", 0x29), ("ast", 0x2A), ("midast", 0x2A), ("plus", 0x2B), ("comma", 0x2C),
        ("period", 0x2E), ("sol", 0x2F), ("colon", 0x3A), ("semi", 0x3B), ("equals", 0x3D), ("quest", 0x3F),
        ("commat", 0x40), ("lsqb", 0x5B), ("lbrack", 0x5B), ("bsol", 0x5C), ("rsqb", 0x5D), ("rbrack", 0x5D),
        ("Hat", 0x5E), ("lowbar", 0x5F), ("grave", 0x60), ("lcub", 0x7B), ("lbrace", 0x7B), ("verbar", 0x7C),
        ("vert", 0x7C), ("rcub", 0x7D), ("rbrace", 0x7D),
        // aliasy Latin-1 (HTML5)
        ("NonBreakingSpace", 0xA0), ("die", 0xA8), ("Dot", 0xA8), ("circledR", 0xAE), ("strns", 0xAF), ("pm", 0xB1),
        ("PlusMinus", 0xB1), ("centerdot", 0xB7), ("CenterDot", 0xB7), ("half", 0xBD), ("div", 0xF7),
        // Latin Extended-A
        ("Amacr", 0x100), ("amacr", 0x101), ("Abreve", 0x102), ("abreve", 0x103), ("Aogon", 0x104), ("aogon", 0x105),
        ("Cacute", 0x106), ("cacute", 0x107), ("Ccirc", 0x108), ("ccirc", 0x109), ("Cdot", 0x10A), ("cdot", 0x10B),
        ("Ccaron", 0x10C), ("ccaron", 0x10D), ("Dcaron", 0x10E), ("dcaron", 0x10F), ("Dstrok", 0x110), ("dstrok", 0x111),
        ("Emacr", 0x112), ("emacr", 0x113), ("Edot", 0x116), ("edot", 0x117), ("Eogon", 0x118), ("eogon", 0x119),
        ("Ecaron", 0x11A), ("ecaron", 0x11B), ("Gcirc", 0x11C), ("gcirc", 0x11D), ("Gbreve", 0x11E), ("gbreve", 0x11F),
        ("Gdot", 0x120), ("gdot", 0x121), ("Gcedil", 0x122), ("Hcirc", 0x124), ("hcirc", 0x125), ("Hstrok", 0x126),
        ("hstrok", 0x127), ("Itilde", 0x128), ("itilde", 0x129), ("Imacr", 0x12A), ("imacr", 0x12B), ("Iogon", 0x12E),
        ("iogon", 0x12F), ("Idot", 0x130), ("imath", 0x131), ("inodot", 0x131), ("IJlig", 0x132), ("ijlig", 0x133),
        ("Jcirc", 0x134), ("jcirc", 0x135), ("Kcedil", 0x136), ("kcedil", 0x137), ("kgreen", 0x138), ("Lacute", 0x139),
        ("lacute", 0x13A), ("Lcedil", 0x13B), ("lcedil", 0x13C), ("Lcaron", 0x13D), ("lcaron", 0x13E), ("Lmidot", 0x13F),
        ("lmidot", 0x140), ("Lstrok", 0x141), ("lstrok", 0x142), ("Nacute", 0x143), ("nacute", 0x144), ("Ncedil", 0x145),
        ("ncedil", 0x146), ("Ncaron", 0x147), ("ncaron", 0x148), ("napos", 0x149), ("ENG", 0x14A), ("eng", 0x14B),
        ("Omacr", 0x14C), ("omacr", 0x14D), ("Odblac", 0x150), ("odblac", 0x151), ("OElig", 0x152), ("oelig", 0x153),
        ("Racute", 0x154), ("racute", 0x155), ("Rcedil", 0x156), ("rcedil", 0x157), ("Rcaron", 0x158), ("rcaron", 0x159),
        ("Sacute", 0x15A), ("sacute", 0x15B), ("Scirc", 0x15C), ("scirc", 0x15D), ("Scedil", 0x15E), ("scedil", 0x15F),
        ("Scaron", 0x160), ("scaron", 0x161), ("Tcedil", 0x162), ("tcedil", 0x163), ("Tcaron", 0x164), ("tcaron", 0x165),
        ("Tstrok", 0x166), ("tstrok", 0x167), ("Utilde", 0x168), ("utilde", 0x169), ("Umacr", 0x16A), ("umacr", 0x16B),
        ("Ubreve", 0x16C), ("ubreve", 0x16D), ("Uring", 0x16E), ("uring", 0x16F), ("Udblac", 0x170), ("udblac", 0x171),
        ("Uogon", 0x172), ("uogon", 0x173), ("Wcirc", 0x174), ("wcirc", 0x175), ("Ycirc", 0x176), ("ycirc", 0x177),
        ("Yuml", 0x178), ("Zacute", 0x179), ("zacute", 0x17A), ("Zdot", 0x17B), ("zdot", 0x17C), ("Zcaron", 0x17D),
        ("zcaron", 0x17E),
        // znaki modyfikujące, grecki
        ("fnof", 0x192), ("circ", 0x2C6), ("tilde", 0x2DC),
        ("Alpha", 0x391), ("Beta", 0x392), ("Gamma", 0x393), ("Delta", 0x394), ("Epsilon", 0x395), ("Zeta", 0x396),
        ("Eta", 0x397), ("Theta", 0x398), ("Iota", 0x399), ("Kappa", 0x39A), ("Lambda", 0x39B), ("Mu", 0x39C),
        ("Nu", 0x39D), ("Xi", 0x39E), ("Omicron", 0x39F), ("Pi", 0x3A0), ("Rho", 0x3A1), ("Sigma", 0x3A3), ("Tau", 0x3A4),
        ("Upsilon", 0x3A5), ("Phi", 0x3A6), ("Chi", 0x3A7), ("Psi", 0x3A8), ("Omega", 0x3A9),
        ("alpha", 0x3B1), ("beta", 0x3B2), ("gamma", 0x3B3), ("delta", 0x3B4), ("epsilon", 0x3B5), ("zeta", 0x3B6),
        ("eta", 0x3B7), ("theta", 0x3B8), ("iota", 0x3B9), ("kappa", 0x3BA), ("lambda", 0x3BB), ("mu", 0x3BC),
        ("nu", 0x3BD), ("xi", 0x3BE), ("omicron", 0x3BF), ("pi", 0x3C0), ("rho", 0x3C1), ("sigmaf", 0x3C2),
        ("sigma", 0x3C3), ("tau", 0x3C4), ("upsilon", 0x3C5), ("phi", 0x3C6), ("chi", 0x3C7), ("psi", 0x3C8),
        ("omega", 0x3C9), ("thetasym", 0x3D1), ("upsih", 0x3D2), ("piv", 0x3D6),
        // interpunkcja i spacje
        ("ensp", 0x2002), ("emsp", 0x2003), ("emsp13", 0x2004), ("emsp14", 0x2005), ("numsp", 0x2007),
        ("puncsp", 0x2008), ("thinsp", 0x2009), ("hairsp", 0x200A), ("ZeroWidthSpace", 0x200B), ("zwnj", 0x200C),
        ("zwj", 0x200D), ("lrm", 0x200E), ("rlm", 0x200F), ("hyphen", 0x2010), ("dash", 0x2010), ("ndash", 0x2013),
        ("mdash", 0x2014), ("horbar", 0x2015), ("Vert", 0x2016), ("lsquo", 0x2018), ("rsquo", 0x2019),
        ("rsquor", 0x2019), ("sbquo", 0x201A), ("lsquor", 0x201A), ("ldquo", 0x201C), ("rdquo", 0x201D),
        ("rdquor", 0x201D), ("bdquo", 0x201E), ("ldquor", 0x201E), ("dagger", 0x2020), ("Dagger", 0x2021),
        ("bull", 0x2022), ("bullet", 0x2022), ("nldr", 0x2025), ("hellip", 0x2026), ("mldr", 0x2026),
        ("permil", 0x2030), ("prime", 0x2032), ("Prime", 0x2033), ("lsaquo", 0x2039), ("rsaquo", 0x203A),
        ("oline", 0x203E), ("caret", 0x2041), ("frasl", 0x2044), ("euro", 0x20AC),
        // symbole literopodobne, ułamki
        ("incare", 0x2105), ("image", 0x2111), ("weierp", 0x2118), ("numero", 0x2116), ("real", 0x211C),
        ("trade", 0x2122), ("TRADE", 0x2122), ("ohm", 0x2126), ("angst", 0x212B), ("alefsym", 0x2135),
        ("frac13", 0x2153), ("frac23", 0x2154), ("frac15", 0x2155), ("frac25", 0x2156), ("frac35", 0x2157),
        ("frac45", 0x2158), ("frac16", 0x2159), ("frac56", 0x215A), ("frac18", 0x215B), ("frac38", 0x215C),
        ("frac58", 0x215D), ("frac78", 0x215E),
        // strzałki
        ("larr", 0x2190), ("leftarrow", 0x2190), ("uarr", 0x2191), ("uparrow", 0x2191), ("rarr", 0x2192),
        ("rightarrow", 0x2192), ("darr", 0x2193), ("downarrow", 0x2193), ("harr", 0x2194), ("crarr", 0x21B5),
        ("lArr", 0x21D0), ("uArr", 0x21D1), ("rArr", 0x21D2), ("dArr", 0x21D3), ("hArr", 0x21D4),
        // matematyka
        ("forall", 0x2200), ("part", 0x2202), ("exist", 0x2203), ("empty", 0x2205), ("nabla", 0x2207),
        ("isin", 0x2208), ("notin", 0x2209), ("ni", 0x220B), ("prod", 0x220F), ("sum", 0x2211), ("minus", 0x2212),
        ("lowast", 0x2217), ("radic", 0x221A), ("prop", 0x221D), ("infin", 0x221E), ("ang", 0x2220), ("and", 0x2227),
        ("or", 0x2228), ("cap", 0x2229), ("cup", 0x222A), ("int", 0x222B), ("there4", 0x2234), ("sim", 0x223C),
        ("cong", 0x2245), ("asymp", 0x2248), ("ne", 0x2260), ("equiv", 0x2261), ("le", 0x2264), ("leq", 0x2264),
        ("ge", 0x2265), ("geq", 0x2265), ("sub", 0x2282), ("sup", 0x2283), ("nsub", 0x2284), ("sube", 0x2286),
        ("supe", 0x2287), ("oplus", 0x2295), ("otimes", 0x2297), ("perp", 0x22A5), ("sdot", 0x22C5),
        ("lceil", 0x2308), ("rceil", 0x2309), ("lfloor", 0x230A), ("rfloor", 0x230B), ("lang", 0x27E8),
        ("rang", 0x27E9),
        // kształty
        ("squ", 0x25A1), ("square", 0x25A1), ("squf", 0x25AA), ("blacksquare", 0x25AA), ("cir", 0x25CB),
        ("bigcirc", 0x25EF), ("loz", 0x25CA), ("starf", 0x2605), ("bigstar", 0x2605), ("star", 0x2606),
        ("phone", 0x260E), ("female", 0x2640), ("male", 0x2642), ("spades", 0x2660), ("clubs", 0x2663),
        ("hearts", 0x2665), ("diams", 0x2666), ("check", 0x2713), ("checkmark", 0x2713), ("cross", 0x2717),
    ]

    /// Nazwa encji → kod znaku.
    static let named: [String: UInt32] = {
        var map: [String: UInt32] = [:]
        map.reserveCapacity(latin1Names.count + otherEntities.count)
        for (i, name) in latin1Names.enumerated() { map[name] = 0xA0 + UInt32(i) }
        for (name, value) in otherEntities { map[name] = value }
        return map
    }()

    /// Encje rozpoznawane także bez średnika (zestaw „bazowy” Jsoup = encje dziedziczone z HTML 4).
    static let legacy: Set<String> = Set(latin1Names).union(["amp", "lt", "gt", "quot", "AMP", "LT", "GT", "QUOT", "COPY", "REG"])
}
