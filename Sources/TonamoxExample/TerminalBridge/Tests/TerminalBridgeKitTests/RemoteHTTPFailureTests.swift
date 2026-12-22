import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct RemoteHTTPFailureTests {
    private func venice(_ status: Int, body: String = "") -> RemoteHTTPFailure {
        RemoteHTTPFailure(status: status, providerName: "Venice AI", consoleURL: ProviderPreset.venice.keyConsoleURL,
                          body: body)
    }

    @Test func venice402NamesTheBalanceTheConsoleAndTheProviderMessage() {
        let failure = venice(402, body: #"{"error":"Insufficient USD or Diem balance to complete request"}"#)
        #expect(failure.message == "Sin saldo o pago requerido en Venice AI (código 402). Añade créditos en su "
            + "consola: https://venice.ai/settings/api. Detalle: «Insufficient USD or Diem balance to complete "
            + "request».")
    }

    @Test func extractsTheCommonBodyShapes() {
        let openAI = #"{"error":{"message":"Model not found","type":"invalid_request_error","code":"model_not_found"}}"#
        #expect(RemoteHTTPErrorText.providerDetail(from: openAI) == "Model not found")
        #expect(RemoteHTTPErrorText.providerDetail(from: #"{"error":{"code":"rate_limited"}}"#) == "rate_limited")
        #expect(RemoteHTTPErrorText.providerDetail(from: #"{"error":"Invalid request parameters","details":{"#
            + #""_errors":[],"model":{"_errors":["Required"]}},"issues":[]}"#) == "Invalid request parameters (model: Required)")
        #expect(RemoteHTTPErrorText.providerDetail(from: #"{"error":"Bad","details":{"_errors":[],"#
            + #""messages":{"0":{"content":{"_errors":["Expected string"]}}},"max_tokens":{"_errors":["Too big"]}}}"#)
            == "Bad (max_tokens: Too big; messages.0.content: Expected string)")
        #expect(RemoteHTTPErrorText.providerDetail(from: #"{"error":"Bad","details":{"_errors":[]}}"#) == "Bad")
        #expect(RemoteHTTPErrorText.providerDetail(from: #"{"message":"quota exceeded"}"#) == "quota exceeded")
        #expect(RemoteHTTPErrorText.providerDetail(from: #"{"detail":"Not authenticated"}"#) == "Not authenticated")
        #expect(RemoteHTTPErrorText.providerDetail(from: #"{"x402Version":2,"error":"Authentication required","#
            + #""accepts":[]}"#) == "Authentication required")
    }

    @Test func aTruncatedJSONBodyStillYieldsItsMessage() {
        let cut = #"{"error":{"message":"Your request exceeds the model\"s maximum context","type":"inval"#
        #expect(RemoteHTTPErrorText.providerDetail(from: cut) == #"Your request exceeds the model"s maximum context"#)
    }

    @Test func htmlEmptyAndTheSDKPlaceholderGiveNoDetail() {
        #expect(RemoteHTTPErrorText.providerDetail(from: "<html><body>502 Bad Gateway</body></html>") == nil)
        #expect(RemoteHTTPErrorText.providerDetail(from: "  \n") == nil)
        #expect(RemoteHTTPErrorText.providerDetail(from: "No HTTP response") == nil)
        #expect(RemoteHTTPErrorText.providerDetail(from: "{}") == nil)
        #expect(RemoteHTTPErrorText.providerDetail(from: "Payment Required") == "Payment Required")
    }

    @Test func detailIsSanitizedAndCapped() throws {
        let hostile = "{\"error\":\"line\\u0007one\\nline\\u202Etwo\\t  three\"}"
        #expect(RemoteHTTPErrorText.providerDetail(from: hostile) == "line one line two three")
        let long = try #require(RemoteHTTPErrorText.providerDetail(
            from: #"{"error":""# + String(repeating: "a", count: 500) + #""}"#))
        #expect(long.count == RemoteHTTPErrorText.detailLimit)
        #expect(long.hasSuffix("…"))
    }

    @Test func theKeyNeverReachesTheMessage() {
        let key = "sk-test-0123456789abcdef"
        let failure = RemoteHTTPFailure(status: 401, providerName: "OpenRouter",
                                        body: #"{"error":{"message":"Bad key sk-test-0123456789abcdef"}}"#,
                                        redacting: [key])
        #expect(!failure.message.contains(key))
        #expect(failure.message.contains("•••"))
        let bearer = RemoteHTTPErrorText.providerDetail(from: #"{"error":"Header Bearer abc.def.ghi rejected"}"#)
        #expect(bearer == "Header Bearer ••• rejected")
    }

    @Test(arguments: [
        (401, "La clave de Venice AI no es válida o no tiene permiso para esto (código 401)."),
        (403, "La clave de Venice AI no es válida o no tiene permiso para esto (código 403)."),
        (404, "Venice AI no encuentra el modelo (código 404): revisa el identificador."),
        (408, "Se agotó el tiempo de espera de Venice AI (código 408)."),
        (504, "Se agotó el tiempo de espera de Venice AI (código 504)."),
        (413, "La petición es demasiado grande para Venice AI (código 413): acorta el mensaje o la salida pegada."),
        (400, "Venice AI rechazó la petición (código 400)."),
        (422, "Venice AI rechazó la petición (código 422)."),
        (429, "Límite de peticiones o cuota alcanzado en Venice AI (código 429). Espera y vuelve a intentarlo."),
        (500, "Error del proveedor Venice AI (código 500). Vuelve a intentarlo más tarde."),
        (503, "Error del proveedor Venice AI (código 503). Vuelve a intentarlo más tarde."),
        (418, "Venice AI respondió con un error (código 418)."),
        (307, "El servidor intentó redirigir la petición a otra dirección (código 307); no se siguió."),
        (-1, "El servidor no devolvió una respuesta HTTP."),
    ])
    func eachStatusHasItsSpanishMessage(status: Int, expected: String) {
        #expect(venice(status).message == expected)
    }

    @Test func anUnnamedServerReadsNaturally() {
        #expect(RemoteHTTPFailure(status: 401).message
            == "La clave del servidor no es válida o no tiene permiso para esto (código 401).")
        #expect(RemoteHTTPFailure(status: 502).message == "Error del servidor (código 502). Vuelve a intentarlo más tarde.")
        #expect(RemoteHTTPFailure(status: 402).message == "Sin saldo o pago requerido en el servidor (código 402).")
    }

    @Test func aStreamErrorWithoutStatusKeepsTheProviderMessage() {
        #expect(venice(-1, body: "Quota exceeded for this model").message
            == "Venice AI devolvió un error durante la respuesta. Detalle: «Quota exceeded for this model».")
    }

    @Test func paymentRequiredStopsABatteryRunAndBusyStaysBusy() {
        #expect(ProbeErrorKind(serverStatus: 402) == .stopsRun)
        #expect(ProbeErrorKind(serverStatus: 429) == .busy)
        #expect(ProbeErrorKind(serverStatus: 503) == .busy)
        #expect(ProbeErrorKind(serverStatus: 500) == .other)
    }
}
