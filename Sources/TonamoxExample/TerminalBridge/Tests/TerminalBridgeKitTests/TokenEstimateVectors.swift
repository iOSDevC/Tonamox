import Foundation

/// The same file in TonamoxCoreTests and TerminalBridgeKitTests: change both. The values come from a separate program.
enum TokenEstimateVectors {
    struct Vector: Sendable {
        let name: String
        let text: String
        /// Tokens for prices and consent.
        let price: Int
        /// Half tokens of the window, before the template allowance; only TerminalBridgeKit computes them.
        let windowCost: Int
    }

    private static let koreanText = "터미널에서 현재 폴더에 있는 파일을 크기순으로 정렬해서 보여 주는 명령을 알려 주세요. "
        + "숨김 파일도 포함하고, 크기는 사람이 읽기 쉬운 단위로 표시해 주세요. 이 오류가 왜 발생했는지 설명하고 다음 단계를 제안해 "
        + "주세요. 네트워크 연결은 정상이지만 서버가 응답하지 않습니다."
    private static let chineseText = "请告诉我在终端中如何按大小排序显示当前文件夹里的文件。要包括隐藏文件，并且用便于阅读的单位显示大小。"
        + "请解释为什么会出现这个错误，并建议下一步该怎么做。网络连接正常，但是服务器没有响应。"
    private static let spanishText = "Dime qué orden de terminal muestra los archivos de la carpeta actual ordenados por "
        + "tamaño. Incluye los archivos ocultos y muestra el tamaño en unidades fáciles de leer. Explica por qué ocurrió "
        + "este error y propone el siguiente paso. La conexión de red funciona, pero el servidor no responde."

    static let texts: [Vector] = [
        Vector(name: "empty", text: "", price: 1, windowCost: 0),
        Vector(name: "one letter", text: "a", price: 1, windowCost: 1),
        Vector(name: "seven letters", text: "abcdefg", price: 1, windowCost: 7),
        Vector(name: "eight letters", text: "abcdefgh", price: 2, windowCost: 8),
        Vector(name: "Spanish question", text: "¿qué ha pasado?!", price: 4, windowCost: 18),
        Vector(name: "accent on its own", text: "cafe\u{301} cafe\u{301}", price: 2, windowCost: 13),
        Vector(name: "emoji", text: "👩‍👩‍👧🇪🇸👍🏽🙂", price: 1, windowCost: 38),
        Vector(name: "Russian", text: "Подробности ошибки", price: 4, windowCost: 35),
        Vector(name: "one syllable", text: "가", price: 1, windowCost: 2),
        Vector(name: "two syllables", text: "한글", price: 2, windowCost: 4),
        Vector(name: "five syllables", text: "안녕하세요", price: 4, windowCost: 10),
        Vector(name: "six syllables", text: "안녕하십니까", price: 5, windowCost: 12),
        Vector(name: "decomposed", text: "\u{1112}\u{1161}\u{11AB}\u{1100}\u{1173}\u{11AF}", price: 2, windowCost: 36),
        Vector(name: "compatibility jamo", text: "ㅋㅋㅋ", price: 3, windowCost: 6),
        Vector(name: "one ideograph", text: "网", price: 1, windowCost: 2),
        Vector(name: "two ideographs", text: "网络", price: 2, windowCost: 4),
        Vector(name: "three ideographs", text: "服务器", price: 2, windowCost: 6),
        Vector(name: "four ideographs", text: "网络连接", price: 3, windowCost: 8),
        Vector(name: "ideograph outside the basic plane", text: "\u{20BB7}野家", price: 2, windowCost: 6),
        Vector(name: "full-width punctuation", text: "，。！？：（）", price: 5, windowCost: 14),
        Vector(name: "kana", text: "ありがとうカナ", price: 5, windowCost: 14),
        Vector(name: "Korean and code", text: "ls -la 명령이 실패했습니다: error 42", price: 12, windowCost: 36),
        Vector(name: "Chinese and code", text: "运行git status时出现错误：exit 128", price: 10, windowCost: 34),
        Vector(name: "three scripts", text: "네트워크 네트워크, 网络连接正常。OK then", price: 14, windowCost: 40),
        Vector(name: "Korean paragraph", text: koreanText, price: 100, windowCost: 265),
        Vector(name: "decomposed paragraph", text: koreanText.decomposedStringWithCanonicalMapping, price: 100,
               windowCost: 1649),
        Vector(name: "Chinese paragraph", text: chineseText, price: 62, windowCost: 184),
        Vector(name: "Spanish paragraph", text: spanishText, price: 72, windowCost: 298)
    ]

    /// Ten lines with one character each: the first and last of every range, and those next to them.
    static let edges: [Vector] = hangul.map { edge($0, price: 10, cost: 2) } + jamo.map { edge($0, price: 10, cost: 6) }
        + ideographs.map { edge($0, price: 9, cost: 2) } + others.map { edge($0, price: 5, cost: UTF8.width($0)) }

    private static let hangul: [Unicode.Scalar] = ["\u{3130}", "\u{318F}", "\u{AC00}", "\u{D7A3}"]
    private static let jamo: [Unicode.Scalar] = ["\u{1100}", "\u{11FF}", "\u{A960}", "\u{A97F}", "\u{D7B0}", "\u{D7FF}"]
    private static let ideographs: [Unicode.Scalar] = [
        "\u{2E80}", "\u{303F}", "\u{3040}", "\u{30FF}", "\u{31C0}", "\u{9FFF}", "\u{F900}", "\u{FAFF}", "\u{FF00}",
        "\u{FFEF}", "\u{20000}", "\u{3FFFF}"
    ]
    private static let others: [Unicode.Scalar] = [
        "\u{10FF}", "\u{1200}", "\u{2E7F}", "\u{3100}", "\u{312F}", "\u{3190}", "\u{31BF}", "\u{A000}", "\u{A95F}",
        "\u{A980}", "\u{ABFF}", "\u{D7A4}", "\u{D7AF}", "\u{E000}", "\u{F8FF}", "\u{FB00}",
        "\u{FEFF}", "\u{FFF0}", "\u{1FFFF}", "\u{40000}"
    ]

    private static func edge(_ scalar: Unicode.Scalar, price: Int, cost: Int) -> Vector {
        Vector(name: "U+" + String(scalar.value, radix: 16, uppercase: true),
               text: String(repeating: String(Character(scalar)) + "\n", count: 10), price: price,
               windowCost: 10 * (cost + 1))
    }
}
