@testable import TonamoxCore

extension SamplingSettings {
    static let greedy = SamplingSettings(temperature: 0, topP: 0.95)
    static let warm = SamplingSettings(temperature: 0.7, topP: 0.95)
}
