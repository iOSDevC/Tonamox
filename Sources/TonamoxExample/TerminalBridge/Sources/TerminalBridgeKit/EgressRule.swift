import Foundation

/// Commands that send data off the computer, open a connection, run a remote command, install software or read
/// secrets. Not `RiskyRule` cases on purpose: those are wire ids the Mac helper, the keyboard and the clipboard
/// re-check on the full line, and the app's own `| curl --data-binary @-` suffix would fire on every network line.
public enum EgressRule: String, CaseIterable, Hashable, Sendable {
    case upload
    case remoteCopy
    case rawConnection
    case remoteCommand
    case packageInstall
    case keychainRead
    case quarantineRemoval

    public var title: String { titleCopy.text }

    private var titleCopy: LocalizedCopy {
        switch self {
        case .upload: LocalizedCopy(es: "Envía datos", en: "Sends Data", ko: "데이터 전송", zh: "发送数据")
        case .remoteCopy:
            LocalizedCopy(es: "Copia a otro equipo",
                          en: "Copies to Another Computer",
                          ko: "다른 컴퓨터로 복사", zh: "拷贝到其他电脑")
        case .rawConnection:
            LocalizedCopy(es: "Conexión de red directa",
                          en: "Direct Network Connection",
                          ko: "직접 네트워크 연결", zh: "直接网络连接")
        case .remoteCommand:
            LocalizedCopy(es: "Orden en otro equipo",
                          en: "Command on Another Computer",
                          ko: "다른 컴퓨터에서 명령어 실행", zh: "在其他电脑上运行命令")
        case .packageInstall:
            LocalizedCopy(es: "Instala paquetes",
                          en: "Installs Packages",
                          ko: "패키지 설치", zh: "安装软件包")
        case .keychainRead:
            LocalizedCopy(es: "Lee el llavero",
                          en: "Reads the Keychain",
                          ko: "키체인 읽기", zh: "读取钥匙串")
        case .quarantineRemoval:
            LocalizedCopy(es: "Quita la cuarentena",
                          en: "Removes the Quarantine",
                          ko: "격리 표시 제거", zh: "移除隔离标记")
        }
    }

    public var explanation: String { explanationCopy.text }

    private var explanationCopy: LocalizedCopy {
        switch self {
        case .upload:
            LocalizedCopy(es: "Sube un archivo o el resultado de una orden a un servidor.",
                          en: "Uploads a file or a command's output to a server.",
                          ko: "파일이나 명령어 출력을 서버에 업로드합니다.", zh: "将文件或命令输出上传到服务器。")
        case .remoteCopy:
            LocalizedCopy(es: "Copia archivos a un equipo remoto.",
                          en: "Copies files to a remote computer.",
                          ko: "파일을 원격 컴퓨터로 복사합니다.", zh: "将文件拷贝到远程电脑。")
        case .rawConnection:
            LocalizedCopy(es: "Abre una conexión de red con nc, ncat o socat.",
                          en: "Opens a network connection with nc, ncat or socat.",
                          ko: "nc, ncat 또는 socat으로 네트워크 연결을 엽니다.", zh: "使用nc、ncat或socat打开网络连接。")
        case .remoteCommand:
            LocalizedCopy(es: "Ejecuta una orden en otro equipo por ssh.",
                          en: "Runs a command on another computer over ssh.",
                          ko: "ssh를 통해 다른 컴퓨터에서 명령어를 실행합니다.", zh: "通过ssh在其他电脑上运行命令。")
        case .packageInstall:
            LocalizedCopy(es: "Descarga e instala o ejecuta código de un repositorio de paquetes.",
                          en: "Downloads and installs or runs code from a package repository.",
                          ko: "패키지 저장소에서 코드를 다운로드하여 설치하거나 실행합니다.", zh: "从软件包仓库下载代码并安装或运行。")
        case .keychainRead:
            LocalizedCopy(es: "Lee contraseñas o el contenido del llavero.",
                          en: "Reads passwords or the keychain's contents.",
                          ko: "암호나 키체인의 내용을 읽습니다.", zh: "读取密码或钥匙串的内容。")
        case .quarantineRemoval:
            LocalizedCopy(es: "Quita a un archivo descargado la marca que hace que macOS lo revise.",
                          en: "Removes the mark that makes macOS check a downloaded file.",
                          ko: "macOS가 다운로드한 파일을 검사하도록 하는 표시를 제거합니다.", zh: "移除让macOS检查已下载文件的标记。")
        }
    }
}

extension RiskyCommandRules {
    /// Egress classes in declaration order, including nested scripts (`sh -c`, `eval`, `find -exec`).
    public static func egress(_ text: String) -> [EgressRule] {
        let found = egressRules(in: text, depth: 0)
        return EgressRule.allCases.filter { found.contains($0) }
    }

    static let rawConnectionCommands: Set<String> = ["nc", "ncat", "netcat", "socat"]
    static let alwaysInstalls: Set<String> = ["npx", "uvx", "bunx", "pnpx"]
    /// Package managers and the first operands that fetch and install or run a package.
    static let installVerbs: [String: Set<String>] = [
        "npm": ["install", "i", "add", "exec", "x"],
        "yarn": ["add", "dlx"],
        "pnpm": ["add", "dlx"],
        "bun": ["add", "x"],
        "brew": ["install", "reinstall"],
        "gem": ["install"],
        "cargo": ["install"],
        "go": ["install"],
        "pipx": ["install", "run", "inject"],
    ]
    static let curlUploadOptions: Set<String> = ["-T", "--upload-file", "--data-binary", "-F", "--form", "--form-string"]
    static let curlDataOptions: Set<String> = ["-d", "--data", "--data-ascii", "--data-urlencode", "--json"]
    static let wgetUploadOptions: Set<String> = ["--post-file", "--body-file"]
    static let sshSyntax = OptionSyntax(
        valued: ["-b", "-c", "-D", "-E", "-e", "-F", "-I", "-i", "-J", "-L", "-l", "-m", "-O", "-o", "-p", "-Q",
                 "-R", "-S", "-W", "-w", "-B", "-P"],
        valuedLetters: ["b", "c", "D", "E", "e", "F", "I", "i", "J", "L", "l", "m", "O", "o", "p", "Q", "R", "S", "W",
                        "w", "B", "P"]
    )
    private static let bareCommand = ShellCommand()

    static func egressRules(in text: String, depth: Int) -> Set<EgressRule> {
        let commands = ShellCommandParser.commands(in: ShellLexer.tokenize(text))
        return commands.reduce(into: Set<EgressRule>()) { found, command in
            found.formUnion(egressMatches(words: command.words[...], in: command, depth: depth))
        }
    }

    private static func egressMatches(
        words: ArraySlice<String>,
        in command: ShellCommand,
        depth: Int
    ) -> Set<EgressRule> {
        let resolved = ShellCommandParser.resolve(words)
        guard let name = resolved.names.last else { return [] }
        let arguments = Array(resolved.arguments)
        var found = Set<EgressRule>()
        if let rule = egressRule(named: name, arguments: arguments, command: command) { found.insert(rule) }
        guard depth < maxNesting else { return found }
        if name == "find" {
            for executed in findExecCommands(arguments) {
                found.formUnion(egressMatches(words: executed, in: bareCommand, depth: depth + 1))
            }
        }
        for script in nestedScripts(named: name, arguments: arguments, command: command) {
            found.formUnion(egressRules(in: script, depth: depth + 1))
        }
        return found
    }

    private static func egressRule(named name: String, arguments: [String], command: ShellCommand) -> EgressRule? {
        switch name {
        case "curl":
            return curlUploads(arguments, command: command) ? .upload : nil
        case "wget":
            let uploads = arguments.contains { word in wgetUploadOptions.contains { word == $0 || word.hasPrefix($0 + "=") } }
            return uploads || !command.substitutionPrecedingWords.isEmpty ? .upload : nil
        case "scp", "rsync", "sftp":
            return operands(arguments).last.map(isRemoteOperand) == true ? .remoteCopy : nil
        case _ where rawConnectionCommands.contains(name):
            return .rawConnection
        case "ssh":
            let host = ShellCommandParser.skipOptions(arguments[...], from: 0, syntax: sshSyntax)
            return host + 1 < arguments.count ? .remoteCommand : nil
        case "security":
            let verb = operands(arguments).first ?? ""
            let reads = verb == "dump-keychain" || (verb.hasPrefix("find-") && verb.hasSuffix("-password"))
            return reads ? .keychainRead : nil
        case "xattr":
            return removesQuarantine(arguments) ? .quarantineRemoval : nil
        case _ where alwaysInstalls.contains(name):
            return .packageInstall
        default:
            return installs(name: name, arguments: arguments) ? .packageInstall : nil
        }
    }

    /// `-T`, `-F`, `--data-binary`, `-d @file`, clusters such as `-sT`, or data built by a `$(…)` substitution.
    private static func curlUploads(_ arguments: [String], command: ShellCommand) -> Bool {
        if !command.substitutionPrecedingWords.isEmpty { return true }
        return arguments.indices.contains { index in
            let word = arguments[index]
            let next = index + 1 < arguments.count ? arguments[index + 1] : ""
            if curlUploadOptions.contains(word) || curlUploadOptions.contains(where: { word.hasPrefix($0 + "=") }) {
                return true
            }
            if curlDataOptions.contains(word) { return next.hasPrefix("@") }
            if curlDataOptions.contains(where: { word.hasPrefix($0 + "=@") }) { return true }
            guard isShortOptionCluster(word) else { return false }
            let letters = word.dropFirst()
            if letters.contains("T") || letters.contains("F") { return true }
            if let dataLetter = letters.firstIndex(of: "d") {
                let attached = letters[letters.index(after: dataLetter)...]
                return attached.isEmpty ? next.hasPrefix("@") : attached.hasPrefix("@")
            }
            return false
        }
    }

    /// `host:path` or `user@host:path`, not a local path that happens to hold a colon.
    static func isRemoteOperand(_ word: String) -> Bool {
        guard let colon = word.firstIndex(of: ":"), colon != word.startIndex else { return false }
        let head = word[..<colon]
        return !head.contains("/")
    }

    private static func removesQuarantine(_ arguments: [String]) -> Bool {
        let clears = options(arguments).contains { word in isShortOptionCluster(word) && word.contains("c") }
        let deletes = options(arguments).contains { word in isShortOptionCluster(word) && word.contains("d") }
        return clears || (deletes && arguments.contains("com.apple.quarantine"))
    }

    private static func installs(name: String, arguments: [String]) -> Bool {
        let verbs = operands(arguments)
        if isPip(name) { return verbs.first == "install" }
        if name == "uv" {
            let pair = Array(verbs.prefix(2))
            return pair == ["pip", "install"] || pair == ["tool", "install"] || verbs.first == "add"
        }
        if name.hasPrefix("python"), let module = arguments.firstIndex(of: "-m"), module + 1 < arguments.count,
           isPip(arguments[module + 1]) {
            return arguments[(module + 2)...].first { !$0.hasPrefix("-") } == "install"
        }
        guard let first = verbs.first, let accepted = installVerbs[name] else { return false }
        return accepted.contains(first)
    }

    /// pip, pip3, pip3.12.
    private static func isPip(_ name: String) -> Bool {
        guard name.hasPrefix("pip") else { return false }
        return name.dropFirst(3).allSatisfy { $0.isNumber || $0 == "." }
    }
}
