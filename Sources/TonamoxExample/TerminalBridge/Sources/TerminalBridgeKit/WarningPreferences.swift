import Foundation

/// The warnings that do not ask before a line is sent, chosen on this device. Only the question goes away: the warning
/// stays in view and its id is still acknowledged on every channel.
public struct WarningPreferences: Hashable, Sendable, RawRepresentable {
    public static let defaultsKey = "terminal.silencedWarnings"
    public static let nothingSilenced = WarningPreferences()

    /// As stored, with the ids only a later version knows.
    private var ids: [String]

    public init() {
        ids = []
    }

    /// A JSON array of ids, the form `@AppStorage` can hold; nil for damaged data, so the caller falls back to asking.
    public init?(rawValue: String) {
        guard let stored = try? JSONDecoder().decode([String].self, from: Data(rawValue.utf8)) else { return nil }
        ids = stored
    }

    public var rawValue: String {
        guard let data = try? JSONEncoder().encode(ids) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    /// In declaration order, without the ids this version does not know.
    public var silencedKinds: [RiskyRule] {
        RiskyRule.allCases.filter { !asks(about: $0) }
    }

    public var silencesEveryKind: Bool {
        silencedKinds.count == RiskyRule.allCases.count
    }

    public func asks(about kind: RiskyRule) -> Bool {
        !ids.contains(kind.id)
    }

    /// The wire ids that need an answer. One this version does not know always does, even when it is stored.
    public func asking(among ids: [String]) -> [String] {
        ids.filter { id in RiskyRule(rawValue: id).map(asks(about:)) ?? true }
    }

    public mutating func setAsks(_ asks: Bool, about kind: RiskyRule) {
        ids.removeAll { $0 == kind.id }
        if !asks { ids.append(kind.id) }
    }

    public mutating func silence(_ kinds: [RiskyRule]) {
        for kind in kinds { setAsks(false, about: kind) }
    }

    /// Every kind of this version by its id: one that a later version adds asks.
    public mutating func silenceEveryKind() {
        silence(RiskyRule.allCases)
    }

    /// Also forgets the ids this version does not know, or one of them would be silent again after an update.
    public mutating func askAboutEveryKind() {
        ids = []
    }
}

/// The sections of «Avisos de comandos».
public enum WarningGroup: CaseIterable, Sendable {
    case system
    case filesAndDisks
    case git
    case dataAndCloud
    case windows

    public var kinds: [RiskyRule] {
        RiskyRule.allCases.filter { $0.group == self }
    }

    public var title: String {
        let language = AppLanguage.current
        return switch self {
        case .system: language.pick(es: "Sistema", en: "System", ko: "시스템", zh: "系统")
        case .filesAndDisks:
            language.pick(es: "Archivos y discos", en: "Files and Disks", ko: "파일 및 디스크", zh: "文件和磁盘")
        case .git: "Git"
        case .dataAndCloud:
            language.pick(es: "Datos y nube", en: "Data and Cloud", ko: "데이터 및 클라우드", zh: "数据和云端")
        case .windows: "Windows"
        }
    }
}

extension RiskyRule {
    public var group: WarningGroup {
        switch self {
        case .sudo, .pipeToShell, .osascript, .launchctl, .killall, .defaultsWrite, .killEveryProcess: .system
        case .rmRecursiveForce, .dd, .diskutilErase, .recursiveChmodChown, .diskDeviceRedirect, .syncDelete,
             .formatDisk: .filesAndDisks
        case .gitForcePush, .gitDiscardChanges, .gitDeleteHistory: .git
        case .databaseDelete, .containerDelete, .cloudDelete: .dataAndCloud
        case .windowsDelete: .windows
        }
    }
}
