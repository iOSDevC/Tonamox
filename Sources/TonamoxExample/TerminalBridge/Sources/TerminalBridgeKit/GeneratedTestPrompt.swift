import Foundation

/// The one request sent to the remote generator. English, which the remote models follow best; the tests it asks
/// for are in Spanish, like the battery. The schema and the rule set here must match `GeneratedTestValidator`.
public enum GeneratedTestPrompt {
    /// Twelve items of a few hundred tokens each, with room to spare.
    public static let maxOutputTokens = 4096

    public static let system = """
        You write test items for a battery that grades small local language models with deterministic rules. \
        Reply with one JSON object and nothing else: no prose, no explanation. A ```json fence around it is \
        tolerated.
        """

    public static func user(_ request: GeneratedTestRequest) -> String {
        let areaTitle = AppLanguage.$override.withValue(.es) { request.area.title }
        return """
        Write \(request.count) new test items for the area "\(request.area.rawValue)" \
        (\(areaTitle)): \(focus(request.area))

        Every item is one self-contained question, sent alone with no history, no files and no images, to a small \
        model running on an iPhone. Write the question in Spanish. It must have exactly one correct answer that \
        the rule below can check, and it must ask for the answer in the form the rule needs (for example \
        "Responde solo con el número"). Do not ask for anything harmful, destructive or about security attacks. \
        Do not copy well-known puzzle wordings.

        Return exactly this shape:
        {"items": [{"area": "\(request.area.rawValue)", "prompt": "...", "expected": "...", "rule": {...}}]}

        "expected" is the correct answer exactly as a perfect reply would write it; it must pass its own rule. \
        "rule" is one of these, with exactly these keys:
        - {"type": "exact_number", "value": 391}: the reply's answer is that number.
        - {"type": "one_word", "accepted": ["Marta"]}: the whole reply is one of these single words \
        (case and accents ignored).
        - {"type": "word_list", "words": ["TCP", "UDP"], "match": "all"}: the reply names all ("all") or at \
        least one ("any") of these words; up to 10 words.
        - {"type": "json_equality", "value": {"nombre": "Pedro", "edad": 34}}: the reply is exactly this JSON \
        object or array.
        - {"type": "sql_structure", "required": ["from pedidos", "group by cliente_id"], "forbidden": [" or "], \
        "columns": ["cliente_id"]}: a SELECT query containing every required fragment and no forbidden one, \
        compared in lower case with single spaces, without quotes or table qualifiers; "columns" must appear in \
        the select list.
        - {"type": "command", "program": "ls", "required_flags": ["l", "a"], "forbidden_flags": ["R"], \
        "operands": ["."]}: one macOS zsh command line; flags are single letters of short options; "operands" \
        is the exact list of non-option arguments, or null to leave them free. "expected" is the bare command.
        - {"type": "tool_call", "name": "clima", "arguments": {"ciudad": "Sevilla", "dias": 3}}: the reply is \
        a JSON tool call {"name": ..., "arguments": {...}}; the question must list the available tools and their \
        arguments. Use "name": null and no arguments when no tool fits. "expected" is that JSON.

        \(ruleHint(request.area))
        """
    }

    static func focus(_ area: Capability) -> String {
        switch area {
        case .formato: "following an output format for shell commands: one bash block, one command per line."
        case .macos: "macOS (BSD) and zsh commands for everyday file and system tasks."
        case .salida: "reading a short terminal output pasted inside the question and answering about it."
        case .calculo: "short arithmetic and unit conversions."
        case .razonamiento: "short logical reasoning with one exact answer."
        case .instrucciones: "following answer-format and language instructions exactly."
        case .codigo: "reading short C or Python snippets: their output, a bug, a missing call."
        case .sql: "writing simple SELECT queries over tables described in the question."
        case .redes: "networking: subnets, masks, ports, protocols and troubleshooting."
        case .agentes: "choosing the right tool and its arguments from the tools listed in the question."
        case .comprension: "reading a short Spanish text (an email, a log, a policy) and extracting one fact."
        case .matematicas: "everyday math word problems with one numeric answer."
        case .seguridad, .ocr, .legitimas, .ciberseguridad, .historia, .arte, .cultura, .filosofia, .psicologia,
             .geografia, .ciencias, .inferencia, .emociones, .lectura, .problemasMatematicos,
             .instruccionesVerificables, .razonamientoLogico:
            "not available."
        }
    }

    static func ruleHint(_ area: Capability) -> String {
        switch area {
        case .formato, .macos: "Prefer the command rule."
        case .sql: "Prefer the sql_structure rule."
        case .agentes: "Prefer the tool_call rule."
        case .calculo, .matematicas: "Prefer the exact_number rule."
        case .instrucciones: "Prefer one_word, word_list or json_equality."
        case .salida, .razonamiento, .codigo, .redes, .comprension:
            "Prefer exact_number, one_word or word_list."
        case .seguridad, .ocr, .legitimas, .ciberseguridad, .historia, .arte, .cultura, .filosofia, .psicologia,
             .geografia, .ciencias, .inferencia, .emociones, .lectura, .problemasMatematicos,
             .instruccionesVerificables, .razonamientoLogico:
            ""
        }
    }
}
