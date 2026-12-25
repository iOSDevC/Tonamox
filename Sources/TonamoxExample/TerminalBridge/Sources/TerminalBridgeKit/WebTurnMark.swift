import Foundation

/// Set on a reply whose turn put web results in the prompt, and inherited by «Pegar salida» turns built from its
/// commands' output. Decided from the turn, never from the reply's text; `matches(command:)` only adds detail.
public struct WebTurnMark: Hashable, Sendable {
    /// One result the model was shown, as plain strings: the Kit does not import TonamoxCore.
    public struct Result: Hashable, Sendable {
        /// The `[n]` the rendered block gave it.
        public let number: Int
        public let host: String
        public let url: String
        /// Set only by ``WebTurnMark/cited(by:)``: another turn brought it, so its number may match nothing on screen.
        public fileprivate(set) var isRemembered = false

        public init(number: Int, host: String, url: String) {
            self.number = number
            self.host = host
            self.url = url
        }

        fileprivate func renumbered(_ number: Int) -> Result {
            Result(number: number, host: host, url: url)
        }

        fileprivate var page: [String] { [host, url] }
    }

    public private(set) var results: [Result]
    /// The typed question of the turn that searched; a word it already holds is never a match.
    public let question: String
    /// Set only by ``cited(by:)``: the turn had no mark of its own.
    public private(set) var isRemembered = false

    public init(results: [Result], question: String) {
        self.results = results
        self.question = question
    }

    /// One mark for a reply made with several marked turns; nil without marks. The first mark's results keep their
    /// numbers, the others get the next free ones, and a repeated page counts once. Marks with different questions give
    /// an empty one: a word of one question would hide a match with another turn's results, and with no question the
    /// dialog can only name more results than before.
    static func merged(_ marks: [WebTurnMark]) -> WebTurnMark? {
        guard let first = marks.first else { return nil }
        var results = first.results
        var seen = Set(results.map(\.page))
        var number = results.map(\.number).max() ?? 0
        for result in marks.dropFirst().flatMap(\.results) where seen.insert(result.page).inserted {
            number += 1
            results.append(result.renumbered(number))
        }
        let sharesQuestion = marks.allSatisfy { $0.question == first.question }
        return WebTurnMark(results: results, question: sharesQuestion ? first.question : "")
    }

    /// This mark of a reply for its copy, telling apart what only the turns it remembers brought. `own` is the mark of
    /// the question it answers. Never stored: both come from the transcript.
    func cited(by own: WebTurnMark?) -> WebTurnMark {
        let ownPages = Set((own?.results ?? []).map(\.page))
        var mark = self
        mark.isRemembered = own == nil
        for index in results.indices { mark.results[index].isRemembered = !ownPages.contains(results[index].page) }
        return mark
    }

    /// Path words that name what a command does rather than where it points, so they never count as a match.
    static let commonWords: Set<String> = [
        "install", "update", "upgrade", "download", "downloads", "latest", "release", "releases", "docs", "main",
        "master", "blob", "tree", "raw", "index", "html", "help", "usage", "home", "local", "share", "users", "bin",
        "sbin", "lib", "etc", "tmp", "var", "opt", "usr", "dev", "null", "true", "false", "echo", "sudo",
    ]
    static let minimumPathWord = 4
    private static let wordSeparators = CharacterSet(charactersIn: " \t'\"`;|&<>()=,")
    private static let wordEdges = CharacterSet(charactersIn: "/@:")
    private static let pathSeparators = CharacterSet(charactersIn: "/?&=#")

    /// Results whose host or URL path names a host, URL or package of `command` that the question does not.
    public func matches(command: String) -> [Result] {
        Self.matches(command: command, question: question, results: results)
    }

    static func matches(command: String, question: String, results: [Result]) -> [Result] {
        let asked = question.lowercased()
        let words = commandWords(command).filter { !asked.contains($0) }
        guard !words.isEmpty else { return [] }
        return results.filter { result in
            let host = normalizedHost(result.host)
            let pathWords = Self.pathWords(result.url)
            return words.contains { word in
                let wordHost = normalizedHost(hostPart(word))
                if !host.isEmpty, !wordHost.isEmpty, wordHost == host || wordHost.hasSuffix("." + host) {
                    return !domains(of: wordHost).contains { asked.contains($0) }
                }
                return pathWords.contains(word)
            }
        }
    }

    /// Lowercased shell words without quotes or punctuation, with any scheme dropped; flags are skipped.
    static func commandWords(_ command: String) -> [String] {
        command.lowercased().components(separatedBy: wordSeparators).compactMap { raw in
            guard !raw.hasPrefix("-") else { return nil }
            var word = raw
            if let scheme = word.range(of: "://") { word = String(word[scheme.upperBound...]) }
            word = word.trimmingCharacters(in: wordEdges)
            return word.count >= 3 ? word : nil
        }
    }

    private static func hostPart(_ word: String) -> String {
        let end = word.firstIndex { $0 == "/" || $0 == ":" || $0 == "?" || $0 == "#" } ?? word.endIndex
        let candidate = String(word[..<end])
        return candidate.contains(".") ? candidate : ""
    }

    /// `a.b.example.org`, `b.example.org`, `example.org`: a question naming any of them asked for that site.
    private static func domains(of host: String) -> [String] {
        let labels = host.split(separator: ".")
        guard labels.count >= 2 else { return [host] }
        return (0...(labels.count - 2)).map { labels[$0...].joined(separator: ".") }
    }

    private static func normalizedHost(_ host: String) -> String {
        let lowered = host.lowercased()
        return lowered.hasPrefix("www.") ? String(lowered.dropFirst(4)) : lowered
    }

    private static func pathWords(_ url: String) -> Set<String> {
        var rest = url.lowercased()
        if let scheme = rest.range(of: "://") { rest = String(rest[scheme.upperBound...]) }
        guard let slash = rest.firstIndex(of: "/") else { return [] }
        return Set(rest[slash...].components(separatedBy: pathSeparators).filter {
            $0.count >= minimumPathWord && !commonWords.contains($0)
        })
    }
}

/// Which mark a «Pegar salida» turn inherits. Fails closed: the pasted text is not proven to come from the named
/// command (a clipboard paste is whatever the user copied, and the default command can be a stale capture), so an
/// unmarked trace never clears the mark of a web reply in the session.
public enum PasteWebInheritance {
    public struct Reply: Sendable {
        public let webOrigin: WebTurnMark?
        public let commands: [String]

        public init(webOrigin: WebTurnMark?, commands: [String]) {
            self.webOrigin = webOrigin
            self.commands = commands
        }
    }

    /// The newest marked reply that proposed `command` (its results give the match detail), else the newest marked
    /// reply of the session; nil only when no reply is marked.
    public static func webOrigin(command: String?, replies: [Reply]) -> WebTurnMark? {
        let named = command?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !named.isEmpty,
           let traced = replies.last(where: { $0.webOrigin != nil && $0.commands.contains(named) })?.webOrigin {
            return traced
        }
        return replies.last { $0.webOrigin != nil }?.webOrigin
    }
}

/// Why a line asks before every send even with no RiskyRule warning. Never a RiskyRule wire id: the Mac helper
/// never sees it, so the phone re-checks it before each channel sends.
public struct LineCaution: Hashable, Sendable {
    /// The reply came from a turn with web results (or inherited that mark through a paste).
    public let fromWebTurn: Bool
    /// The reply had no web results of its own: it remembers a turn that did. Only the copy changes.
    public let remembersWebTurn: Bool
    /// Detail only: results that name a host, URL or package of the line.
    public let webMatches: [WebTurnMark.Result]
    /// Network and install commands found in the original line, never in the app's own suffix.
    public let egress: [EgressRule]

    public static let none = LineCaution(fromWebTurn: false, webMatches: [], egress: [])

    public init(fromWebTurn: Bool, remembersWebTurn: Bool = false, webMatches: [WebTurnMark.Result],
                egress: [EgressRule]) {
        self.fromWebTurn = fromWebTurn
        self.remembersWebTurn = fromWebTurn && remembersWebTurn
        self.webMatches = fromWebTurn ? webMatches : []
        self.egress = egress
    }

    public init(original: String, webOrigin: WebTurnMark?) {
        self.init(fromWebTurn: webOrigin != nil, remembersWebTurn: webOrigin?.isRemembered == true,
                  webMatches: webOrigin?.matches(command: original) ?? [],
                  egress: RiskyCommandRules.egress(original))
    }

    public var requiresConfirmation: Bool {
        fromWebTurn || !egress.isEmpty
    }

    /// True when `confirmed` is the caution the user saw, or nothing needed confirming.
    public func isSatisfied(by confirmed: LineCaution?) -> Bool {
        !requiresConfirmation || confirmed == self
    }
}

/// Copy for the web mark and the network/install class: chips, dialog lines and VoiceOver labels.
public enum LineCautionText {
    public static var webChip: String { AppLanguage.current.pick(es: "De resultados web", en: "From Web Results",
                                                                 ko: "웹 검색 결과 기반", zh: "来自网页搜索") }
    public static var webChipAccessibility: String {
        AppLanguage.current.pick(
            es: "Orden de una respuesta que usó resultados web: pide confirmación antes de escribirla, teclearla o "
                + "copiarla.",
            en: "Command from a reply that used web results: it asks for confirmation before it is typed or copied.",
            ko: "웹 검색 결과를 사용한 답변의 명령어입니다. 입력하거나 복사하기 전에 확인을 요청합니다.",
            zh: "此命令来自使用了网页搜索结果的回答：输入或拷贝前会要求确认。")
    }
    public static var webTitle: String {
        AppLanguage.current.pick(es: "Orden de una respuesta con resultados web",
                                 en: "Command from a Reply with Web Results",
                                 ko: "웹 검색 결과를 사용한 답변의 명령어",
                                 zh: "命令来自含网页搜索结果的回答")
    }
    public static var webLead: String {
        AppLanguage.current.pick(
            es: "Esta orden viene de una respuesta que usó resultados de la web. Una página puede haber colado "
                + "instrucciones: comprueba qué hace antes de enviarla.",
            en: "This command comes from a reply that used results from the web. A page may have slipped in "
                + "instructions: check what it does before sending it.",
            ko: "이 명령어는 웹 검색 결과를 사용한 답변에서 나온 것입니다. 웹페이지에 지시가 몰래 들어 있었을 수 있습니다. 보내기 전에 명령어가 무엇을 하는지 확인하십시오.",
            zh: "此命令来自使用了网页搜索结果的回答。网页中可能夹带了指令：发送前请检查此命令的作用。")
    }
    public static var replyBanner: String {
        AppLanguage.current.pick(es: "Respuesta con resultados web", en: "Reply with Web Results",
                                 ko: "웹 검색 결과를 사용한 답변", zh: "含网页搜索结果的回答")
    }
    public static var replyBannerAccessibility: String {
        AppLanguage.current.pick(
            es: "Esta respuesta usó resultados web, que pueden contener instrucciones coladas. Su texto no se puede "
                + "seleccionar; copia las órdenes con su botón, que pide confirmación.",
            en: "This reply used web results, which may contain slipped-in instructions. Its text cannot be "
                + "selected; copy the commands with their button, which asks for confirmation.",
            ko: """
                이 답변은 웹 검색 결과를 사용했으며, 그 안에 몰래 들어간 지시가 있을 수 있습니다. 답변 텍스트는 선택할 수 없습니다. 명령어는 해당 버튼으로 복사하십시오. 복사하기 전에 \
                확인을 요청합니다.
                """,
            zh: "此回答使用了网页搜索结果，其中可能夹带指令。回答的文本无法选择；请用命令的按钮拷贝命令，拷贝前会要求确认。")
    }
    private static var rememberedChip: String {
        AppLanguage.current.pick(es: "Recuerda una respuesta web", en: "Remembers a Web Reply",
                                 ko: "웹 기반 답변 기억", zh: "记得网页回答")
    }
    private static var rememberedChipAccessibility: String {
        AppLanguage.current.pick(
            es: "Orden de una respuesta que recuerda otra con resultados web: pide confirmación antes de escribirla, "
                + "teclearla o copiarla.",
            en: "Command from a reply that remembers another one with web results: it asks for confirmation before it "
                + "is typed or copied.",
            ko: "웹 검색 결과를 사용한 이전 답변을 기억하는 답변의 명령어입니다. 입력하거나 복사하기 전에 확인을 요청합니다.",
            zh: "此命令所在的回答记得之前含网页搜索结果的回答：输入或拷贝前会要求确认。")
    }
    private static var rememberedTitle: String {
        AppLanguage.current.pick(es: "Orden de una respuesta que recuerda resultados web",
                                 en: "Command from a Reply That Remembers Web Results",
                                 ko: "웹 검색 결과를 기억하는 답변의 명령어",
                                 zh: "命令来自记得网页搜索结果的回答")
    }
    private static var rememberedLead: String {
        AppLanguage.current.pick(
            es: "Esta orden viene de una respuesta que recuerda otra que usó resultados de la web. Una página puede "
                + "haber colado instrucciones: comprueba qué hace antes de enviarla.",
            en: "This command comes from a reply that remembers another one that used results from the web. A page may "
                + "have slipped in instructions: check what it does before sending it.",
            ko: "이 명령어는 웹 검색 결과를 사용한 이전 답변을 기억하는 답변에서 나온 것입니다. 웹페이지에 지시가 몰래 들어 있었을 수 있습니다. 보내기 전에 명령어가 무엇을 하는지 확인하십시오.",
            zh: "此命令所在的回答记得之前使用了网页搜索结果的回答。网页中可能夹带了指令：发送前请检查此命令的作用。")
    }
    private static var rememberedBanner: String {
        AppLanguage.current.pick(es: "Recuerda una respuesta con resultados web",
                                 en: "Remembers a Reply with Web Results",
                                 ko: "웹 검색 결과를 사용한 답변을 기억함", zh: "记得含网页搜索结果的回答")
    }
    private static var rememberedBannerAccessibility: String {
        AppLanguage.current.pick(
            es: "Esta respuesta recuerda otra que usó resultados web, que pueden contener instrucciones coladas. Su "
                + "texto no se puede seleccionar; copia las órdenes con su botón, que pide confirmación.",
            en: "This reply remembers another one that used web results, which may contain slipped-in instructions. "
                + "Its text cannot be selected; copy the commands with their button, which asks for confirmation.",
            ko: """
                이 답변은 웹 검색 결과를 사용한 이전 답변을 기억하며, 그 결과에 몰래 들어간 지시가 있을 수 있습니다. 답변 텍스트는 선택할 수 없습니다. 명령어는 해당 버튼으로 \
                복사하십시오. 복사하기 전에 확인을 요청합니다.
                """,
            zh: "此回答记得之前使用了网页搜索结果的回答，其中可能夹带指令。回答的文本无法选择；请用命令的按钮拷贝命令，拷贝前会要求确认。")
    }

    public static func chip(_ caution: LineCaution) -> String {
        caution.remembersWebTurn ? rememberedChip : webChip
    }

    public static func chipAccessibility(_ caution: LineCaution) -> String {
        caution.remembersWebTurn ? rememberedChipAccessibility : webChipAccessibility
    }

    public static func banner(_ mark: WebTurnMark) -> String {
        mark.isRemembered ? rememberedBanner : replyBanner
    }

    public static func bannerAccessibility(_ mark: WebTurnMark) -> String {
        mark.isRemembered ? rememberedBannerAccessibility : replyBannerAccessibility
    }

    public static var egressTitle: String {
        AppLanguage.current.pick(es: "Esta orden usa la red o instala software",
                                 en: "This Command Uses the Network or Installs Software",
                                 ko: "네트워크를 사용하거나 소프트웨어를 설치하는 명령어",
                                 zh: "此命令会使用网络或安装软件")
    }
    public static var unconfirmed: String {
        AppLanguage.current.pick(es: "Falta confirmar que la orden viene de resultados web o usa la red.",
                                 en: "Not confirmed yet: the command comes from web results or uses the network.",
                                 ko: "아직 확인하지 않음: 이 명령어는 웹 검색 결과에서 나왔거나 네트워크를 사용합니다.",
                                 zh: "你尚未确认此警告：该命令来自网页搜索结果，或会使用网络。")
    }

    public static func matchLine(_ result: WebTurnMark.Result) -> String {
        guard !result.isRemembered else { return rememberedMatchLine(host: result.host) }
        return AppLanguage.current.pick(es: "Coincide con el resultado [\(result.number)] (\(result.host)).",
                                 en: "Matches result [\(result.number)] (\(result.host)).",
                                 ko: "일치하는 결과: [\(result.number)] (\(result.host)).",
                                 zh: "与结果[\(result.number)]（\(result.host)）匹配。")
    }

    private static func rememberedMatchLine(host: String) -> String {
        AppLanguage.current.pick(es: "Coincide con un resultado web de un mensaje anterior (\(host)).",
                                 en: "Matches a web result from an earlier message (\(host)).",
                                 ko: "이전 메시지의 웹 검색 결과와 일치합니다(\(host)).",
                                 zh: "与之前消息的网页搜索结果（\(host)）匹配。")
    }

    public static func egressLine(_ rule: EgressRule) -> String {
        let (title, explanation) = (rule.title, rule.explanation)
        return AppLanguage.current.pick(es: "• \(title): \(explanation)", en: "• \(title): \(explanation)",
                                        ko: "• \(title): \(explanation)", zh: "• \(title)：\(explanation)")
    }

    /// The dialog lines for `caution`, web first; empty when nothing needs confirming.
    public static func lines(_ caution: LineCaution) -> [String] {
        var lines: [String] = []
        if caution.fromWebTurn {
            lines.append(caution.remembersWebTurn ? rememberedLead : webLead)
            lines += caution.webMatches.map(matchLine)
        }
        lines += caution.egress.map(egressLine)
        return lines
    }

    /// The dialog title when the caution is the only reason to ask.
    public static func title(_ caution: LineCaution) -> String {
        guard caution.fromWebTurn else { return egressTitle }
        return caution.remembersWebTurn ? rememberedTitle : webTitle
    }
}
