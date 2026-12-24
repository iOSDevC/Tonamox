import Foundation

/// A rejected `tonamox imagegen` command line.
package struct ImageGenUsageError: Error, Equatable {
    package let message: String
}

/// What `tonamox imagegen` was asked to do. Pure, and here instead of in the executable so a test target reaches it.
package enum ImageGenCommandLine: Sendable {
    case help
    case generate(ImageGenRequest, outputDirectory: URL?)

    /// Tonamox's own bounds; mflux has none. FLUX works in 16 px steps.
    package static let sideRange = 256...2048
    package static let sideStep = 16
    /// mflux's `--quantize` choices.
    package static let quantizeChoices = [3, 4, 5, 6, 8]

    package static let usage = """
        usage: tonamox imagegen "<prompt>" [--model schnell|dev|<repo>] [--base-model schnell|dev]
                                [--width N] [--height N] [--steps N] [--seed N] [--quantize 3|4|5|6|8]
                                [--lora <file.safetensors> [--lora-scale S]]... [--low-ram] [--out <dir>]

          --width, --height  a multiple of 16 from 256 to 2048 (default 1024)
          --seed             picked and printed when left out
          Prints the path of the PNG. Ctrl-C stops mflux.

        """

    package static func parse(_ arguments: [String]) throws -> ImageGenCommandLine {
        guard let prompt = arguments.first else { throw ImageGenUsageError(message: "missing prompt") }
        if isHelp(prompt) { return .help }
        guard !prompt.hasPrefix("--") else {
            throw ImageGenUsageError(message: "the prompt goes first, before \(prompt)")
        }
        guard !prompt.allSatisfy(\.isWhitespace) else { throw ImageGenUsageError(message: "missing prompt") }

        var draft = Draft(request: ImageGenRequest(prompt: prompt))
        var remaining = arguments.dropFirst()
        while let argument = remaining.popFirst() {
            if isHelp(argument) { return .help }
            try draft.apply(argument, following: &remaining)
        }
        return .generate(draft.request, outputDirectory: draft.outputDirectory)
    }

    private static func isHelp(_ argument: String) -> Bool {
        argument == "--help" || argument == "-h"
    }
}

private struct Draft {
    var request: ImageGenRequest
    var outputDirectory: URL?

    mutating func apply(_ option: String, following: inout ArraySlice<String>) throws {
        switch option {
        case "--width", "--height", "--steps", "--seed", "--quantize", "--lora-scale":
            try applyNumber(option, following: &following)
        case "--model":
            request.model = try value(of: option, from: &following)
        case "--base-model":
            request.baseModel = try value(of: option, from: &following)
        case "--lora":
            request.loras.append(LoRA(url: URL(fileURLWithPath: try value(of: option, from: &following))))
        case "--out":
            outputDirectory = URL(fileURLWithPath: try value(of: option, from: &following), isDirectory: true)
        case "--low-ram":
            request.lowRAM = true
        default:
            throw ImageGenUsageError(message: option.hasPrefix("-") ? "unknown flag \(option)"
                                        : "unexpected argument \"\(option)\" (quote the prompt)")
        }
    }

    private mutating func applyNumber(_ option: String, following: inout ArraySlice<String>) throws {
        switch option {
        case "--width":
            request.width = try side(option, from: &following)
        case "--height":
            request.height = try side(option, from: &following)
        case "--steps":
            request.steps = try number(option, from: &following, expected: "a positive whole number") { $0 > 0 }
        case "--seed":
            request.seed = try number(option, from: &following, expected: "a whole number from 0 to \(UInt64.max)")
        case "--quantize":
            let choices = ImageGenCommandLine.quantizeChoices
            request.quantize = try number(option, from: &following,
                                          expected: "one of \(choices.map(String.init).joined(separator: ", "))",
                                          where: choices.contains)
        default:
            guard let last = request.loras.indices.last else {
                throw ImageGenUsageError(message: "--lora-scale goes after the --lora it applies to")
            }
            request.loras[last].scale = try number(option, from: &following, expected: "a number", where: \.isFinite)
        }
    }

    private func value(of option: String, from following: inout ArraySlice<String>) throws -> String {
        guard let text = following.popFirst(), !text.isEmpty, !text.hasPrefix("--") else {
            throw ImageGenUsageError(message: "\(option) needs a value")
        }
        return text
    }

    private func side(_ option: String, from following: inout ArraySlice<String>) throws -> Int {
        let range = ImageGenCommandLine.sideRange
        let step = ImageGenCommandLine.sideStep
        return try number(option, from: &following,
                          expected: "a multiple of \(step) from \(range.lowerBound) to \(range.upperBound)") {
            range.contains($0) && $0.isMultiple(of: step)
        }
    }

    private func number<Number: LosslessStringConvertible>(
        _ option: String, from following: inout ArraySlice<String>, expected: String,
        where isValid: (Number) -> Bool = { _ in true }
    ) throws -> Number {
        let text = try value(of: option, from: &following)
        guard let parsed = Number(text), isValid(parsed) else {
            throw ImageGenUsageError(message: "\(option) needs \(expected), not \"\(text)\"")
        }
        return parsed
    }
}
