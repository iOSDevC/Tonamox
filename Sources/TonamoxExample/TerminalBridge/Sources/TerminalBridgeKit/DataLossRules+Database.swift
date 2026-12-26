import Foundation

extension DataLossRules {
    static let sqlClients: Set<String> = [
        "psql", "pgcli", "mysql", "mariadb", "mycli", "sqlite3", "sqlite", "duckdb", "clickhouse-client",
        "clickhouse-local", "sqlcmd", "snowsql", "cqlsh", "usql", "trino",
    ]
    private static let hashCommentClients: Set<String> = ["mysql", "mariadb", "mycli"]
    /// Clients that take SQL only after one of these subcommands.
    private static let sqlSubcommands: [String: Set<String>] = [
        "clickhouse": ["client", "local"], "bq": ["query"], "cockroach": ["sql"],
    ]
    private static let bigQuerySyntax = OptionSyntax(
        valuedOptions: "--project_id --location --dataset_id --format --bigqueryrc"
    )
    private static let redisSyntax = OptionSyntax(
        valuedOptions: "-h -p -s -a -u -r -i -n -d -D -X -t --user --pass --sni --cacert --cacertdir --cert --key "
            + "--eval --pattern --count"
    )
    private static let dropdbSyntax = OptionSyntax(
        valuedOptions: "-h --host -p --port -U --username -O --maintenance-db"
    )
    private static let mysqladminSyntax = OptionSyntax(
        valuedOptions: "-u --user -h --host -P --port -S --socket --defaults-file --defaults-extra-file"
    )
    private static let prismaSyntax = OptionSyntax(valuedOptions: "--schema --config")
    private static let alembicSyntax = OptionSyntax(valuedOptions: "-c --config -n --name -x")
    private static let supabaseSyntax = OptionSyntax(valuedOptions: "--workdir --profile -o --output --network-id")
    private static let djangoSyntax = OptionSyntax(valuedOptions: "--settings --pythonpath -v --verbosity --database")
    private static let echoOptions: Set<String> = ["-n", "-e", "-E", "-ne", "-en"]
    private static let railsTasks = ["db:drop", "db:reset", "db:migrate:reset"]
    /// mongosh runs JavaScript; compared without strings or spaces.
    private static let mongoDeletions = [
        ".dropDatabase(", "dropDatabase:", ".drop(", ".deleteMany({})", ".deleteMany()", ".remove({})",
    ]

    static func deletesFromDatabase(_ tool: ToolInvocation) -> Bool {
        switch tool.name {
        case _ where sqlClients.contains(tool.name):
            let hashComments = hashCommentClients.contains(tool.name)
            return databaseTexts(tool).contains { SQLScanner.deletes($0, hashComments: hashComments) }
        case _ where sqlSubcommands[tool.name] != nil:
            let parsed = ParsedArguments(tool.arguments, syntax: bigQuerySyntax)
            let takesSQL = parsed.operands.first.map { sqlSubcommands[tool.name]?.contains($0) == true } ?? false
            return takesSQL && !parsed.isOn("--dry_run") && databaseTexts(tool).contains { SQLScanner.deletes($0) }
        case "mongosh", "mongo":
            return databaseTexts(tool).contains { text in
                let code = SQLScanner.withoutStringsAndSpaces(text)
                return mongoDeletions.contains(where: code.contains)
            }
        case "redis-cli", "valkey-cli":
            let typed = operands(tool, redisSyntax).first.map { [$0] } ?? []
            let lines = standardInputTexts(tool).flatMap { $0.split(separator: "\n") }
            return (typed + lines.compactMap { $0.split(separator: " ").first.map(String.init) }).contains { word in
                ["flushall", "flushdb"].contains(word.lowercased())
            }
        case "dropdb":
            return tool.receivesOperands || !operands(tool, dropdbSyntax).isEmpty
        case "mysqladmin", "mariadb-admin":
            return operands(tool, mysqladminSyntax).contains { $0.lowercased() == "drop" }
        default:
            return resetsWithMigrations(tool)
        }
    }

    private static func resetsWithMigrations(_ tool: ToolInvocation) -> Bool {
        switch tool.name {
        case "prisma":
            let parsed = ParsedArguments(tool.arguments, syntax: prismaSyntax)
            if parsed.operands.starts(with: ["migrate", "reset"]) { return true }
            let losesData = parsed.isOn("--force-reset") || parsed.isOn("--accept-data-loss")
            return parsed.operands.starts(with: ["db", "push"]) && losesData
        case "alembic":
            let parsed = ParsedArguments(tool.arguments, syntax: alembicSyntax)
            return parsed.operands.first == "downgrade" && !parsed.isOn("--sql")
        case "supabase":
            return operands(tool, supabaseSyntax).starts(with: ["db", "reset"])
        case "rails", "rake":
            let parsed = ParsedArguments(tool.arguments)
            let onlyLists = !parsed.letters.isDisjoint(with: ["n", "T", "P"]) || parsed.isOn("--dry-run")
                || parsed.isOn("--tasks")
            return !onlyLists && parsed.operands.contains { task in
                railsTasks.contains { task == $0 || task.hasPrefix($0 + ":") || task.hasPrefix($0 + "[") }
            }
        case "manage.py", "django-admin":
            return operands(tool, djangoSyntax).first == "flush"
        default:
            return false
        }
    }

    /// Text the client may run: its arguments, option values attached to their option, and its standard input.
    private static func databaseTexts(_ tool: ToolInvocation) -> [String] {
        tool.arguments.compactMap(attachedText) + standardInputTexts(tool)
    }

    /// `--command=SQL` and `-eSQL` hold their text after the option name.
    private static func attachedText(_ word: String) -> String? {
        guard word.hasPrefix("-") else { return word }
        guard word.hasPrefix("--") else { return String(word.dropFirst(2)) }
        return word.firstIndex(of: "=").map { String(word[word.index(after: $0)...]) }
    }

    /// Here-strings, and what `echo` or `printf` writes into the pipe.
    private static func standardInputTexts(_ tool: ToolInvocation) -> [String] {
        let writer = ShellCommandParser.resolve(tool.command.upstreamWords[...])
        guard let name = writer.names.last, ["echo", "printf"].contains(name) else { return tool.command.hereStrings }
        let written = writer.arguments.drop(while: echoOptions.contains).joined(separator: " ")
        return tool.command.hereStrings + [written.replacingOccurrences(of: "\\n", with: "\n")]
    }
}

/// Reads SQL enough to tell `DROP TABLE t` from a string, a comment or a column that only holds the word.
struct SQLScanner {
    private enum Token: Equatable {
        case word(String)
        /// A quoted string or name; its text does not count.
        case quoted
        case open
        case close
        case end
    }

    private static let droppable: Set<String> = [
        "table", "database", "schema", "view", "materialized", "index", "column", "partition", "keyspace", "tablespace",
        "sequence", "type", "function", "procedure", "trigger", "extension", "user", "role", "owned", "dictionary",
    ]
    /// What `ALTER TABLE … DROP` can remove without deleting rows or columns.
    private static let rowlessDrops: Set<String> = [
        "constraint", "index", "key", "primary", "foreign", "check", "default", "not", "expression", "identity",
        "trigger", "projection", "statistics",
    ]

    private let characters: [Character]
    private let backslashEscapes: Bool
    private let hashComments: Bool
    private var index = 0
    private var word = ""
    private var tokens: [Token] = []

    private init(_ text: String, backslashEscapes: Bool, hashComments: Bool = false) {
        characters = Array(text)
        self.backslashEscapes = backslashEscapes
        self.hashComments = hashComments
    }

    /// `DROP`, `TRUNCATE`, `DELETE` without `WHERE`, or `ALTER TABLE … DROP` of a column.
    /// `hashComments`: `#` starts a comment, as in MySQL; in PostgreSQL it is an operator.
    static func deletes(_ text: String, hashComments: Bool = false) -> Bool {
        if hasDeletion(tokenize(text, backslashEscapes: false, hashComments: hashComments)) { return true }
        // MySQL reads `\'` as a quote inside the string and PostgreSQL does not, so both readings count.
        guard text.contains("\\") else { return false }
        return hasDeletion(tokenize(text, backslashEscapes: true, hashComments: hashComments))
    }

    static func withoutStringsAndSpaces(_ text: String) -> String {
        var scanner = SQLScanner(text, backslashEscapes: true)
        var code = ""
        while scanner.index < scanner.characters.count {
            let character = scanner.characters[scanner.index]
            scanner.index += 1
            if "'\"`".contains(character) {
                scanner.skipQuoted(until: character)
            } else if !character.isWhitespace {
                code.append(character)
            }
        }
        return code
    }

    // MARK: Tokens

    private static func tokenize(_ text: String, backslashEscapes: Bool, hashComments: Bool) -> [Token] {
        var scanner = SQLScanner(text, backslashEscapes: backslashEscapes, hashComments: hashComments)
        while scanner.index < scanner.characters.count { scanner.readToken() }
        scanner.flushWord()
        scanner.tokens.append(.end)
        return scanner.tokens
    }

    private func peek(_ offset: Int) -> Character? {
        index + offset < characters.count ? characters[index + offset] : nil
    }

    private mutating func readToken() {
        let character = characters[index]
        if (character == "-" && peek(1) == "-") || (hashComments && character == "#") {
            flushWord()
            skip { $0 != "\n" }
            return
        }
        // MySQL runs what `/*! … */` holds.
        if character == "/", peek(1) == "*", peek(2) != "!" {
            flushWord()
            skipBlockComment()
            return
        }
        index += 1
        switch character {
        case "'", "\"", "`":
            flushWord()
            skipQuoted(until: character)
            tokens.append(.quoted)
        case "(": endWord(with: .open)
        case ")": endWord(with: .close)
        case ";": endWord(with: .end)
        // Kept inside words so `drop.sql` and `drop-old` are not the verb.
        case _ where character.isLetter || character.isNumber || "_.-/".contains(character):
            word.append(character)
        default:
            flushWord()
        }
    }

    private mutating func flushWord() {
        guard !word.isEmpty else { return }
        tokens.append(.word(word.lowercased()))
        word.removeAll(keepingCapacity: true)
    }

    private mutating func endWord(with token: Token) {
        flushWord()
        tokens.append(token)
    }

    private mutating func skip(while condition: (Character) -> Bool) {
        while index < characters.count, condition(characters[index]) { index += 1 }
    }

    private mutating func skipBlockComment() {
        index += 2
        while index < characters.count, !(characters[index] == "*" && peek(1) == "/") { index += 1 }
        index += 2
    }

    /// A doubled quote closes one string and opens the next, which reads the same.
    private mutating func skipQuoted(until quote: Character) {
        while index < characters.count, characters[index] != quote {
            index += backslashEscapes && characters[index] == "\\" ? 2 : 1
        }
        index += 1
    }

    // MARK: Statements

    private struct Statement {
        var words = 0
        var first = ""
        var depth = 0
        var altersTable = false
        var analyzes = false
        var deletes = false
        /// Depths of the `DELETE`s that have no `WHERE` yet.
        var openDeletes: [Int] = []

        var isDeletion: Bool {
            let onlyPlans = first == "explain" && !analyzes
            return !onlyPlans && (deletes || !openDeletes.isEmpty)
        }
    }

    private static func hasDeletion(_ tokens: [Token]) -> Bool {
        var statement = startStatement()
        for (position, token) in tokens.enumerated() {
            switch token {
            case .end:
                if statement.isDeletion { return true }
                statement = startStatement()
            case .open:
                statement.depth += 1
            case .close:
                if statement.openDeletes.last == statement.depth { statement.deletes = true }
                statement.depth -= 1
            case .quoted:
                statement.words += 1
            case .word(let word):
                read(word, before: tokens[position + 1], in: &statement)
            }
        }
        return false
    }

    private static func startStatement() -> Statement { Statement() }

    /// The last token is always `.end`, so every word has a next one.
    private static func read(_ word: String, before next: Token, in statement: inout Statement) {
        statement.words += 1
        let isFirst = statement.words == 1
        if isFirst { statement.first = word }
        let following: String? = if case .word(let text) = next { text } else { nil }
        let hasObject = following != nil || next == .quoted
        switch word {
        case "table" where statement.first == "alter":
            statement.altersTable = true
        case "analyze":
            statement.analyzes = true
        case "drop" where statement.altersTable:
            if hasObject, !rowlessDrops.contains(following ?? "") { statement.deletes = true }
        case "drop":
            if isFirst ? hasObject : droppable.contains(following ?? "") { statement.deletes = true }
        case "truncate":
            if isFirst ? hasObject : following == "table" || following == "partition" { statement.deletes = true }
        case "delete":
            if isFirst ? hasObject : following == "from" { statement.openDeletes.append(statement.depth) }
        case "where":
            if statement.openDeletes.last == statement.depth { statement.openDeletes.removeLast() }
        default:
            break
        }
    }
}
