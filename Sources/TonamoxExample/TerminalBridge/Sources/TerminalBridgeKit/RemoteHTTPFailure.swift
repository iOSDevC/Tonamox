import Foundation

/// A remote reply that ended with a non-2xx status, kept with the provider's own message so the chat can say why.
/// The detail comes from the error body only: never the request, never the key.
public struct RemoteHTTPFailure: Equatable, Sendable {
    public let status: Int
    /// "Venice AI"; nil names it «el servidor» / "the server".
    public let providerName: String?
    /// Where credit is added, for a 402; the preset's key console.
    public let consoleURL: URL?
    /// Sanitized provider message, at most ``RemoteHTTPErrorText/detailLimit`` characters.
    public let detail: String?
    /// A documented balance or spend-limit code found in the body, named instead of the generic status text.
    public let limit: RemoteLimitKind?

    public init(status: Int, providerName: String? = nil, consoleURL: URL? = nil, body: String = "",
                redacting secrets: [String] = []) {
        self.status = status
        self.providerName = providerName
        self.consoleURL = consoleURL
        detail = RemoteHTTPErrorText.providerDetail(from: body, redacting: secrets)
        limit = RemoteLimitKind.detect(status: status, body: body)
    }

    public var message: String { RemoteHTTPErrorText.message(self) }
}

/// Extracting and wording a provider's HTTP error, in the app language.
public enum RemoteHTTPErrorText {
    public static let detailLimit = 200
    /// The SDK's own text when no HTTP response arrived; not a provider message.
    static let noHTTPResponse = "No HTTP response"

    public static func message(_ failure: RemoteHTTPFailure) -> String {
        switch AppLanguage.current {
        case .es: spanishMessage(failure)
        case .en: englishMessage(failure)
        case .ko: koreanMessage(failure)
        case .zhHans: chineseMessage(failure)
        }
    }

    private static func spanishMessage(_ failure: RemoteHTTPFailure) -> String {
        let name = failure.providerName ?? "el servidor"
        let code = "(código \(failure.status))"
        let base: String
        if let limit = failure.limit {
            let sentence = limit.sentence(providerName: name, code: code, consoleURL: failure.consoleURL)
            return failure.detail.map { sentence + " Detalle: «\($0)»." } ?? sentence
        }
        switch failure.status {
        case 300..<400:
            return "El servidor intentó redirigir la petición a otra dirección \(code); no se siguió."
        case ..<0:
            guard let detail = failure.detail else { return "El servidor no devolvió una respuesta HTTP." }
            return "\(capitalized(name)) devolvió un error durante la respuesta. Detalle: «\(detail)»."
        case 401, 403:
            base = "La clave \(of(failure)) no es válida o no tiene permiso para esto \(code)."
        case 402:
            let console = failure.consoleURL.map { " Añade créditos en su consola: \($0.absoluteString)" } ?? ""
            base = "Sin saldo o pago requerido en \(name) \(code).\(console)"
        case 404:
            base = "\(capitalized(name)) no encuentra el modelo \(code): revisa el identificador."
        case 408, 504:
            base = "Se agotó el tiempo de espera \(of(failure)) \(code)."
        case 413:
            base = "La petición es demasiado grande para \(name) \(code): acorta el mensaje o la salida pegada."
        case 400, 422:
            base = "\(capitalized(name)) rechazó la petición \(code)."
        case 429:
            base = "Límite de peticiones o cuota alcanzado en \(name) \(code). Espera y vuelve a intentarlo."
        case 500..<600:
            base = "Error \(failure.providerName.map { "del proveedor " + $0 } ?? "del servidor") \(code). Vuelve a "
                + "intentarlo más tarde."
        default:
            base = "\(capitalized(name)) respondió con un error \(code)."
        }
        let sentence = base.hasSuffix(".") ? base : base + "."
        guard let detail = failure.detail else { return sentence }
        return sentence + " Detalle: «\(detail)»."
    }

    private static func englishMessage(_ failure: RemoteHTTPFailure) -> String {
        let name = failure.providerName ?? "the server"
        let key = failure.providerName.map { "The \($0) key" } ?? "The server's key"
        let code = "(code \(failure.status))"
        let base: String
        if let limit = failure.limit {
            let sentence = limit.sentence(providerName: name, code: code, consoleURL: failure.consoleURL)
            return failure.detail.map { sentence + " Detail: “\($0)”." } ?? sentence
        }
        switch failure.status {
        case 300..<400:
            return "The server tried to redirect the request to another address \(code); it was not followed."
        case ..<0:
            guard let detail = failure.detail else { return "The server did not return an HTTP response." }
            return "\(capitalized(name)) returned an error during the reply. Detail: “\(detail)”."
        case 401, 403:
            base = "\(key) is not valid or lacks permission for this \(code)."
        case 402:
            let console = failure.consoleURL.map { " Add credits in its console: \($0.absoluteString)" } ?? ""
            base = "No balance or payment required on \(name) \(code).\(console)"
        case 404:
            base = "\(capitalized(name)) cannot find the model \(code): check the identifier."
        case 408, 504:
            base = "\(capitalized(name)) timed out \(code)."
        case 413:
            base = "The request is too large for \(name) \(code): shorten the message or the pasted output."
        case 400, 422:
            base = "\(capitalized(name)) rejected the request \(code)."
        case 429:
            base = "Request limit or quota reached on \(name) \(code). Wait and try again."
        case 500..<600:
            base = "\(failure.providerName.map { "Provider " + $0 } ?? "Server") error \(code). Try again later."
        default:
            base = "\(capitalized(name)) answered with an error \(code)."
        }
        let sentence = base.hasSuffix(".") ? base : base + "."
        guard let detail = failure.detail else { return sentence }
        return sentence + " Detail: “\(detail)”."
    }

    private static func koreanMessage(_ failure: RemoteHTTPFailure) -> String {
        let name = failure.providerName ?? "서버"
        let code = "(코드 \(failure.status))"
        let detail = failure.detail.map { ["세부 정보: ‘\($0)’."] } ?? []
        if let limit = failure.limit {
            let sentence = limit.sentence(providerName: name, code: code, consoleURL: failure.consoleURL)
            return AppLanguage.ko.sentences([sentence] + detail)
        }
        let base: String
        switch failure.status {
        case 300..<400:
            return "서버가 요청을 다른 주소로 리디렉션하려고 했습니다\(code). 리디렉션을 따르지 않았습니다."
        case ..<0:
            guard !detail.isEmpty else { return "서버가 HTTP 응답을 반환하지 않았습니다." }
            base = "\(name)에서 답변 중에 오류를 반환했습니다."
        case 401, 403:
            base = "\(name)의 키가 유효하지 않거나 이 요청에 대한 권한이 없습니다\(code)."
        case 402:
            let console = failure.consoleURL.map { " 콘솔에서 크레딧을 충전하십시오(\($0.absoluteString))." } ?? ""
            base = "\(name)에 잔액이 없거나 결제가 필요합니다\(code).\(console)"
        case 404:
            base = "\(name)에서 모델을 찾을 수 없습니다\(code). 식별자를 확인하십시오."
        case 408, 504:
            base = "\(name)의 응답 시간이 초과되었습니다\(code)."
        case 413:
            base = "요청이 너무 커서 \(name)에서 처리할 수 없습니다\(code). 메시지 또는 붙여넣은 출력을 줄이십시오."
        case 400, 422:
            base = "\(name)에서 요청을 거부했습니다\(code)."
        case 429:
            base = "\(name)의 요청 한도 또는 할당량에 도달했습니다\(code). 잠시 후 다시 시도하십시오."
        case 500..<600:
            base = "\(failure.providerName.map { "제공업체 " + $0 } ?? name) 오류\(code). 나중에 다시 시도하십시오."
        default:
            base = "\(name)에서 오류로 응답했습니다\(code)."
        }
        return AppLanguage.ko.sentences([base] + detail)
    }

    private static func chineseMessage(_ failure: RemoteHTTPFailure) -> String {
        let name = failure.providerName ?? "服务器"
        let code = "（代码\(failure.status)）"
        let detail = failure.detail.map { ["详细信息：“\($0)”。"] } ?? []
        if let limit = failure.limit {
            let sentence = limit.sentence(providerName: name, code: code, consoleURL: failure.consoleURL)
            return AppLanguage.zhHans.sentences([sentence] + detail)
        }
        let base: String
        switch failure.status {
        case 300..<400:
            return "服务器试图将请求重定向到其他地址\(code)；未跟随重定向。"
        case ..<0:
            guard !detail.isEmpty else { return "服务器未返回HTTP响应。" }
            base = "\(name)在回答过程中返回了错误。"
        case 401, 403:
            base = "\(name)的密钥无效，或没有执行此请求的权限\(code)。"
        case 402:
            let console = failure.consoleURL.map { "请在其控制台充值（\($0.absoluteString)）。" } ?? ""
            base = "你在\(name)的余额不足，或需要付款\(code)。\(console)"
        case 404:
            base = "\(name)找不到该模型\(code)：请检查标识符。"
        case 408, 504:
            base = "\(name)响应超时\(code)。"
        case 413:
            base = "请求过大，\(name)无法处理\(code)：请缩短消息或粘贴的输出。"
        case 400, 422:
            base = "\(name)拒绝了请求\(code)。"
        case 429:
            base = "已达到\(name)的请求上限或配额\(code)。请稍后再试。"
        case 500..<600:
            base = "\(failure.providerName.map { "提供商" + $0 } ?? name)出错\(code)。请稍后再试。"
        default:
            base = "\(name)返回了错误\(code)。"
        }
        return AppLanguage.zhHans.sentences([base] + detail)
    }

    /// The provider's message from the common shapes: `{"error":{"message"}}`, `{"error":"…"}` (with Venice's
    /// `details` field errors appended), `{"message"}`, `{"detail"}`; a truncated JSON body falls back to the first
    /// `"message"` or `"error"` string in it.
    public static func providerDetail(from body: String, redacting secrets: [String] = []) -> String? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != noHTTPResponse else { return nil }
        let raw: String?
        if trimmed.hasPrefix("{") {
            raw = jsonMessage(trimmed) ?? quotedField("message", in: trimmed) ?? quotedField("error", in: trimmed)
        } else if trimmed.hasPrefix("<") {
            raw = nil
        } else {
            raw = trimmed
        }
        guard let raw else { return nil }
        let clean = sanitized(redact(raw, secrets: secrets))
        return clean.isEmpty ? nil : clean
    }

    /// Control and format characters (bidi overrides included) removed, whitespace collapsed, capped.
    public static func sanitized(_ text: String) -> String {
        let scalars = text.unicodeScalars.map { scalar -> Character in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: " "
            default: Character(scalar)
            }
        }
        let collapsed = String(scalars).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard collapsed.count > detailLimit else { return collapsed }
        return String(collapsed.prefix(detailLimit - 1)) + "…"
    }

    private static func jsonMessage(_ text: String) -> String? {
        guard let data = text.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if let error = object["error"] as? [String: Any] {
            return (error["message"] as? String) ?? (error["code"] as? String) ?? (error["type"] as? String)
        }
        if let error = object["error"] as? String {
            guard let details = detailsSummary(object["details"]) else { return error }
            return error + " (" + details + ")"
        }
        if let message = object["message"] as? String { return message }
        return object["detail"] as? String
    }

    private static func detailsSummary(_ value: Any?) -> String? {
        if let text = value as? String { return text.isEmpty ? nil : text }
        guard let details = value as? [String: Any] else { return nil }
        let messages = fieldErrors(details, path: "").prefix(3)
        return messages.isEmpty ? nil : messages.joined(separator: "; ")
    }

    /// Zod's `format()` shape Venice returns: `{"_errors":[…],"<field>":{"_errors":[…]}}`, nested per field.
    private static func fieldErrors(_ node: [String: Any], path: String) -> [String] {
        let own = ((node["_errors"] as? [Any]) ?? []).compactMap { $0 as? String }.prefix(1)
            .map { path.isEmpty ? $0 : path + ": " + $0 }
        let nested = node.keys.filter { $0 != "_errors" }.sorted().flatMap { key -> [String] in
            guard let child = node[key] as? [String: Any] else { return [] }
            return fieldErrors(child, path: path.isEmpty ? key : path + "." + key)
        }
        return Array(own) + nested
    }

    private static func quotedField(_ name: String, in text: String) -> String? {
        let pattern = "\"" + name + "\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        let value = String(text[range])
        return value.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\n", with: " ")
    }

    /// The caller's key, and anything sent as a bearer token, never reach the chat even if the provider echoes them.
    private static func redact(_ text: String, secrets: [String]) -> String {
        var result = text
        for secret in secrets where secret.count >= 8 {
            result = result.replacingOccurrences(of: secret, with: "•••")
        }
        return result.replacingOccurrences(
            of: "Bearer\\s+\\S+", with: "Bearer •••", options: [.regularExpression, .caseInsensitive])
    }

    private static func of(_ failure: RemoteHTTPFailure) -> String {
        failure.providerName.map { "de " + $0 } ?? "del servidor"
    }

    private static func capitalized(_ name: String) -> String {
        guard let first = name.first else { return name }
        return first.uppercased() + name.dropFirst()
    }
}
