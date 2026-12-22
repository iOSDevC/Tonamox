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

        public init(number: Int, host: String, url: String) {
            self.number = number
            self.host = host
            self.url = url
        }
    }

    public let results: [Result]
    /// The typed question of the turn that searched; a word it already holds is never a match.
    public let question: String

    public init(results: [Result], question: String) {
        self.results = results
        self.question = question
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
    /// Detail only: results that name a host, URL or package of the line.
    public let webMatches: [WebTurnMark.Result]
    /// Network and install commands found in the original line, never in the app's own suffix.
    public let egress: [EgressRule]

    public static let none = LineCaution(fromWebTurn: false, webMatches: [], egress: [])

    public init(fromWebTurn: Bool, webMatches: [WebTurnMark.Result], egress: [EgressRule]) {
        self.fromWebTurn = fromWebTurn
        self.webMatches = fromWebTurn ? webMatches : []
        self.egress = egress
    }

    public init(original: String, webOrigin: WebTurnMark?) {
        self.init(fromWebTurn: webOrigin != nil, webMatches: webOrigin?.matches(command: original) ?? [],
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
    public static var webChip: String { AppLanguage.current.pick(es: "De resultados web", en: "From Web Results") }
    public static var webChipAccessibility: String {
        AppLanguage.current.pick(
            es: "Orden de una respuesta que usó resultados web: pide confirmación antes de escribirla, teclearla o "
                + "copiarla.",
            en: "Command from a reply that used web results: it asks for confirmation before it is typed or copied.")
    }
    public static var webTitle: String {
        AppLanguage.current.pick(es: "Orden de una respuesta con resultados web",
                                 en: "Command from a Reply with Web Results")
    }
    public static var webLead: String {
        AppLanguage.current.pick(
            es: "Esta orden viene de una respuesta que usó resultados de la web. Una página puede haber colado "
                + "instrucciones: comprueba qué hace antes de enviarla.",
            en: "This command comes from a reply that used results from the web. A page may have slipped in "
                + "instructions: check what it does before sending it.")
    }
    public static var replyBanner: String {
        AppLanguage.current.pick(es: "Respuesta con resultados web", en: "Reply with Web Results")
    }
    public static var replyBannerAccessibility: String {
        AppLanguage.current.pick(
            es: "Esta respuesta usó resultados web, que pueden contener instrucciones coladas. Su texto no se puede "
                + "seleccionar; copia las órdenes con su botón, que pide confirmación.",
            en: "This reply used web results, which may contain slipped-in instructions. Its text cannot be "
                + "selected; copy the commands with their button, which asks for confirmation.")
    }
    public static var egressTitle: String {
        AppLanguage.current.pick(es: "Esta orden usa la red o instala software",
                                 en: "This Command Uses the Network or Installs Software")
    }
    public static var unconfirmed: String {
        AppLanguage.current.pick(es: "Falta confirmar que la orden viene de resultados web o usa la red.",
                                 en: "Not confirmed yet: the command comes from web results or uses the network.")
    }

    public static func matchLine(_ result: WebTurnMark.Result) -> String {
        AppLanguage.current.pick(es: "Coincide con el resultado [\(result.number)] (\(result.host)).",
                                 en: "Matches result [\(result.number)] (\(result.host)).")
    }

    public static func egressLine(_ rule: EgressRule) -> String {
        "• " + rule.title + ": " + rule.explanation
    }

    /// The dialog lines for `caution`, web first; empty when nothing needs confirming.
    public static func lines(_ caution: LineCaution) -> [String] {
        var lines: [String] = []
        if caution.fromWebTurn {
            lines.append(webLead)
            lines += caution.webMatches.map(matchLine)
        }
        lines += caution.egress.map(egressLine)
        return lines
    }

    /// The dialog title when the caution is the only reason to ask.
    public static func title(_ caution: LineCaution) -> String {
        caution.fromWebTurn ? webTitle : egressTitle
    }
}
