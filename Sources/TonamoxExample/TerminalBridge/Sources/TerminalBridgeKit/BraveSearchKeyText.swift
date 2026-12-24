import Foundation

/// Copy and pure helpers for the «Búsqueda web» section of «Proveedores», where the Brave Search API key lives.
public enum BraveSearchKeyText {
    /// Keychain account of the key, next to the providers' `cloud.<id>` accounts.
    public static let keychainAccount = "websearch.brave"

    public static var sectionTitle: String {
        AppLanguage.current.pick(es: "Búsqueda web", en: "Web Search", ko: "웹 검색", zh: "网页搜索")
    }
    public static var keyField: String {
        AppLanguage.current.pick(es: "Clave de Brave Search API", en: "Brave Search API Key",
                                 ko: "Brave Search API 키", zh: "Brave Search API密钥")
    }
    public static var replaceKeyPrompt: String {
        AppLanguage.current.pick(es: "Clave guardada; escribe otra para cambiarla",
                                 en: "Key saved; type another to change it",
                                 ko: "저장된 키 있음. 변경하려면 다른 키 입력", zh: "已保存密钥；输入其他密钥即可更改")
    }
    public static var save: String { AppLanguage.current.pick(es: "Guardar", en: "Save", ko: "저장", zh: "保存") }
    public static var deleteKey: String {
        AppLanguage.current.pick(es: "Borrar clave", en: "Delete Key", ko: "키 삭제", zh: "删除密钥")
    }
    public static var storedKeyRow: String {
        AppLanguage.current.pick(es: "Clave guardada", en: "Saved Key", ko: "저장된 키", zh: "已保存的密钥")
    }
    public static var getKey: String {
        AppLanguage.current.pick(es: "Obtener una clave", en: "Get a Key", ko: "키 받기", zh: "获取密钥")
    }
    public static let getKeySymbol = "arrow.up.right.square"
    public static var getKeyHint: String {
        AppLanguage.current.pick(es: "Abre el panel de Brave Search API en Safari.",
                                 en: "Opens the Brave Search API dashboard in Safari.",
                                 ko: "Safari에서 Brave Search API 대시보드를 엽니다.", zh: "在Safari中打开Brave Search API控制台。")
    }
    public static var deleteConfirmation: String {
        AppLanguage.current.pick(es: "¿Borrar la clave de Brave Search API?", en: "Delete the Brave Search API Key?",
                                 ko: "Brave Search API 키를 삭제하겠습니까?", zh: "删除Brave Search API密钥？")
    }
    public static var enterKey: String {
        AppLanguage.current.pick(es: "Escribe la clave API.", en: "Type the API key.", ko: "API 키를 입력하십시오.",
                                 zh: "请输入API密钥。")
    }
    public static var saved: String {
        AppLanguage.current.pick(es: "Clave guardada.", en: "Key saved.", ko: "키를 저장했습니다.", zh: "已保存密钥。")
    }
    public static var deleted: String {
        AppLanguage.current.pick(es: "Clave borrada.", en: "Key deleted.", ko: "키를 삭제했습니다.", zh: "已删除密钥。")
    }
    public static var saveFailed: String {
        AppLanguage.current.pick(es: "No se pudo guardar la clave en el llavero.",
                                 en: "The key could not be saved in the Keychain.",
                                 ko: "키를 키체인에 저장할 수 없습니다.", zh: "无法将密钥保存到钥匙串。")
    }

    public static let consoleURL: URL = {
        guard let url = URL(string: "https://api-dashboard.search.brave.com/app/keys") else {
            preconditionFailure("Invalid Brave console URL")
        }
        return url
    }()

    public static var egressNote: String {
        AppLanguage.current.pick(
            es: "Al buscar, la consulta (sin los datos personales que se detecten) y esta clave se envían a "
                + "api.search.brave.com, junto con tu dirección IP. Nada sale del iPhone hasta que apruebas la "
                + "búsqueda; cada aprobación cubre un número limitado de búsquedas.",
            en: "When searching, the query (without the personal data detected) and this key are sent to "
                + "api.search.brave.com, along with your IP address. Nothing leaves the iPhone until you approve the "
                + "search; each approval covers a limited number of searches.",
            ko: """
                검색할 때 검색어(감지된 개인정보는 제외)와 이 키가 사용자의 IP 주소와 함께 api.search.brave.com으로 전송됩니다. \
                검색을 승인하기 전에는 아무것도 iPhone 외부로 전송되지 않으며, 한 번의 승인은 제한된 횟수의 검색에만 적용됩니다.
                """,
            zh: """
                搜索时，查询内容（不含检测到的个人数据）和此密钥会连同你的IP地址一起发送到api.search.brave.com。在你批准搜索之前，\
                任何内容都不会离开iPhone；每次批准仅涵盖有限次数的搜索。
                """)
    }
    public static var costNote: String {
        AppLanguage.current.pick(
            es: "Brave cobra por petición y cada búsqueda son dos peticiones (dos páginas). Sus condiciones no "
                + "permiten guardar los resultados: Tonamox solo los usa para la respuesta.",
            en: "Brave charges per request and each search is two requests (two pages). Its terms do not allow "
                + "storing the results: Tonamox only uses them for the reply.",
            ko: """
                Brave는 요청 단위로 요금을 부과하며, 검색 한 번에 요청 두 건(두 페이지)이 발생합니다. Brave의 약관은 결과 저장을 \
                허용하지 않습니다. Tonamox는 결과를 답변에만 사용합니다.
                """,
            zh: "Brave按请求收费，每次搜索为两次请求（两页）。其条款不允许保存搜索结果：Tonamox仅将结果用于回答。")
    }
    public static var keyStorageNote: String { ProvidersFormText.keyFooter }

    public static var footer: String { AppLanguage.current.sentences([egressNote, costNote, keyStorageNote]) }

    /// VoiceOver label of the stored-key row; never reads the key itself.
    public static var storedKeySpokenLabel: String {
        AppLanguage.current.pick(es: "Clave de Brave Search API guardada", en: "Brave Search API key saved",
                                 ko: "Brave Search API 키 저장됨", zh: "已保存Brave Search API密钥")
    }

    private static let bullets = String(repeating: "•", count: 8)
    private static let minimumLengthForSuffix = 16
    private static let suffixLength = 4

    /// Eight bullets, plus the last four characters when the key is long enough that they reveal little.
    public static func masked(_ key: String) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= minimumLengthForSuffix else { return bullets }
        return bullets + String(trimmed.suffix(suffixLength))
    }
}
