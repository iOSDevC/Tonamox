import Foundation

/// Raw values are stable wire ids carried in `acknowledgedWarnings`. Misses aliases, functions, "$cmd", base64,
/// `env -S`, commands sent through ssh, `docker exec` or `kubectl exec`, SQL and scripts read from a file, a file with
/// an unusual ending in `git checkout FILE`, `git branch -M`, and tools the `DataLossRules` files do not name. The real
/// control is the owner reading the line.
public enum RiskyRule: String, CaseIterable, Codable, Sendable {
    case sudo
    case rmRecursiveForce
    case pipeToShell
    case gitForcePush
    case osascript
    case launchctl
    case dd
    case diskutilErase
    case recursiveChmodChown
    case diskDeviceRedirect
    case killall
    case defaultsWrite
    case killEveryProcess
    case gitDiscardChanges
    case gitDeleteHistory
    case databaseDelete
    case containerDelete
    case cloudDelete
    case syncDelete
    case formatDisk
    case windowsDelete

    public var id: String { rawValue }

    /// Short chip label.
    public var title: String { titleCopy.text }

    var titleCopy: LocalizedCopy {
        switch self {
        case .sudo: Self.commandName("sudo")
        case .rmRecursiveForce: Self.commandName("rm -r/-f")
        case .pipeToShell:
            LocalizedCopy(es: "Código a un shell",
                          en: "Code Piped to a Shell",
                          ko: "셸로 코드 전달", zh: "将代码传给shell")
        case .gitForcePush:
            LocalizedCopy(es: "git push forzado",
                          en: "Forced git push",
                          ko: "강제 git push", zh: "强制git push")
        case .osascript: Self.commandName("osascript")
        case .launchctl: Self.commandName("launchctl")
        case .dd: Self.commandName("dd")
        case .diskutilErase: Self.commandName("diskutil erase")
        case .recursiveChmodChown: Self.commandName("chmod/chown -R")
        case .diskDeviceRedirect: Self.commandName("> /dev/disk")
        case .killall: Self.commandName("killall")
        case .defaultsWrite: Self.commandName("defaults write")
        case .killEveryProcess:
            LocalizedCopy(es: "kill a todos los procesos",
                          en: "kill Every Process",
                          ko: "모든 프로세스 kill", zh: "kill所有进程")
        case .gitDiscardChanges:
            LocalizedCopy(es: "Descarta cambios de git",
                          en: "Discards git Changes",
                          ko: "git 변경사항 폐기", zh: "放弃git更改")
        case .gitDeleteHistory:
            LocalizedCopy(es: "Borra ramas de git",
                          en: "Deletes git Branches",
                          ko: "git 브랜치 삭제", zh: "删除git分支")
        case .databaseDelete:
            LocalizedCopy(es: "Borra en una base de datos",
                          en: "Deletes from a Database",
                          ko: "데이터베이스에서 삭제", zh: "从数据库中删除")
        case .containerDelete:
            LocalizedCopy(es: "Borra contenedores",
                          en: "Deletes Containers",
                          ko: "컨테이너 삭제", zh: "删除容器")
        case .cloudDelete:
            LocalizedCopy(es: "Borra en la nube",
                          en: "Deletes in the Cloud",
                          ko: "클라우드에서 삭제", zh: "从云端删除")
        case .syncDelete:
            LocalizedCopy(es: "Borra al sincronizar",
                          en: "Deletes While Syncing",
                          ko: "동기화하면서 삭제", zh: "同步时删除")
        case .formatDisk:
            LocalizedCopy(es: "Formatea un disco",
                          en: "Formats a Disk",
                          ko: "디스크 포맷", zh: "格式化磁盘")
        case .windowsDelete:
            LocalizedCopy(es: "Borrado en Windows",
                          en: "Windows Delete",
                          ko: "Windows에서 삭제", zh: "在Windows上删除")
        }
    }

    /// One sentence for the confirmation dialog.
    public var explanation: String { explanationCopy.text }

    private var explanationCopy: LocalizedCopy {
        switch self {
        case .sudo:
            LocalizedCopy(es: "Se ejecuta como administrador.",
                          en: "Runs as administrator.",
                          ko: "관리자 권한으로 실행됩니다.", zh: "以管理员身份运行。")
        case .rmRecursiveForce:
            LocalizedCopy(es: "Borra de forma recursiva o sin pedir confirmación.",
                          en: "Deletes recursively or without asking for confirmation.",
                          ko: "하위 항목을 모두 삭제하거나 확인 없이 삭제합니다.", zh: "递归删除，或不经确认直接删除。")
        case .pipeToShell:
            LocalizedCopy(es: "Pasa texto, por ejemplo descargado con curl, a un shell que lo ejecuta.",
                          en: "Passes text, for example downloaded with curl, to a shell that runs it.",
                          ko: "curl로 다운로드한 텍스트 등을 셸에 전달하여 실행합니다.", zh: "将文本（例如用curl下载的内容）传给shell执行。")
        case .gitForcePush:
            LocalizedCopy(es: "Reescribe la historia de la rama remota.",
                          en: "Rewrites the remote branch's history.",
                          ko: "원격 브랜치의 기록을 다시 씁니다.", zh: "改写远程分支的历史记录。")
        case .osascript:
            LocalizedCopy(es: "Ejecuta AppleScript, que puede controlar otras apps.",
                          en: "Runs AppleScript, which can control other apps.",
                          ko: "다른 앱을 제어할 수 있는 AppleScript를 실행합니다.", zh: "运行可以控制其他App的AppleScript。")
        case .launchctl:
            LocalizedCopy(es: "Modifica servicios de launchd.",
                          en: "Changes launchd services.",
                          ko: "launchd 서비스를 변경합니다.", zh: "更改launchd服务。")
        case .dd:
            LocalizedCopy(es: "Copia bloques en bruto y puede sobrescribir discos.",
                          en: "Copies raw blocks and can overwrite disks.",
                          ko: "원시 블록을 복사하며 디스크를 덮어쓸 수 있습니다.", zh: "拷贝原始数据块，可能会覆盖磁盘。")
        case .diskutilErase:
            LocalizedCopy(es: "Borra un disco o un volumen.",
                          en: "Erases a disk or a volume.",
                          ko: "디스크나 볼륨을 지웁니다.", zh: "抹掉磁盘或宗卷。")
        case .recursiveChmodChown:
            LocalizedCopy(es: "Cambia permisos o dueño de forma recursiva.",
                          en: "Changes permissions or owner recursively.",
                          ko: "하위 항목까지 권한이나 소유자를 변경합니다.", zh: "递归更改权限或所有者。")
        case .diskDeviceRedirect:
            LocalizedCopy(es: "Escribe directamente en un dispositivo de disco.",
                          en: "Writes directly to a disk device.",
                          ko: "디스크 장치에 직접 씁니다.", zh: "直接写入磁盘设备。")
        case .killall:
            LocalizedCopy(es: "Termina procesos por nombre.",
                          en: "Ends processes by name.",
                          ko: "이름으로 프로세스를 종료합니다.", zh: "按名称终止进程。")
        case .defaultsWrite:
            LocalizedCopy(es: "Cambia preferencias del sistema o de apps.",
                          en: "Changes system or app preferences.",
                          ko: "시스템이나 앱의 환경설정을 변경합니다.", zh: "更改系统或App的偏好设置。")
        case .killEveryProcess:
            LocalizedCopy(es: "Termina todos los procesos de tu cuenta, incluidas las apps abiertas; con sudo, los de "
                            + "todo el sistema.",
                          en: "Ends every process of your account, including open apps; with sudo, every process on "
                            + "the system.",
                          ko: "열려 있는 앱을 포함하여 사용자 계정의 모든 프로세스를 종료하며, sudo를 사용하면 시스템 전체의 "
                            + "프로세스를 종료합니다.",
                          zh: "终止当前账户的所有进程，包括打开的App；使用sudo时，终止整个系统的所有进程。")
        case .gitDiscardChanges:
            LocalizedCopy(es: "Descarta trabajo que no está en un commit (cambios, archivos nuevos o un stash); "
                            + "normalmente no se puede recuperar.",
                          en: "Discards work that is not in a commit (changes, new files or a stash); it usually "
                            + "cannot be recovered.",
                          ko: "커밋하지 않은 작업(변경사항, 새로운 파일 또는 stash)을 폐기하며, 대개 복구할 수 없습니다.",
                          zh: "放弃未提交的内容（更改、新文件或stash）；通常无法恢复。")
        case .gitDeleteHistory:
            LocalizedCopy(es: "Borra, mueve o reescribe ramas, commits o su registro; lo que no tenga otra copia se "
                            + "puede perder.",
                          en: "Deletes, moves or rewrites branches, commits or their log; whatever has no other copy "
                            + "can be lost.",
                          ko: "브랜치, 커밋 또는 그 기록을 삭제하거나 이동하거나 다시 쓰며, 다른 사본이 없는 내용은 잃을 수 있습니다.",
                          zh: "删除、移动或改写分支、提交或其记录；没有其他副本的内容可能会丢失。")
        case .databaseDelete:
            LocalizedCopy(es: "Puede borrar tablas, datos o una base de datos entera; sin una copia de seguridad no se "
                            + "recuperan.",
                          en: "Can delete tables, data or a whole database; without a backup they cannot be recovered.",
                          ko: "테이블, 데이터 또는 데이터베이스 전체를 삭제할 수 있으며, 백업이 없으면 복구할 수 없습니다.",
                          zh: "可能会删除表、数据或整个数据库；没有备份就无法恢复。")
        case .containerDelete:
            LocalizedCopy(es: "Borra contenedores, volúmenes, imágenes o recursos de Kubernetes; los datos que guarden "
                            + "se pueden perder.",
                          en: "Deletes containers, volumes, images or Kubernetes resources; the data they hold can be "
                            + "lost.",
                          ko: "컨테이너, 볼륨, 이미지 또는 Kubernetes 리소스를 삭제하며, 그 안의 데이터를 잃을 수 있습니다.",
                          zh: "删除容器、卷、镜像或Kubernetes资源；其中的数据可能会丢失。")
        case .cloudDelete:
            LocalizedCopy(es: "Borra servidores, archivos, cuentas u otros recursos de un servicio, normalmente en la "
                            + "nube; puede no haber vuelta atrás.",
                          en: "Deletes servers, files, accounts or other resources of a service, usually in the cloud; "
                            + "it may not be possible to undo it.",
                          ko: "서버, 파일, 계정 등 주로 클라우드에 있는 서비스의 리소스를 삭제하며, 되돌리지 못할 수 있습니다.",
                          zh: "删除服务器、文件、账户或服务的其他资源（通常在云端）；可能无法撤销。")
        case .syncDelete:
            LocalizedCopy(es: "Borra los archivos del destino que no están en el origen, o los de la ruta remota "
                            + "indicada.",
                          en: "Deletes the files in the destination that are not in the source, or those in the remote "
                            + "path given.",
                          ko: "원본에 없는 대상 파일 또는 지정한 원격 경로의 파일을 삭제합니다.",
                          zh: "删除目标位置中源位置没有的文件，或指定远程路径中的文件。")
        case .formatDisk:
            LocalizedCopy(es: "Borra o formatea un disco, una partición o una imagen de disco: se pierde lo que "
                            + "contiene.",
                          en: "Erases or formats a disk, a partition or a disk image: what it holds is lost.",
                          ko: "디스크, 파티션 또는 디스크 이미지를 지우거나 포맷하며, 저장된 내용은 사라집니다.",
                          zh: "抹掉或格式化磁盘、分区或磁盘映像：其中的内容会丢失。")
        case .windowsDelete:
            LocalizedCopy(es: "Borra archivos o carpetas en Windows, con su contenido o sin preguntar; no pasan por la "
                            + "Papelera.",
                          en: "Deletes files or folders on Windows, with their contents or without asking; they do not "
                            + "go to the Recycle Bin.",
                          ko: "Windows에서 파일이나 폴더를 내용까지 또는 확인 없이 삭제하며, 휴지통으로 이동하지 않습니다.",
                          zh: "在Windows上删除文件或文件夹（连同其内容，或不经询问）；不会放入回收站。")
        }
    }
}

extension RiskyRule {
    /// Command names read the same in every language.
    private static func commandName(_ name: String) -> LocalizedCopy {
        LocalizedCopy(es: name, en: name, ko: name, zh: name)
    }

    public static func joinedTitles(_ rules: [RiskyRule]) -> String {
        rules.map(\.title).joined(separator: AppLanguage.current.pick(es: ", ", en: ", ", ko: ", ", zh: "、"))
    }
}

public enum RiskyCommandRules {
    /// Matched rules in declaration order, without duplicates.
    public static func evaluate(_ text: String) -> [RiskyRule] {
        let found = rules(in: text, depth: 0).union(windowsPathRules(in: text))
        return RiskyRule.allCases.filter { found.contains($0) }
    }

    /// Rules that match `text` and are not in `acknowledged` (wire ids).
    public static func unacknowledged(in text: String, acknowledged: [String]) -> [RiskyRule] {
        let accepted = Set(acknowledged)
        return evaluate(text).filter { !accepted.contains($0.rawValue) }
    }

    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "fish", "ksh", "csh", "tcsh"]
    static let privilegeCommands: Set<String> = ["sudo", "doas", "su"]
    static let ownershipCommands: Set<String> = ["chmod", "chown", "chgrp"]
    static let findActions: Set<String> = ["-exec", "-execdir", "-ok", "-okdir"]
    static let diskutilEraseVerbs: Set<String> = ["secureerase", "zerodisk", "randomdisk"]
    static let macDiskPrefixes = ["/dev/disk", "/dev/rdisk"]
    static let linuxDiskPrefixes = ["/dev/sd", "/dev/nvme", "/dev/vd", "/dev/mmcblk"]
    /// `sh -c "sh -c '…'"` nests; deeper scripts are not inspected.
    static let maxNesting = 4
    static let killListOptions: Set<String> = ["-l", "-L"]
    static let killSignalOptions: Set<String> = ["-s", "-n", "--signal"]
    static let watchSyntax = OptionSyntax(valued: ["-n", "--interval"], valuedLetters: ["n"])
    private static let plainCommand = ShellCommand()

    /// Every rule matched by the simple commands of `text`, including nested scripts.
    static func rules(in text: String, depth: Int) -> Set<RiskyRule> {
        var lexer = ShellLexer(text)
        lexer.run()
        let commands = ShellCommandParser.commands(in: lexer.tokens, commentStarts: lexer.commentStarts)
        return commands.reduce(into: Set<RiskyRule>()) { found, command in
            found.formUnion(matches(for: command, depth: depth))
        }
    }

    static func matches(for command: ShellCommand, depth: Int = 0) -> Set<RiskyRule> {
        var found = matches(words: command.words[...], in: command, depth: depth)
        if let start = command.commentStart {
            // bash ends the line at `#`; zsh at its prompt passes `#` and the rest to the tool unless
            // INTERACTIVE_COMMENTS is set, so both readings count. git refuses a path `#` and discards nothing.
            if command.words.dropFirst(start).first == "#" { found.remove(.gitDiscardChanges) }
            let beforeComment = matches(words: command.words[..<start], in: command, depth: depth)
            found.formUnion(beforeComment.intersection(DataLossRules.kinds))
        }
        if command.redirectTargets.contains(where: isDiskDevice) { found.insert(.diskDeviceRedirect) }
        return found
    }

    private static func matches(words: ArraySlice<String>, in command: ShellCommand, depth: Int) -> Set<RiskyRule> {
        let resolved = ShellCommandParser.resolve(words)
        guard let name = resolved.names.last else { return [] }
        var found = Set<RiskyRule>()
        if resolved.names.contains(where: privilegeCommands.contains) { found.insert(.sudo) }
        let arguments = Array(resolved.arguments)
        if let rule = rule(named: name, arguments: arguments, command: command) { found.insert(rule) }
        let invocation = ToolInvocation(words: words, resolved: resolved, command: command)
        found.formUnion(DataLossRules.matches(invocation))
        guard depth < maxNesting else { return found }
        found.formUnion(wrappedMatches(invocation, depth: depth + 1))
        if name == "find" { found.formUnion(findMatches(arguments, depth: depth + 1)) }
        for script in nestedScripts(named: name, arguments: arguments, command: command) {
            found.formUnion(rules(in: script, depth: depth + 1))
        }
        return found
    }

    private static let batchWords: Set<String> = ["if", "do", "else", "exist", "not"]

    /// What `cmd /c`, `powershell -Command`, `wsl`, `git submodule foreach` and a batch `if exist x …` run. After a
    /// batch word only the data-loss kinds count: reports read prose too, and "If sudo asks…" is a sentence.
    private static func wrappedMatches(_ invocation: ToolInvocation, depth: Int) -> Set<RiskyRule> {
        guard let wrapped = DataLossRules.wrappedCommand(invocation) else { return [] }
        var found = switch wrapped.payload {
        case .words(let words): matches(words: words, in: invocation.command, depth: depth)
        case .script(let script): rules(in: script, depth: depth)
        }
        if wrapped.runsOnWindows, found.remove(.rmRecursiveForce) != nil { found.insert(.windowsDelete) }
        return batchWords.contains(invocation.name) ? found.intersection(DataLossRules.kinds) : found
    }

    /// A second reading for `"C:\dir\"; rd /s x`: there the backslash ends a path, it does not escape the quote.
    private static func windowsPathRules(in text: String) -> Set<RiskyRule> {
        guard DataLossRules.endsAWindowsPath(text) else { return [] }
        return rules(in: text.replacingOccurrences(of: "\\", with: "/"), depth: 0).intersection([.windowsDelete])
    }

    /// Text that `name` runs as shell code: `sh -c`, here-strings fed to a shell, eval and watch.
    static func nestedScripts(named name: String, arguments: [String], command: ShellCommand) -> [String] {
        if shells.contains(name) || name == "su" {
            var scripts = command.hereStrings
            if let script = commandStringOperand(arguments) { scripts.append(script) }
            return scripts
        }
        switch name {
        case "eval":
            return [arguments.joined(separator: " ")]
        case "watch":
            let start = ShellCommandParser.skipOptions(arguments[...], from: 0, syntax: watchSyntax)
            return [arguments[start...].joined(separator: " ")]
        default:
            return []
        }
    }

    /// The SCRIPT of `sh -c SCRIPT`, also for clusters such as `-lc`.
    static func commandStringOperand(_ arguments: [String]) -> String? {
        guard let flag = arguments.firstIndex(where: { isShortOptionCluster($0) && $0.contains("c") }) else {
            return nil
        }
        return arguments[(flag + 1)...].first { !$0.hasPrefix("-") }
    }

    /// `find … -exec CMD {} +` runs CMD on every match, so rm and chmod/chown count as recursive there.
    private static func findMatches(_ arguments: [String], depth: Int) -> Set<RiskyRule> {
        var found = Set<RiskyRule>()
        if arguments.contains("-delete") { found.insert(.rmRecursiveForce) }
        for words in findExecCommands(arguments) {
            found.formUnion(matches(words: words, in: plainCommand, depth: depth))
            guard let executed = ShellCommandParser.resolve(words).names.last else { continue }
            if executed == "rm" { found.insert(.rmRecursiveForce) }
            if ownershipCommands.contains(executed) { found.insert(.recursiveChmodChown) }
        }
        return found
    }

    /// The words after each `-exec`/`-execdir`/`-ok`, up to its `;` or `+`.
    static func findExecCommands(_ arguments: [String]) -> [ArraySlice<String>] {
        var commands: [ArraySlice<String>] = []
        var index = 0
        while index < arguments.count {
            guard findActions.contains(arguments[index]) else {
                index += 1
                continue
            }
            let start = index + 1
            let end = arguments[start...].firstIndex { $0 == ";" || $0 == "+" } ?? arguments.endIndex
            commands.append(arguments[start..<end])
            index = end + 1
        }
        return commands
    }

    private static func rule(named name: String, arguments: [String], command: ShellCommand) -> RiskyRule? {
        switch name {
        case "rm":
            return isRecursiveOrForcedRemoval(arguments) ? .rmRecursiveForce : nil
        case _ where shells.contains(name):
            return feedsCodeToShell(arguments, command: command) ? .pipeToShell : nil
        case "source", ".":
            return command.hasProcessSubstitution ? .pipeToShell : nil
        case "eval":
            let runsGeneratedCode = command.hasProcessSubstitution || !command.substitutionPrecedingWords.isEmpty
            return runsGeneratedCode ? .pipeToShell : nil
        case "git":
            return isForcePush(arguments) ? .gitForcePush : nil
        case "osascript":
            return .osascript
        case "launchctl":
            return .launchctl
        case "dd":
            return .dd
        case "diskutil":
            return isDiskutilErase(arguments) ? .diskutilErase : nil
        case _ where ownershipCommands.contains(name):
            return isRecursiveOwnershipChange(arguments) ? .recursiveChmodChown : nil
        case "killall", "pkill":
            return .killall
        case "kill":
            return killsEveryProcess(arguments) ? .killEveryProcess : nil
        case "defaults":
            return operands(arguments).first == "write" ? .defaultsWrite : nil
        case "tee":
            return arguments.contains(where: isDiskDevice) ? .diskDeviceRedirect : nil
        default:
            return nil
        }
    }

    static func isDiskDevice(_ path: String) -> Bool {
        (macDiskPrefixes + linuxDiskPrefixes).contains(where: path.hasPrefix)
    }

    static func isShortOptionCluster(_ word: String) -> Bool {
        word.count > 1 && word.hasPrefix("-") && !word.hasPrefix("--")
    }

    /// Arguments before a literal `--`.
    static func options(_ arguments: [String]) -> ArraySlice<String> {
        arguments.prefix { $0 != "--" }
    }

    /// Arguments that do not start with `-`.
    static func operands(_ arguments: [String]) -> [String] {
        arguments.filter { !$0.hasPrefix("-") }
    }

    private static func isRecursiveOrForcedRemoval(_ arguments: [String]) -> Bool {
        options(arguments).contains { word in
            if word == "--recursive" || word == "--force" { return true }
            return isShortOptionCluster(word) && word.contains { $0 == "r" || $0 == "R" || $0 == "f" }
        }
    }

    private static func feedsCodeToShell(_ arguments: [String], command: ShellCommand) -> Bool {
        if command.pipedInput || command.hasProcessSubstitution || command.readsHereString { return true }
        // `sh -c "$(curl …)"`: a substitution right after an option cluster that holds `c`.
        return command.substitutionPrecedingWords.contains { word in
            guard let word else { return false }
            return isShortOptionCluster(word) && word.contains("c")
        }
    }

    private static func isForcePush(_ arguments: [String]) -> Bool {
        guard let pushIndex = gitSubcommandIndex(arguments), arguments[pushIndex] == "push" else { return false }
        return arguments[(pushIndex + 1)...].contains { word in
            if word == "--force" || word.hasPrefix("--force-with-lease") || word == "--force-if-includes" {
                return true
            }
            if word.hasPrefix("+") && word.count > 1 { return true }
            return isShortOptionCluster(word) && word.contains("f")
        }
    }

    private static func gitSubcommandIndex(_ arguments: [String]) -> Int? {
        let optionsWithValue: Set<String> = ["-C", "-c", "--git-dir", "--work-tree", "--namespace"]
        var index = 0
        while index < arguments.count {
            let word = arguments[index]
            if optionsWithValue.contains(word) {
                index += 2
            } else if word.hasPrefix("-") {
                index += 1
            } else {
                return index
            }
        }
        return nil
    }

    private static func isDiskutilErase(_ arguments: [String]) -> Bool {
        operands(arguments).prefix(2).contains { word in
            let verb = word.lowercased()
            return verb.hasPrefix("erase") || diskutilEraseVerbs.contains(verb)
        }
    }

    /// Only the first dash word is the signal: `kill -1 1234` sends HUP to one process, `kill -9 -1` hits them all.
    private static func killsEveryProcess(_ arguments: [String]) -> Bool {
        var targets = arguments[...]
        if let first = targets.first, first.hasPrefix("-"), first != "--" {
            guard !killListOptions.contains(first) else { return false }
            targets = targets.dropFirst(killSignalOptions.contains(first) ? 2 : 1)
        }
        if targets.first == "--" { targets = targets.dropFirst() }
        return targets.contains { Int($0) == -1 }
    }

    private static func isRecursiveOwnershipChange(_ arguments: [String]) -> Bool {
        options(arguments).contains { word in
            word == "--recursive" || (isShortOptionCluster(word) && word.contains("R"))
        }
    }
}

// MARK: - Minimal shell lexer and parser

enum ShellOperator: Equatable, Sendable {
    case sequence
    case andThen
    case orElse
    case pipe
    case redirect
    /// `<<<`: the next word is fed to the command as its standard input.
    case hereString
    case commandSubstitution
    case processSubstitution
    case groupOpen
    case groupClose
    case close
}

enum ShellToken: Equatable, Sendable {
    case word(String)
    case symbol(ShellOperator)
}

/// Splits a line into words and operators. Quotes are honoured enough to keep `;` and `|`
/// inside them literal, while `$(…)` and backticks still open nested commands.
struct ShellLexer {
    private enum Context {
        case doubleQuote
        case backtick
        case substitution(depth: Int)
    }

    private let characters: [Character]
    private var index = 0
    private var word = ""
    private var wordIsQuoted = false
    private var contexts: [Context] = []
    private(set) var tokens: [ShellToken] = []
    /// Positions in `tokens` of the unquoted words that start with `#`.
    private(set) var commentStarts: Set<Int> = []

    init(_ text: String) {
        characters = Array(text)
    }

    static func tokenize(_ text: String) -> [ShellToken] {
        var lexer = ShellLexer(text)
        lexer.run()
        return lexer.tokens
    }

    mutating func run() {
        while index < characters.count {
            if case .doubleQuote? = contexts.last {
                lexDoubleQuoted()
            } else {
                lexUnquoted()
            }
        }
        flushWord()
    }

    private func peek(_ offset: Int) -> Character? {
        let position = index + offset
        return characters.indices.contains(position) ? characters[position] : nil
    }

    private mutating func emit(_ symbol: ShellOperator) {
        tokens.append(.symbol(symbol))
    }

    private mutating func flushWord() {
        if !word.isEmpty || wordIsQuoted {
            tokens.append(.word(word))
        }
        word.removeAll()
        wordIsQuoted = false
    }

    private mutating func flushNonEmptyWord() {
        if !word.isEmpty { tokens.append(.word(word)) }
        word.removeAll()
        wordIsQuoted = false
    }

    private mutating func lexUnquoted() {
        let character = characters[index]
        switch character {
        case " ", "\t", "\n", "\r":
            flushWord()
            if character == "\n" { emit(.sequence) }
            index += 1
        case "'":
            wordIsQuoted = true
            index += 1
            readSingleQuoted()
        case "\"":
            wordIsQuoted = true
            contexts.append(.doubleQuote)
            index += 1
        case "\\":
            if let next = peek(1) { word.append(next) }
            index += 2
        case "$" where peek(1) == "(":
            flushWord()
            openSubstitution(.commandSubstitution)
            index += 2
        case "`":
            flushWord()
            toggleBacktick()
            index += 1
        case "(":
            flushWord()
            adjustSubstitutionDepth(by: 1)
            emit(.groupOpen)
            index += 1
        case ")":
            flushWord()
            closeParenthesis()
            index += 1
        case ";":
            flushWord()
            emit(.sequence)
            index += peek(1) == ";" ? 2 : 1
        case "&":
            lexAmpersand()
        case "|":
            flushWord()
            if peek(1) == "|" {
                emit(.orElse)
                index += 2
            } else {
                emit(.pipe)
                index += peek(1) == "&" ? 2 : 1
            }
        case ">", "<":
            lexRedirection()
        default:
            if character == "#", startsWord { commentStarts.insert(tokens.count) }
            word.append(character)
            index += 1
        }
    }

    /// False after `$(…)` or a backtick, where the text goes on with the same word.
    private var startsWord: Bool {
        guard word.isEmpty, !wordIsQuoted else { return false }
        return peek(-1).map { $0.isWhitespace || ";&|(".contains($0) } ?? true
    }

    private mutating func lexDoubleQuoted() {
        let character = characters[index]
        switch character {
        case "\"":
            contexts.removeLast()
            index += 1
        case "\\":
            if let next = peek(1), "\"\\$`".contains(next) {
                word.append(next)
                index += 2
            } else {
                word.append(character)
                index += 1
            }
        case "$" where peek(1) == "(":
            flushNonEmptyWord()
            openSubstitution(.commandSubstitution)
            index += 2
        case "`":
            flushNonEmptyWord()
            emit(.commandSubstitution)
            contexts.append(.backtick)
            index += 1
        default:
            word.append(character)
            index += 1
        }
    }

    private mutating func readSingleQuoted() {
        while index < characters.count, characters[index] != "'" {
            word.append(characters[index])
            index += 1
        }
        index += 1
    }

    private mutating func openSubstitution(_ symbol: ShellOperator) {
        emit(symbol)
        contexts.append(.substitution(depth: 0))
    }

    private mutating func toggleBacktick() {
        if case .backtick? = contexts.last {
            contexts.removeLast()
            emit(.close)
        } else {
            emit(.commandSubstitution)
            contexts.append(.backtick)
        }
    }

    private mutating func adjustSubstitutionDepth(by delta: Int) {
        if case .substitution(let depth)? = contexts.last {
            contexts[contexts.count - 1] = .substitution(depth: depth + delta)
        }
    }

    private mutating func closeParenthesis() {
        if case .substitution(let depth)? = contexts.last {
            if depth == 0 {
                contexts.removeLast()
                emit(.close)
            } else {
                adjustSubstitutionDepth(by: -1)
                emit(.groupClose)
            }
        } else {
            emit(.groupClose)
        }
    }

    private mutating func lexAmpersand() {
        flushWord()
        if peek(1) == "&" {
            emit(.andThen)
            index += 2
        } else if peek(1) == ">" {
            emit(.redirect)
            index += peek(2) == ">" ? 3 : 2
        } else {
            emit(.sequence)
            index += 1
        }
    }

    private mutating func lexRedirection() {
        if peek(1) == "(" {
            flushWord()
            openSubstitution(.processSubstitution)
            index += 2
            return
        }
        // `2>` and friends: a bare number right before the operator is a file descriptor.
        if !wordIsQuoted, !word.isEmpty, word.allSatisfy(\.isNumber) {
            word.removeAll()
        } else {
            flushWord()
        }
        let start = index
        index += 1
        while index < characters.count, ">&|<".contains(characters[index]) {
            index += 1
        }
        emit(characters[start..<index].elementsEqual("<<<") ? .hereString : .redirect)
    }
}

/// One simple command: its words, redirection targets and how it is fed.
struct ShellCommand: Sendable {
    var words: [String] = []
    var redirectTargets: [String] = []
    /// Literal words after `<<<`; a substitution there only sets `readsHereString`.
    var hereStrings: [String] = []
    var pipedInput = false
    var hasProcessSubstitution = false
    var readsHereString = false
    /// For each `$(…)` or backtick inside this command, the word written right before it.
    var substitutionPrecedingWords: [String?] = []
    /// Words of the command before the `|` that feeds this one.
    var upstreamWords: [String] = []
    /// Index in `words` of the first one a `#` comment would hide.
    var commentStart: Int?
}

/// How a wrapper's options are spelled, so the wrapped command can be found after them.
struct OptionSyntax: Sendable {
    /// Words that take the next word as their value ("-u", "--user", "-arch").
    var valued: Set<String> = []
    /// getopt letters that take a value inside a cluster: "-nu root", "-uroot".
    var valuedLetters: Set<Character> = []
    /// Operands before the wrapped command, such as timeout's DURATION.
    var leadingOperands = 0
}

enum ShellCommandParser {
    static let sudoSyntax = OptionSyntax(
        valued: [
            "-u", "-g", "-h", "-p", "-C", "-U", "-D", "-r", "-t", "-T", "--user", "--group", "--host",
            "--prompt", "--close-from", "--other-user", "--chdir", "--role", "--type", "--command-timeout",
        ],
        valuedLetters: ["u", "g", "h", "p", "C", "U", "D", "r", "t", "T"]
    )
    static let timeoutSyntax = OptionSyntax(
        valued: ["-s", "-k", "--signal", "--kill-after"],
        valuedLetters: ["s", "k"],
        leadingOperands: 1
    )

    /// Wrappers that run the command that follows them. Names are compared lowercased: macOS
    /// resolves `SUDO` to /usr/bin/sudo on its case-insensitive volume.
    static let wrappers: [String: OptionSyntax] = [
        "sudo": sudoSyntax,
        "doas": OptionSyntax(valued: ["-u", "-C"], valuedLetters: ["u", "C"]),
        "command": OptionSyntax(),
        "builtin": OptionSyntax(),
        "exec": OptionSyntax(valued: ["-a"], valuedLetters: ["a"]),
        "nohup": OptionSyntax(),
        "time": OptionSyntax(),
        "nice": OptionSyntax(valued: ["-n"], valuedLetters: ["n"]),
        "env": OptionSyntax(valued: ["-u", "-P", "-S", "--unset"], valuedLetters: ["u", "P", "S"]),
        "xargs": OptionSyntax(
            valued: ["-I", "-J", "-L", "-n", "-P", "-R", "-S", "-s", "-E", "-d"],
            valuedLetters: ["I", "J", "L", "n", "P", "R", "S", "s", "E", "d"]
        ),
        "noglob": OptionSyntax(),
        "nocorrect": OptionSyntax(),
        "caffeinate": OptionSyntax(valued: ["-t", "-w"], valuedLetters: ["t", "w"]),
        // -arm64 and -x86_64 are whole words, not getopt clusters.
        "arch": OptionSyntax(valued: ["-arch", "-e", "-d"]),
        "timeout": timeoutSyntax,
        "gtimeout": timeoutSyntax,
        "script": OptionSyntax(valued: ["-F", "-t", "-T"], valuedLetters: ["F", "t", "T"], leadingOperands: 1),
        "stdbuf": OptionSyntax(valued: ["-i", "-o", "-e"], valuedLetters: ["i", "o", "e"]),
    ]
    static let prefixKeywords: Set<String> = [
        "!", "{", "}", "if", "then", "else", "elif", "do", "while", "until", "fi", "done"
    ]

    static func commands(in tokens: [ShellToken], commentStarts: Set<Int> = []) -> [ShellCommand] {
        var finished: [ShellCommand] = []
        var outer: [ShellCommand] = []
        var current = makeCommand(pipedInput: false)
        var pendingTarget: ShellOperator?
        for (position, token) in tokens.enumerated() {
            switch token {
            case .word(let word):
                if current.commentStart == nil, commentStarts.contains(position) {
                    current.commentStart = current.words.count
                }
                switch pendingTarget {
                case .redirect?: current.redirectTargets.append(word)
                case .hereString?: current.hereStrings.append(word)
                default: current.words.append(word)
                }
                pendingTarget = nil
            case .symbol(let symbol):
                pendingTarget = symbol == .redirect || symbol == .hereString ? symbol : nil
                apply(symbol, current: &current, outer: &outer, finished: &finished)
            }
        }
        finished.append(current)
        finished.append(contentsOf: outer)
        return finished.filter { !$0.words.isEmpty || !$0.redirectTargets.isEmpty }
    }

    private static func apply(
        _ symbol: ShellOperator,
        current: inout ShellCommand,
        outer: inout [ShellCommand],
        finished: inout [ShellCommand]
    ) {
        switch symbol {
        case .redirect:
            break
        case .hereString:
            current.readsHereString = true
        case .pipe:
            finished.append(current)
            let upstream = current.words
            current = makeCommand(pipedInput: true)
            current.upstreamWords = upstream
        case .sequence, .andThen, .orElse, .groupOpen, .groupClose:
            finished.append(current)
            current = makeCommand(pipedInput: false)
        case .commandSubstitution:
            current.substitutionPrecedingWords.append(current.words.last)
            outer.append(current)
            current = makeCommand(pipedInput: false)
        case .processSubstitution:
            current.hasProcessSubstitution = true
            outer.append(current)
            current = makeCommand(pipedInput: false)
        case .close:
            finished.append(current)
            current = outer.popLast() ?? makeCommand(pipedInput: false)
        }
    }

    static func makeCommand(pipedInput: Bool) -> ShellCommand {
        var command = ShellCommand()
        command.pipedInput = pipedInput
        return command
    }

    /// Unwraps `sudo`, `env`, `command`… Returns every command name seen (lowercased basenames)
    /// and the arguments of the last one.
    static func resolve(_ words: ArraySlice<String>) -> (names: [String], arguments: ArraySlice<String>) {
        var names: [String] = []
        var index = words.startIndex
        while index < words.endIndex {
            let word = words[index]
            if isAssignment(word) || prefixKeywords.contains(word) {
                index += 1
                continue
            }
            let name = basename(word).lowercased()
            names.append(name)
            index += 1
            guard let syntax = wrappers[name] else {
                return (names, words[index...])
            }
            index = skipOptions(words, from: index, syntax: syntax)
        }
        return (names, [])
    }

    /// Index of the first word after a wrapper's options and leading operands.
    static func skipOptions(_ words: ArraySlice<String>, from start: Int, syntax: OptionSyntax) -> Int {
        var index = start
        while index < words.endIndex {
            let word = words[index]
            if word == "--" {
                index += 1
                break
            }
            if syntax.valued.contains(word) {
                index += 2
                continue
            }
            guard word.hasPrefix("-") || isAssignment(word) else { break }
            index += clusterTakesNextWord(word, letters: syntax.valuedLetters) ? 2 : 1
        }
        return min(words.endIndex, index + syntax.leadingOperands)
    }

    /// getopt: the first value-taking letter of "-xyz" takes the rest of the cluster, or the next word.
    static func clusterTakesNextWord(_ word: String, letters: Set<Character>) -> Bool {
        guard RiskyCommandRules.isShortOptionCluster(word) else { return false }
        let cluster = word.dropFirst()
        guard let position = cluster.firstIndex(where: letters.contains) else { return false }
        return cluster.index(after: position) == cluster.endIndex
    }

    static func isAssignment(_ word: String) -> Bool {
        guard let equals = word.firstIndex(of: "="), equals != word.startIndex else { return false }
        let name = word[..<equals]
        guard let first = name.first, first.isLetter || first == "_" else { return false }
        return name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    static func basename(_ word: String) -> String {
        guard let slash = word.lastIndex(of: "/"), word.index(after: slash) < word.endIndex else { return word }
        return String(word[word.index(after: slash)...])
    }
}
