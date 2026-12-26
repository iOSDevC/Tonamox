import Foundation

/// One command after `sudo`, `env` and the other wrappers, as the data-loss rules read it.
struct ToolInvocation {
    /// Lowercased, without folder or `.exe`.
    let name: String
    /// The name as written and what follows it.
    let words: ArraySlice<String>
    let arguments: ArraySlice<String>
    /// `xargs` adds operands that are not on the line.
    let receivesOperands: Bool
    let command: ShellCommand

    init(name: String, words: ArraySlice<String>, receivesOperands: Bool, command: ShellCommand) {
        self.name = Self.toolName(name)
        self.words = words
        self.arguments = words.dropFirst()
        self.receivesOperands = receivesOperands
        self.command = command
    }

    init(
        words: ArraySlice<String>,
        resolved: (names: [String], arguments: ArraySlice<String>),
        command: ShellCommand
    ) {
        let start = resolved.arguments.startIndex - 1
        let hasWords = words.indices.contains(start)
        self.init(
            name: resolved.names.last ?? "",
            words: hasWords ? words[start...] : [],
            receivesOperands: resolved.names.contains("xargs"),
            command: command
        )
    }

    private static func toolName(_ name: String) -> String {
        let base = name.split(separator: "\\").last ?? ""
        return base.hasSuffix(".exe") ? String(base.dropLast(4)) : String(base)
    }
}

/// Options and operands read the getopt way: option values are skipped and `--` ends the options.
struct ParsedArguments {
    /// Letters of the short options, clusters included.
    private(set) var letters: Set<Character> = []
    /// Long options as written, with their `=value`.
    private(set) var longOptions: [String] = []
    /// Everything that is not an option, before and after `--`.
    private(set) var operands: [String] = []
    /// Nil when there is no `--`.
    private(set) var operandsAfterTerminator: ArraySlice<String>?

    init(_ arguments: ArraySlice<String>, syntax: OptionSyntax = OptionSyntax()) {
        var index = arguments.startIndex
        while index < arguments.endIndex, operandsAfterTerminator == nil {
            let word = arguments[index]
            index += 1
            if word == "--" {
                operandsAfterTerminator = arguments[index...]
            } else if !word.hasPrefix("-") || word == "-" {
                operands.append(word)
            } else if word.hasPrefix("--") {
                longOptions.append(word)
                if syntax.valued.contains(word) { index += 1 }
            } else {
                insertCluster(word.dropFirst(), valuedLetters: syntax.valuedLetters)
                if ShellCommandParser.clusterTakesNextWord(word, letters: syntax.valuedLetters) { index += 1 }
            }
        }
        operands.append(contentsOf: operandsAfterTerminator ?? [])
    }

    private mutating func insertCluster(_ cluster: Substring, valuedLetters: Set<Character>) {
        guard let valued = cluster.firstIndex(where: valuedLetters.contains) else {
            letters.formUnion(cluster)
            return
        }
        letters.formUnion(cluster[...valued])
    }

    /// Whether `--name` is on; the last spelling wins among `--name`, `--name=false` and `--no-name`. git accepts
    /// prefixes of a long option: `shortest` is the length from which one counts.
    func isOn(_ name: String, shortest: Int? = nil) -> Bool {
        let negated = "--no-" + name.dropFirst(2)
        return longOptions.reduce(false) { state, option in
            let spelled = option.prefix { $0 != "=" }
            if spelled == negated { return false }
            let isAbbreviation = shortest.map { spelled.count >= $0 && name.hasPrefix(spelled) } ?? false
            guard spelled == name || isAbbreviation else { return state }
            return !Self.offValues.contains(String(option.dropFirst(spelled.count + 1)).lowercased())
        }
    }

    private static let offValues: Set<String> = ["false", "none", "no", "0"]

    func has(_ letter: Character, _ name: String, shortest: Int? = nil) -> Bool {
        letters.contains(letter) || isOn(name, shortest: shortest)
    }

    var isDryRun: Bool { has("n", "--dry-run", shortest: 5) }
}

extension OptionSyntax {
    /// Options that take a value, separated by spaces: "-C --git-dir".
    init(valuedOptions: String) {
        let names = valuedOptions.split(separator: " ").map(String.init)
        self.init(
            valued: Set(names),
            valuedLetters: Set(names.filter { $0.count == 2 }.compactMap(\.last))
        )
    }
}

/// Commands that delete work, data, resources or disks. Their kinds are `RiskyRule`s; one file per family.
enum DataLossRules {
    static let kinds: Set<RiskyRule> = [
        .gitDiscardChanges, .gitDeleteHistory, .databaseDelete, .containerDelete, .cloudDelete, .syncDelete,
        .formatDisk, .windowsDelete,
    ]

    static func matches(_ invocation: ToolInvocation) -> Set<RiskyRule> {
        let tool = withoutRunners(invocation)
        var found = gitMatches(tool)
        if deletesFromDatabase(tool) { found.insert(.databaseDelete) }
        if deletesContainers(tool) { found.insert(.containerDelete) }
        if deletesInCloud(tool) { found.insert(.cloudDelete) }
        if deletesWhileSyncing(tool) { found.insert(.syncDelete) }
        if formatsDisk(tool) { found.insert(.formatDisk) }
        if deletesOnWindows(tool) { found.insert(.windowsDelete) }
        return found
    }

    // MARK: Runners

    struct Runner {
        /// Subcommands after which the tool is written.
        var verbs: Set<String> = []
        /// The tool may follow with no subcommand: `yarn prisma`.
        var runsDirectly = false
        var syntax = OptionSyntax()
    }

    /// Kept apart from `ShellCommandParser.wrappers`, which `EgressRule` reads.
    static let runners: [String: Runner] = [
        "npx": Runner(runsDirectly: true, syntax: OptionSyntax(valuedOptions: "-p --package -w --workspace")),
        "pnpx": Runner(runsDirectly: true),
        "bunx": Runner(runsDirectly: true),
        "uvx": Runner(runsDirectly: true, syntax: OptionSyntax(valuedOptions: "--from --with -p --python")),
        "npm": Runner(verbs: ["exec", "x"], syntax: OptionSyntax(valuedOptions: "--package -w --workspace --prefix")),
        "pnpm": Runner(verbs: ["exec", "dlx"], runsDirectly: true,
                       syntax: OptionSyntax(valuedOptions: "-C --dir -F --filter --package")),
        "yarn": Runner(verbs: ["exec", "dlx", "run"], runsDirectly: true,
                       syntax: OptionSyntax(valuedOptions: "--cwd -p --package")),
        "bun": Runner(verbs: ["x", "run"], runsDirectly: true, syntax: OptionSyntax(valuedOptions: "--cwd")),
        "bundle": Runner(verbs: ["exec"]),
        "poetry": Runner(verbs: ["run"], syntax: OptionSyntax(valuedOptions: "-C --directory -P --project")),
        "pipenv": Runner(verbs: ["run"]),
        "uv": Runner(verbs: ["run"], syntax: OptionSyntax(
            valuedOptions: "--with -p --python --directory --project --env-file --extra --group --package")),
    ]
    private static let pythonSyntax = OptionSyntax(valuedOptions: "-W -X")

    private static func withoutRunners(_ invocation: ToolInvocation) -> ToolInvocation {
        var tool = invocation
        while let inner = runTool(tool) { tool = inner }
        return tool
    }

    /// The tool that `npx`, `bundle exec`, `python manage.py`… start; nil when `tool` is not a runner.
    private static func runTool(_ tool: ToolInvocation) -> ToolInvocation? {
        if tool.name.hasPrefix("python") { return pythonTool(tool) }
        guard let runner = runners[tool.name] else { return nil }
        var rest = skippingOptions(tool.arguments, runner.syntax)
        if let first = rest.first, runner.verbs.contains(first) {
            rest = skippingOptions(rest.dropFirst(), runner.syntax)
        } else if !runner.runsDirectly {
            return nil
        }
        return inner(rest, of: tool)
    }

    private static func pythonTool(_ tool: ToolInvocation) -> ToolInvocation? {
        let rest = skippingOptions(tool.arguments, pythonSyntax)
        if let module = tool.arguments.firstIndex(of: "-m"), module < rest.startIndex { return inner(rest, of: tool) }
        guard let script = rest.first, ShellCommandParser.basename(script) == "manage.py" else { return nil }
        return inner(rest, of: tool)
    }

    private static func inner(_ words: ArraySlice<String>, of tool: ToolInvocation) -> ToolInvocation? {
        let resolved = ShellCommandParser.resolve(words)
        guard let name = resolved.names.last else { return nil }
        let start = resolved.arguments.startIndex - 1
        guard words.indices.contains(start) else { return nil }
        // `prisma@latest` is the package `prisma`.
        let version = name.dropFirst().firstIndex(of: "@") ?? name.endIndex
        return ToolInvocation(
            name: String(name[..<version]),
            words: words[start...],
            receivesOperands: tool.receivesOperands || resolved.names.contains("xargs"),
            command: tool.command
        )
    }

    static func skippingOptions(_ words: ArraySlice<String>, _ syntax: OptionSyntax) -> ArraySlice<String> {
        words[ShellCommandParser.skipOptions(words, from: words.startIndex, syntax: syntax)...]
    }

    /// Operands of a tool whose global options may be written before or after its verbs.
    static func operands(_ tool: ToolInvocation, _ syntax: OptionSyntax) -> [String] {
        ParsedArguments(tool.arguments, syntax: syntax).operands
    }
}
