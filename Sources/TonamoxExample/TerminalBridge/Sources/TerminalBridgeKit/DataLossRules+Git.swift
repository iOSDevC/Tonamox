import Foundation

extension DataLossRules {
    private static let gitSyntax = OptionSyntax(
        valuedOptions: "-C -c --git-dir --work-tree --namespace --config-env --attr-source"
    )
    private static let checkoutSyntax = OptionSyntax(valuedOptions: "-b -B --orphan --conflict --pathspec-from-file")
    private static let switchSyntax = OptionSyntax(
        valuedOptions: "-c -C --create --force-create --orphan --conflict"
    )
    private static let restoreSyntax = OptionSyntax(valuedOptions: "-s --source --conflict --pathspec-from-file")
    private static let cleanSyntax = OptionSyntax(valuedOptions: "-e --exclude")
    private static let pushSyntax = OptionSyntax(valuedOptions: "-o --push-option --repo --receive-pack --exec")
    private static let branchSyntax = OptionSyntax(valuedOptions: "-u --set-upstream-to --sort --format --points-at")
    private static let submoduleSyntax = OptionSyntax(
        valuedOptions: "--reference --ref-format --depth -j --jobs --filter"
    )
    private static let updateRefSyntax = OptionSyntax(valuedOptions: "-m")
    private static let reflogDeletions: Set<String> = ["expire", "delete", "drop"]
    private static let immediatePruning: Set<String> = ["--prune=now", "--prune=all"]

    /// `git checkout WORD` restores a file only when WORD is not a branch; these endings are rarely one.
    private static let fileExtensions: Set<String> = [
        "sh", "bash", "zsh", "swift", "py", "ipynb", "js", "jsx", "mjs", "cjs", "ts", "tsx", "vue", "json", "jsonl",
        "md", "txt", "csv", "yml", "yaml", "toml", "ini", "cfg", "conf", "c", "h", "m", "mm", "cc", "cpp", "hpp", "cs",
        "go", "rs", "rb", "java", "kt", "kts", "php", "lua", "css", "scss", "html", "plist", "xml", "sql", "tf",
        "gradle", "xcstrings", "strings", "pbxproj", "svg", "png", "jpg",
    ]

    static func gitMatches(_ tool: ToolInvocation) -> Set<RiskyRule> {
        if tool.name == "git-filter-repo" { return rewritesWithFilterRepo(tool.arguments) ? [.gitDeleteHistory] : [] }
        guard tool.name == "git" else { return [] }
        let rest = skippingOptions(tool.arguments, gitSyntax)
        guard let subcommand = rest.first else { return [] }
        let arguments = rest.dropFirst()
        var found = Set<RiskyRule>()
        if discardsChanges(subcommand, arguments, tool: tool) { found.insert(.gitDiscardChanges) }
        if deletesHistory(subcommand, arguments) { found.insert(.gitDeleteHistory) }
        return found
    }

    /// The command that `git submodule foreach` runs in each submodule.
    static func submoduleCommand(_ tool: ToolInvocation) -> ArraySlice<String>? {
        guard tool.name == "git" else { return nil }
        let rest = skippingOptions(tool.arguments, gitSyntax)
        guard rest.first == "submodule" else { return nil }
        let verb = skippingOptions(rest.dropFirst(), gitSyntax)
        return verb.first == "foreach" ? skippingOptions(verb.dropFirst(), gitSyntax) : nil
    }

    // MARK: Uncommitted work

    private static func discardsChanges(
        _ subcommand: String,
        _ arguments: ArraySlice<String>,
        tool: ToolInvocation
    ) -> Bool {
        switch subcommand {
        case "reset":
            let parsed = ParsedArguments(arguments)
            return parsed.isOn("--hard", shortest: 4) || parsed.isOn("--merge", shortest: 4)
        case "checkout":
            return checkoutDiscards(arguments, receivesOperands: tool.receivesOperands)
        case "switch":
            let parsed = ParsedArguments(arguments, syntax: switchSyntax)
            return parsed.has("f", "--force") || parsed.isOn("--discard-changes", shortest: 5)
        case "restore":
            return restoreDiscards(arguments, receivesOperands: tool.receivesOperands)
        case "clean":
            let parsed = ParsedArguments(arguments, syntax: cleanSyntax)
            // `-c clean.requireForce=false` makes -f unnecessary.
            let needsNoForce = tool.arguments.contains { $0.lowercased().hasSuffix("clean.requireforce=false") }
            let deletes = needsNoForce || parsed.has("f", "--force", shortest: 3)
            return deletes && !parsed.isDryRun && !parsed.has("i", "--interactive", shortest: 3)
        case "stash":
            return arguments.first == "drop" || arguments.first == "clear"
        case "worktree":
            return arguments.first == "remove" && ParsedArguments(arguments).has("f", "--force", shortest: 3)
        case "rm":
            let parsed = ParsedArguments(arguments)
            return parsed.has("f", "--force", shortest: 3) && !parsed.isOn("--cached", shortest: 3) && !parsed.isDryRun
        case "submodule":
            let verb = skippingOptions(arguments, gitSyntax)
            guard verb.first == "deinit" || verb.first == "update" else { return false }
            return ParsedArguments(verb.dropFirst(), syntax: submoduleSyntax).has("f", "--force")
        case "read-tree":
            let parsed = ParsedArguments(arguments)
            return parsed.isOn("--reset") && parsed.letters.contains("u")
        default:
            return false
        }
    }

    private static func checkoutDiscards(_ arguments: ArraySlice<String>, receivesOperands: Bool) -> Bool {
        let parsed = ParsedArguments(arguments, syntax: checkoutSyntax)
        if parsed.has("p", "--patch", shortest: 5) { return false }
        if parsed.has("f", "--force", shortest: 3) { return true }
        let createsBranch = !parsed.letters.isDisjoint(with: ["b", "B"]) || parsed.isOn("--orphan", shortest: 4)
        guard !createsBranch else { return false }
        // Each of these only applies to files.
        let namesFiles = ["--ours", "--theirs", "--pathspec-from-file"].contains { parsed.isOn($0) }
        if namesFiles { return true }
        if let files = parsed.operandsAfterTerminator { return !files.isEmpty || receivesOperands }
        guard let first = parsed.operands.first else { return receivesOperands }
        return parsed.operands.count > 1 || isPathLike(first)
    }

    private static func restoreDiscards(_ arguments: ArraySlice<String>, receivesOperands: Bool) -> Bool {
        let parsed = ParsedArguments(arguments, syntax: restoreSyntax)
        if parsed.has("p", "--patch", shortest: 5) { return false }
        let onlyIndex = parsed.has("S", "--staged", shortest: 5) && !parsed.has("W", "--worktree", shortest: 3)
        guard !onlyIndex else { return false }
        return receivesOperands || !parsed.operands.isEmpty || parsed.isOn("--pathspec-from-file")
    }

    /// Spellings that cannot be a branch (git-check-ref-format), plus known file extensions.
    static func isPathLike(_ word: String) -> Bool {
        let cannotBeBranch = ["/", "~/", ":"].contains(where: word.hasPrefix) || word.hasSuffix("/")
            || word.contains { "*?[\\".contains($0) }
        if cannotBeBranch { return true }
        let components = word.split(separator: "/")
        if components.contains(where: { $0.hasPrefix(".") || $0.hasSuffix(".lock") }) { return true }
        guard let name = components.last, let dot = name.lastIndex(of: ".") else { return false }
        return fileExtensions.contains(name[name.index(after: dot)...].lowercased())
    }

    // MARK: Branches and history

    private static func deletesHistory(_ subcommand: String, _ arguments: ArraySlice<String>) -> Bool {
        switch subcommand {
        case "filter-branch":
            return true
        case "filter-repo":
            return rewritesWithFilterRepo(arguments)
        case "branch":
            return branchDeletes(arguments)
        // Both move an existing branch, which leaves its commits with no branch, as `branch -D` does.
        case "checkout":
            return ParsedArguments(arguments, syntax: checkoutSyntax).letters.contains("B")
        case "switch":
            return ParsedArguments(arguments, syntax: switchSyntax).has("C", "--force-create", shortest: 8)
        case "push":
            return pushDeletes(arguments)
        case "reflog":
            guard let verb = arguments.first, reflogDeletions.contains(verb) else { return false }
            return !ParsedArguments(arguments).isDryRun
        case "gc":
            return arguments.contains(where: immediatePruning.contains)
        case "update-ref":
            return ParsedArguments(arguments, syntax: updateRefSyntax).letters.contains("d")
        default:
            return false
        }
    }

    private static func rewritesWithFilterRepo(_ arguments: ArraySlice<String>) -> Bool {
        let parsed = ParsedArguments(arguments)
        return !parsed.longOptions.isEmpty && !["--analyze", "--dry-run", "--help", "--version"].contains {
            parsed.isOn($0)
        }
    }

    private static func branchDeletes(_ arguments: ArraySlice<String>) -> Bool {
        let parsed = ParsedArguments(arguments, syntax: branchSyntax)
        return parsed.letters.contains("D") || parsed.has("f", "--force", shortest: 4)
    }

    private static func pushDeletes(_ arguments: ArraySlice<String>) -> Bool {
        let parsed = ParsedArguments(arguments, syntax: pushSyntax)
        if parsed.has("n", "--dry-run", shortest: 4) { return false }
        let deletes = parsed.has("d", "--delete", shortest: 4) || parsed.isOn("--mirror", shortest: 3)
            || parsed.isOn("--prune", shortest: 5)
        // `:branch` pushes nothing to it, which deletes it; `:` alone pushes the matching branches.
        return deletes || parsed.operands.contains { refspec in
            let target = refspec.drop { $0 == "+" }
            return target.hasPrefix(":") && target.count > 1
        }
    }
}
