import Foundation

extension DataLossRules {
    /// A command that another program on the line runs.
    struct WrappedCommand {
        enum Content {
            case words(ArraySlice<String>)
            case script(String)
        }

        let payload: Content
        let runsOnWindows: Bool
    }

    private static let folderRemovers: Set<String> = ["rmdir", "rd"]
    private static let fileRemovers: Set<String> = ["del", "erase"]
    private static let removeItemNames: Set<String> = ["remove-item", "ri"]
    private static let removalSwitches: Set<String> = ["s", "q", "f", "p", "a"]
    private static let powerShells: Set<String> = ["powershell", "pwsh"]
    private static let powerShellValued: Set<String> = [
        "-executionpolicy", "-ex", "-ep", "-version", "-windowstyle", "-w", "-inputformat", "-outputformat",
        "-configurationname", "-workingdirectory", "-wd", "-settingsfile",
    ]
    private static let wslSyntax = OptionSyntax(
        valuedOptions: "-d --distribution --distribution-id -u --user --cd --shell-type"
    )

    static func deletesOnWindows(_ tool: ToolInvocation) -> Bool {
        if let glued = gluedSwitches(tool.words.first) { return removes(glued.name, switches: glued.switches) }
        if blockRemovesItems(tool.words) { return true }
        let isRemover = folderRemovers.contains(tool.name) || fileRemovers.contains(tool.name)
        if isRemover, removes(tool.name, switches: windowsSwitches(tool.arguments, among: removalSwitches)) {
            return true
        }
        return removesItems(tool.name, tool.arguments)
    }

    // MARK: cmd

    /// `rd` keeps the contents of a folder unless `/s` is given; `del` asks less with `/q` and goes down with `/s`.
    private static func removes(_ name: String, switches: Set<String>) -> Bool {
        folderRemovers.contains(name) ? switches.contains("s") : !switches.isDisjoint(with: ["s", "q"])
    }

    /// `rd/s/q folder`: cmd needs no space before a switch.
    private static func gluedSwitches(_ word: String?) -> (name: String, switches: Set<String>)? {
        guard let word, word.contains("/") else { return nil }
        let parts = word.lowercased().split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard folderRemovers.contains(parts[0]) || fileRemovers.contains(parts[0]) else { return nil }
        let switches = Set(parts.dropFirst())
        return switches.isSubset(of: removalSwitches) ? (parts[0], switches) : nil
    }

    /// `C:\dir\ /s` reaches here as one word, because the shell lexer reads `\ ` as an escaped space.
    static func windowsPieces(_ arguments: ArraySlice<String>) -> [Substring] {
        arguments.flatMap { $0.split(separator: " ") }
    }

    /// Lowercased switches, also glued (`/s/q`), doubled for MSYS (`//s`) or with a value (`/a:h`). A word with any
    /// other part is a path.
    static func windowsSwitches(_ arguments: ArraySlice<String>, among known: Set<String>) -> Set<String> {
        windowsPieces(arguments).reduce(into: Set<String>()) { found, piece in
            guard piece.hasPrefix("/") else { return }
            let parts = piece.lowercased().split(separator: "/").map { part in String(part.prefix { $0 != ":" }) }
            if parts.allSatisfy(known.contains) { found.formUnion(parts) }
        }
    }

    // MARK: PowerShell

    private static func removesItems(_ name: String, _ arguments: ArraySlice<String>) -> Bool {
        let isAlias = folderRemovers.contains(name) || fileRemovers.contains(name)
        guard isAlias || removeItemNames.contains(name) else { return false }
        // `-r` means other things to a macOS or Linux program called `del`.
        let recurse = isAlias ? 4 : 2
        let removes = windowsPieces(arguments).contains { piece in
            isParameter(piece, "-recurse", shortest: recurse) || isParameter(piece, "-force", shortest: 3)
        }
        return removes && !isWhatIf(arguments)
    }

    /// PowerShell ignores case, accepts prefixes of a parameter and turns it off with `:$false`.
    private static func isParameter<Text: StringProtocol>(_ word: Text, _ name: String, shortest: Int) -> Bool {
        guard word.hasPrefix("-") else { return false }
        let spelled = word.lowercased().prefix { $0 != ":" && $0 != "}" && $0 != "," }
        return spelled.count >= shortest && name.hasPrefix(spelled) && !word.lowercased().hasSuffix(":$false")
    }

    /// Only a whole word counts: a file name that holds the text must not silence the question.
    static func isWhatIf(_ arguments: ArraySlice<String>) -> Bool {
        arguments.contains { isParameter($0, "-whatif", shortest: 3) || $0.lowercased() == "-wi" }
    }

    /// `ForEach-Object { Remove-Item -Recurse $_ }`: the verb is after a brace, not at the start.
    private static func blockRemovesItems(_ words: ArraySlice<String>) -> Bool {
        var verb: String?
        var start = words.startIndex
        for index in words.indices {
            let word = words[index]
            if let brace = word.lastIndex(of: "{") {
                if let verb, removesItems(verb, words[start..<index]) { return true }
                let glued = word[word.index(after: brace)...]
                verb = glued.isEmpty ? nil : blockVerb(glued)
                start = index + 1
            } else if verb == nil, start == index, index > words.startIndex {
                verb = blockVerb(word[...])
                start = index + 1
            }
        }
        return verb.map { removesItems($0, words[start...]) } ?? false
    }

    /// In PowerShell `rm` is `Remove-Item` too, and inside a block no other rule reads it.
    private static func blockVerb(_ word: Substring) -> String {
        let verb = word.lowercased()
        return verb == "rm" ? "del" : verb
    }

    // MARK: Commands inside a command

    /// `cmd /c`, `powershell -Command`, `wsl`, a batch `if exist x …` and `git submodule foreach`.
    static func wrappedCommand(_ tool: ToolInvocation) -> WrappedCommand? {
        switch tool.name {
        case "cmd":
            return commandPromptScript(tool.arguments).map { WrappedCommand(payload: $0, runsOnWindows: true) }
        case _ where powerShells.contains(tool.name):
            return powerShellScript(tool.arguments).map { WrappedCommand(payload: .script($0), runsOnWindows: true) }
        case "wsl":
            let words = skippingOptions(tool.arguments, wslSyntax)
            return WrappedCommand(payload: content(words), runsOnWindows: false)
        // Lowercase `if` and `do` are already skipped as shell keywords; cmd also takes `IF EXIST x RD /S x`.
        case "if", "do", "else":
            return WrappedCommand(payload: .words(tool.arguments), runsOnWindows: true)
        case "exist":
            return WrappedCommand(payload: .words(tool.arguments.dropFirst()), runsOnWindows: true)
        case "not" where tool.arguments.first?.lowercased() == "exist":
            return WrappedCommand(payload: .words(tool.arguments.dropFirst(2)), runsOnWindows: true)
        default:
            return submoduleCommand(tool).map { WrappedCommand(payload: content($0), runsOnWindows: false) }
        }
    }

    /// One quoted word is a script; several are a command whose arguments may hold any character.
    private static func content(_ words: ArraySlice<String>) -> WrappedCommand.Content {
        words.first?.contains(" ") == true ? .script(words.joined(separator: " ")) : .words(words)
    }

    /// What follows `/c` or `/k`, also written `//c` (MSYS) or glued: `/c"rd /s x"`.
    private static func commandPromptScript(_ arguments: ArraySlice<String>) -> WrappedCommand.Content? {
        guard let index = arguments.firstIndex(where: { word in
            !word.hasPrefix("/") || word.drop { $0 == "/" }.first.map { "cCkK".contains($0) } == true
        }) else { return nil }
        let word = arguments[index]
        guard word.hasPrefix("/") else { return nil }
        let glued = word.drop { $0 == "/" }.dropFirst()
        let rest = arguments[(index + 1)...]
        return glued.isEmpty ? content(rest) : .script(([String(glued)] + rest).joined(separator: " "))
    }

    /// PowerShell joins what follows `-Command` with spaces and runs it, whatever its quotes were.
    private static func powerShellScript(_ arguments: ArraySlice<String>) -> String? {
        var index = arguments.startIndex
        while index < arguments.endIndex {
            let word = arguments[index].lowercased()
            if !word.hasPrefix("-") && !word.hasPrefix("/") { break }
            index += 1
            let name = "-" + word.dropFirst()
            if name.count > 1, "-command".hasPrefix(name) { break }
            if name.hasPrefix("-e"), "-encodedcommand".hasPrefix(name) || name == "-ec" { return nil }
            if name.hasPrefix("-f"), "-file".hasPrefix(name) { return nil }
            if powerShellValued.contains(name) { index += 1 }
        }
        guard index < arguments.endIndex else { return nil }
        return arguments[index...].joined(separator: " ")
    }

    /// `C:\dir\"`, `C:\dir\ ` or `C:\dir\;`: a path whose last backslash the POSIX lexer reads as an escape.
    static func endsAWindowsPath(_ text: String) -> Bool {
        guard text.contains(":\\") || text.lowercased().contains("$env:") || text.contains("%\\") else { return false }
        return ["\\\"", "\\ ", "\\;", "\\&", "\\|"].contains(where: text.contains)
    }
}
