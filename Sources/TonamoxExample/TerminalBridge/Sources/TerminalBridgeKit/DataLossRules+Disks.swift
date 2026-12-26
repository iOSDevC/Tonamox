import Foundation

// MARK: - Mirrors

extension DataLossRules {
    private static let rsyncSyntax = OptionSyntax(
        valuedOptions: "-e --rsh -f --filter -B --block-size -M --remote-option -T --temp-dir --exclude --include "
            + "--exclude-from --include-from --files-from --log-file --log-file-format --out-format --partial-dir "
            + "--backup-dir --suffix --compare-dest --copy-dest --link-dest --chmod --chown --usermap --groupmap "
            + "--bwlimit --max-size --min-size --max-delete --timeout --contimeout --port --password-file --info "
            + "--debug --iconv --modify-window --rsync-path --address --sockopts"
    )
    private static let rcloneSyntax = OptionSyntax(
        valuedOptions: "--config --transfers --checkers --log-file --log-level --bwlimit --exclude --exclude-from "
            + "--include --include-from -f --filter --filter-from --files-from --max-age --min-age --max-size "
            + "--min-size --max-delete --max-depth --backup-dir --suffix --retries --stats --tpslimit --user-agent"
    )
    private static let rcloneDeletions: Set<String> = ["sync", "delete", "purge"]

    static func deletesWhileSyncing(_ tool: ToolInvocation) -> Bool {
        switch tool.name {
        case "rsync":
            let parsed = ParsedArguments(tool.arguments, syntax: rsyncSyntax)
            let deletes = parsed.longOptions.contains { $0 == "--del" || $0 == "--delete" || $0.hasPrefix("--delete-") }
            return deletes && !parsed.has("n", "--dry-run") && !parsed.isOn("--list-only")
        case "rclone":
            let parsed = ParsedArguments(tool.arguments, syntax: rcloneSyntax)
            guard let verb = parsed.operands.first, rcloneDeletions.contains(verb) else { return false }
            return !parsed.has("n", "--dry-run") && !parsed.has("i", "--interactive")
        case "robocopy":
            let onlyLists = tool.arguments.contains { ["/l", "//l"].contains($0.lowercased()) }
            return !onlyLists && !windowsSwitches(tool.arguments, among: robocopySwitches)
                .isDisjoint(with: ["mir", "purge"])
        default:
            return false
        }
    }

    private static let robocopySwitches: Set<String> = [
        "mir", "purge", "e", "s", "z", "b", "zb", "j", "l", "np", "nfl", "ndl", "njh", "njs", "v", "mt", "r", "w", "xo",
        "xj", "copyall", "sec",
    ]
}

// MARK: - Disks

extension DataLossRules {
    /// One per tool: `-s` takes a value in newfs_msdos and none in newfs_hfs, where it would hide the disk.
    private static let newfsSyntaxes: [String: OptionSyntax] = [
        "newfs_hfs": OptionSyntax(valuedOptions: "-U -G -M -b -c -i -I -D -n -v"),
        "newfs_apfs": OptionSyntax(valuedOptions: "-o -b -s -q -r -v -U -G -S -R"),
        "newfs_msdos": OptionSyntax(valuedOptions: "-B -F -I -O -S -a -b -c -e -f -h -i -k -m -n -o -r -s -u -v"),
        "newfs_exfat": OptionSyntax(valuedOptions: "-I -S -a -b -c -n -s -v"),
        "newfs_udf": OptionSyntax(valuedOptions: "-b -D -E -m -p -r -s -S -t -v -U -G"),
    ]
    private static let extSyntax = OptionSyntax(
        valuedOptions: "-b -C -E -L -m -N -O -T -U -e -g -G -i -I -J -o -r -t -M -d"
    )
    private static let wipefsSyntax = OptionSyntax(valuedOptions: "-o --offset -O --output -t --types")

    private static let blkdiscardSyntax = OptionSyntax(valuedOptions: "-o --offset -l --length -p --step")

    static func formatsDisk(_ tool: ToolInvocation) -> Bool {
        let name = tool.name
        switch name {
        case _ where name.hasPrefix("mkfs.ext") || name == "mke2fs":
            // Only this family reads -n as a dry run; for mkfs.fat it is the volume name.
            let parsed = ParsedArguments(tool.arguments, syntax: extSyntax)
            return !parsed.letters.contains("n") && hasDevice(parsed, tool)
        case _ where name.hasPrefix("mkfs"):
            return hasDevice(ParsedArguments(tool.arguments), tool)
        case _ where name.hasPrefix("newfs"):
            let parsed = ParsedArguments(tool.arguments, syntax: newfsSyntaxes[name] ?? OptionSyntax())
            // -A adds a volume and keeps the others.
            let addsVolume = name == "newfs_apfs" && parsed.letters.contains("A")
            return !parsed.letters.contains("N") && !addsVolume && hasDevice(parsed, tool)
        case "wipefs":
            let parsed = ParsedArguments(tool.arguments, syntax: wipefsSyntax)
            return (parsed.has("a", "--all") || parsed.has("o", "--offset")) && !parsed.has("n", "--no-act")
        case "blkdiscard":
            return hasDevice(ParsedArguments(tool.arguments, syntax: blkdiscardSyntax), tool)
        case "sgdisk":
            let parsed = ParsedArguments(tool.arguments)
            let erases = parsed.has("Z", "--zap-all") || parsed.has("z", "--zap")
            return erases && !parsed.has("P", "--pretend")
        case "format", "format.com":
            return windowsPieces(tool.arguments).contains(where: isDriveLetter)
        case "format-volume", "clear-disk":
            return !isWhatIf(tool.arguments)
        default:
            return false
        }
    }

    private static func hasDevice(_ parsed: ParsedArguments, _ tool: ToolInvocation) -> Bool {
        !parsed.operands.isEmpty || tool.receivesOperands
    }

    /// `C:`
    private static func isDriveLetter(_ word: Substring) -> Bool {
        word.count == 2 && word.last == ":" && word.first?.isLetter == true && word.first?.isASCII == true
    }
}
