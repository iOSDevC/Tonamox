import Foundation

/// Who produced a task entry.
public enum Provenance: Sendable, Hashable, Codable {
    /// Typed by the user.
    case user
    /// Written by an on-device engine (GGUF, MLX, Apple Intelligence), named by `engine`.
    case local(engine: String)
    /// Written by a remote engine.
    case remote(provider: String, model: String)
    /// Returned by a tool (documents, recall, pasted terminal output). A name that is a ``ToolClass`` raw value
    /// carries that class's labels; any other name is untrusted.
    case tool(name: String)
    /// Fetched from the web. Always untrusted.
    case web(source: String)

    /// The origin of what a tool of class `kind` returned.
    public static func tool(_ kind: ToolClass) -> Provenance { .tool(name: kind.rawValue) }

    /// The labels an entry from this origin carries at least, whatever its producer claims.
    public var minimumLabels: EntryLabels {
        switch self {
        case .web:
            EntryLabels(trustLevel: .untrusted)
        case .tool(let name):
            // An unknown tool (pasted terminal output included) may carry someone else's instructions.
            ToolClass(rawValue: name)?.impliedLabels ?? EntryLabels(trustLevel: .untrusted)
        case .user, .local, .remote:
            .trustedShareable
        }
    }
}

/// Whether an entry may carry instructions from someone other than the user.
public enum Trust: String, Sendable, Hashable, Codable {
    case trusted
    case untrusted
}

/// Whether an entry holds data the user has not chosen to share (documents, recall, chat history).
public enum Sensitivity: String, Sendable, Hashable, Codable {
    case shareable
    case `private`
}

/// The integrity and confidentiality labels of an entry. Labels only rise: there is no declassification.
public struct EntryLabels: Sendable, Hashable, Codable {
    public var trustLevel: Trust
    public var sensitivityLevel: Sensitivity

    public init(trustLevel: Trust = .trusted, sensitivityLevel: Sensitivity = .shareable) {
        self.trustLevel = trustLevel
        self.sensitivityLevel = sensitivityLevel
    }

    public static let trustedShareable = EntryLabels()

    public var isUntrusted: Bool { trustLevel == .untrusted }
    public var isPrivate: Bool { sensitivityLevel == .private }

    /// The least restrictive labels at least as restrictive as both.
    public func joined(with other: EntryLabels) -> EntryLabels {
        EntryLabels(
            trustLevel: isUntrusted || other.isUntrusted ? .untrusted : .trusted,
            sensitivityLevel: isPrivate || other.isPrivate ? .private : .shareable)
    }

    /// The labels of an output computed from `inputs`, never below `floor`.
    public static func propagated(from inputs: [EntryLabels], floor: EntryLabels = .trustedShareable) -> EntryLabels {
        inputs.reduce(floor) { $0.joined(with: $1) }
    }
}

/// A plan step's identifier.
public struct TaskStepID: Sendable, Hashable, Codable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public var description: String { rawValue }
}

/// An entry's identifier within one ``TaskContextStore``: 1, 2, 3… in insertion order.
public struct TaskEntryID: Sendable, Hashable, Comparable, Codable, CustomStringConvertible {
    public let rawValue: Int
    public init(_ rawValue: Int) { self.rawValue = rawValue }
    public static func < (lhs: TaskEntryID, rhs: TaskEntryID) -> Bool { lhs.rawValue < rhs.rawValue }
    public var description: String { "#\(rawValue)" }
}

/// Where a remote call went, without any secret.
public struct EgressDestination: Sendable, Hashable, Codable {
    public let providerName: String
    /// ``RemoteLLMProvider/cacheIdentity``: provider id plus endpoint.
    public let providerIdentity: String
    public let modelID: String
    public let isLocalNetwork: Bool

    public init(providerName: String, providerIdentity: String, modelID: String, isLocalNetwork: Bool) {
        self.providerName = providerName
        self.providerIdentity = providerIdentity
        self.modelID = modelID
        self.isLocalNetwork = isLocalNetwork
    }

    public init(target: RemoteTarget) {
        self.init(
            providerName: target.provider.displayName, providerIdentity: target.provider.cacheIdentity,
            modelID: target.modelID, isLocalNetwork: target.isLocalNetwork)
    }
}

/// One time an entry left the device.
public struct EgressRecord: Sendable, Hashable, Codable {
    public let destination: EgressDestination
    public let stepID: TaskStepID?
    public let date: Date

    public init(destination: EgressDestination, stepID: TaskStepID?, date: Date) {
        self.destination = destination
        self.stepID = stepID
        self.date = date
    }
}

/// One piece of a task's shared context.
public struct TaskEntry: Sendable, Hashable, Identifiable, Codable {
    public let id: TaskEntryID
    public let origin: Provenance
    public let labels: EntryLabels
    public let text: String
    /// ~4 characters per token, the estimate ``HybridEscalator`` budgets with.
    public let estimatedTokens: Int
    /// The step that produced it; nil for input that came from outside the plan.
    public let stepID: TaskStepID?
    /// The entries the producing step read; their labels flowed into ``labels``.
    public let derivedFrom: [TaskEntryID]
    /// Every remote call this entry went out with, oldest first.
    public internal(set) var egress: [EgressRecord]

    public var trustLevel: Trust { labels.trustLevel }
    public var sensitivityLevel: Sensitivity { labels.sensitivityLevel }
}
