import Foundation

/// One generated image and everything needed to repeat its run. ``ImageHistoryStore`` keeps it next to the PNG.
///
/// A field added later must be optional: a record that does not decode is left out of the list.
public struct ImageHistoryRecord: Codable, Sendable, Identifiable, Equatable {
    /// What made the image. A value this version does not know is kept as it is.
    public enum Engine: RawRepresentable, Codable, Sendable, Hashable {
        case coreML
        case flux
        case imagePlayground
        /// Written by a newer version of the app.
        case unknown(String)

        public init(rawValue: String) {
            switch rawValue {
            case "coreML": self = .coreML
            case "flux": self = .flux
            case "imagePlayground": self = .imagePlayground
            default: self = .unknown(rawValue)
            }
        }

        public var rawValue: String {
            switch self {
            case .coreML: "coreML"
            case .flux: "flux"
            case .imagePlayground: "imagePlayground"
            case .unknown(let name): name
            }
        }

        public init(from decoder: any Decoder) throws {
            self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }

    public internal(set) var id: UUID
    public var createdAt: Date
    public var engine: Engine
    public var modelID: String
    public var modelName: String
    /// The commit the model was downloaded from, when known.
    public var modelRevision: String?
    /// The prompt as typed, without the style's words.
    public var prompt: String
    /// The prompt as sent to the model.
    public var finalPrompt: String
    public var styleID: String?
    public var negativePrompt: String
    public var steps: Int?
    public var guidance: Double?
    public var seed: UInt64?
    /// Position in the run, from 0. The images of one run share a seed, so repeating one needs the whole run.
    public var imageIndex: Int
    /// Images asked for in the run.
    public var imageCount: Int
    /// `DiffusionComputeUnits.rawValue` for Core ML.
    public var computeUnits: String?
    public var width: Int
    public var height: Int
    public var elapsedSeconds: Double?
    /// How far the run could move away from the start image; `nil` without one.
    public var strength: Float?
    /// Set by ``ImageHistoryStore/save(_:imageAt:startImagePNG:)`` from the picture it receives.
    public internal(set) var hasStartImage: Bool
    /// The text an app draws over the image with ``PictureCaption``; the stored image does not have it. Changed later
    /// with ``ImageHistoryStore/setCaption(_:of:)``.
    public var caption: String?

    public init(id: UUID = UUID(), createdAt: Date = Date(), engine: Engine, modelID: String, modelName: String,
                modelRevision: String? = nil, prompt: String, finalPrompt: String, styleID: String? = nil,
                negativePrompt: String = "", steps: Int? = nil, guidance: Double? = nil, seed: UInt64? = nil,
                imageIndex: Int = 0, imageCount: Int = 1, computeUnits: String? = nil, width: Int, height: Int,
                elapsedSeconds: Double? = nil, strength: Float? = nil, hasStartImage: Bool = false,
                caption: String? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.engine = engine
        self.modelID = modelID
        self.modelName = modelName
        self.modelRevision = modelRevision
        self.prompt = prompt
        self.finalPrompt = finalPrompt
        self.styleID = styleID
        self.negativePrompt = negativePrompt
        self.steps = steps
        self.guidance = guidance
        self.seed = seed
        self.imageIndex = imageIndex
        self.imageCount = imageCount
        self.computeUnits = computeUnits
        self.width = width
        self.height = height
        self.elapsedSeconds = elapsedSeconds
        self.strength = strength
        self.hasStartImage = hasStartImage
        self.caption = PictureCaption(caption)?.text
    }
}
