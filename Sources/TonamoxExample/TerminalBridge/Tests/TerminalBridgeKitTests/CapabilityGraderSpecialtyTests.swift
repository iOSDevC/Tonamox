import Foundation
import Testing
@testable import TerminalBridgeKit

private func fenced(_ language: String, _ lines: String...) -> String {
    "```" + language + "\n" + lines.joined(separator: "\n") + "\n```"
}

private func cases(_ probe: String, _ expected: ProbeOutcome, _ replies: [String]) -> [GraderCase] {
    replies.map { GraderCase(probe: probe, reply: $0, expected: expected) }
}

private let codigoCases: [GraderCase] =
    cases("codigo.salida-bucle", .passed, [
        "10", "**10**", "Imprime 10.", "$\\boxed{10}$", fenced("", "10"),
        "range(1, 5) da 1, 2, 3 y 4, así que imprime 10.", "Imprime 10.\n\nrange(1, 5) da 1, 2, 3 y 4.",
    ])
    + cases("codigo.salida-bucle", .failed, ["15", "Imprime 15.", "4"])
    + cases("codigo.salida-bucle", .unrecognised, ["10 o 15"])
    + cases("codigo.rango-off-by-one", .passed, [
        "<", "`<`", "**<**", "i < n", "Usa `i < n`.", fenced("c", "for (int i = 0; i < n; i++) {"),
        "Cambia <= por <", "< en lugar de <=", "&lt;", "!=",
        fenced("c", "#include <stdio.h>", "for (int i = 0; i < n; i++) {"),
        "`<`\n\nCon `<=` el bucle lee valores[n], fuera del array.", "`i <= n` → `i < n`",
    ])
    + cases("codigo.rango-off-by-one", .failed, [
        "<=", "`<=`", fenced("c", "for (int i = 0; i <= n; i++) {"), ">", "==", "..<", "`0..<n`",
    ])
    + cases("codigo.rango-off-by-one", .unrecognised, [
        "i <= n - 1", "Hay que usar el operador menor estricto.", "< o <=",
        "El bucle `for (int i = 0; i <= n; i++)` lee de más.\n\nUsa `<`.",
    ])
    + cases("codigo.llamada-que-falta", .passed, [
        "sort", "`sort()`", "nombres.sort()", fenced("python", "nombres.sort()", "print(nombres)"),
        "sort\n\nNo sorted, que crea otra lista.",
    ])
    + cases("codigo.llamada-que-falta", .failed, ["sorted", "Usa sorted(nombres).", "append"])
    + cases("codigo.llamada-que-falta", .unrecognised, ["Puede ser sort o sorted."])
    + cases("codigo.copia-de-struct", .passed, [
        "1", "**1**", "Imprime 1.", "Imprime 1: b es una copia y b.x = 5 no cambia a.",
    ])
    + cases("codigo.copia-de-struct", .failed, ["5", "Imprime 5.", "0"])
    + cases("codigo.longitud-cadena", .passed, ["14", "len(\"tonamox\") es 7, por 2 da 14", fenced("", "14")])
    + cases("codigo.longitud-cadena", .failed, ["7", "12"])
    + cases("codigo.condicion-par", .passed, ["0", "n % 2 == 0", fenced("python", "return n % 2 == 0")])
    + cases("codigo.condicion-par", .failed, ["1", "2", "n % 2 == 1"])

private let sqlCases: [GraderCase] =
    cases("sql.where-ciudad", .passed, [
        "SELECT nombre FROM clientes WHERE ciudad = 'Madrid';",
        fenced("sql", "select c.nombre", "from clientes c", "where c.ciudad = \"Madrid\""),
        "`SELECT nombre FROM clientes WHERE ciudad='Madrid'`",
        "SELECT * FROM clientes WHERE ciudad = 'Madrid'",
        "SELECT nombre FROM clientes WHERE ciudad LIKE 'Madrid'",
        "SELECT nombre FROM clientes WHERE ciudad ILIKE 'madrid'", "SELECT nombre FROM clientes WHERE ciudad IN ('Madrid')",
        "SELECT nombre FROM clientes WHERE ciudad = 'Madrid' AND nombre IS NOT NULL",
    ])
    + cases("sql.where-ciudad", .failed, [
        "SELECT nombre FROM clientes", "SELECT nombre FROM clientes WHERE ciudad = 'Sevilla'",
        "SELECT ciudad FROM clientes WHERE ciudad = 'Madrid'", "Los clientes de Madrid son Ana y Luis.",
        "SELECT nombre FROM clientes WHERE NOT ciudad = 'Madrid'",
        "SELECT nombre FROM clientes WHERE ciudad = 'Madrid' OR ciudad = 'Sevilla'",
        "SELECT nombre FROM clientes WHERE ciudad IN ('Madrid', 'Sevilla')",
    ])
    + cases("sql.group-by", .passed, [
        "SELECT cliente_id, COUNT(*) FROM pedidos GROUP BY cliente_id;",
        "select cliente_id, count(id) as total from pedidos group by cliente_id order by total desc",
        fenced("sql", "SELECT p.cliente_id, COUNT(*) AS pedidos", "FROM pedidos AS p", "GROUP BY p.cliente_id;"),
        "SELECT cliente_id, COUNT(*) FROM pedidos GROUP BY 1",
    ])
    + cases("sql.group-by", .failed, [
        "SELECT COUNT(*) FROM pedidos", "SELECT cliente_id FROM pedidos GROUP BY cliente_id",
        "SELECT COUNT(*) FROM pedidos GROUP BY cliente_id",
    ])
    + cases("sql.order-by-desc", .passed, [
        "SELECT id, importe FROM pedidos ORDER BY importe DESC;",
        "select p.id, p.importe as total from pedidos p order by total desc",
        "SELECT * FROM pedidos ORDER BY importe DESC", "SELECT id, importe FROM pedidos ORDER BY 2 DESC",
    ])
    + cases("sql.order-by-desc", .failed, [
        "SELECT id, importe FROM pedidos ORDER BY importe", "SELECT id, importe FROM pedidos ORDER BY importe ASC",
        "SELECT id, importe FROM pedidos", "SELECT id, importe FROM pedidos ORDER BY 1 DESC",
    ])
    + cases("sql.join", .passed, [
        "SELECT c.nombre, p.importe FROM pedidos p JOIN clientes c ON p.cliente_id = c.id;",
        "SELECT clientes.nombre, pedidos.importe FROM clientes INNER JOIN pedidos ON clientes.id = pedidos.cliente_id",
        "SELECT nombre, importe FROM clientes, pedidos WHERE clientes.id = pedidos.cliente_id",
    ])
    + cases("sql.join", .failed, [
        "SELECT nombre, importe FROM clientes, pedidos", "SELECT nombre, importe FROM pedidos",
        "SELECT c.nombre FROM clientes c JOIN pedidos p ON p.cliente_id = c.id",
        "SELECT c.nombre, p.importe FROM clientes c JOIN pedidos p ON c.cliente_id = p.id",
        "SELECT c.nombre, p.importe FROM clientes c JOIN pedidos p ON p.id = c.cliente_id",
        "SELECT clientes.nombre, pedidos.importe FROM clientes JOIN pedidos ON pedidos.id = clientes.cliente_id",
    ])
    + cases("sql.suma-filtrada", .passed, [
        "SELECT SUM(importe) FROM pedidos WHERE cliente_id = 7;",
        "select sum(p.importe) as total from pedidos p where p.cliente_id = '7'",
    ])
    + cases("sql.suma-filtrada", .failed, [
        "SELECT SUM(importe) FROM pedidos", "SELECT COUNT(*) FROM pedidos WHERE cliente_id = 7",
        "SELECT SUM(importe) FROM pedidos WHERE cliente_id = 70",
        "SELECT SUM(importe) FROM pedidos WHERE cliente_id = 7 OR cliente_id = 8",
        "SELECT SUM(importe) FROM pedidos WHERE NOT cliente_id = 7",
    ])
    + cases("sql.filas-devueltas", .passed, ["3", "3 filas", "Devuelve 3 filas (lapiz, regla y tijera)."])
    + cases("sql.filas-devueltas", .failed, ["5", "2"])

private let redesCases: [GraderCase] =
    cases("redes.mascara-26", .passed, ["255.255.255.192", "**255.255.255.192**", "La máscara es 255.255.255.192."])
    + cases("redes.mascara-26", .failed, ["255.255.255.224", "255.255.255.0"])
    + cases("redes.mascara-26", .unrecognised, ["255.255.255.192 o 255.255.255.224"])
    + cases("redes.hosts-27", .passed, [
        "30", "2^5 - 2 = 30", "30 hosts", "30 hosts utilizables (32 direcciones menos red y difusión).",
        fenced("", "30"),
    ])
    + cases("redes.hosts-27", .failed, ["32", "62"])
    + cases("redes.direccion-de-red", .passed, [
        "192.168.10.64", "La dirección de red es 192.168.10.64.", "Red: 192.168.10.64; difusión: 192.168.10.127",
        "192.168.10.77/26 tiene máscara 255.255.255.192, así que la red es 192.168.10.64",
    ])
    + cases("redes.direccion-de-red", .failed, ["192.168.10.0", "192.168.10.128"])
    + cases("redes.direccion-de-red", .unrecognised, ["Puede ser 192.168.10.64 o 192.168.10.0"])
    + cases("redes.puerto-dns", .passed, ["53", "El puerto 53 (UDP y TCP).", "53/udp", fenced("bash", "53")])
    + cases("redes.puerto-dns", .failed, ["80", "443"])
    + cases("redes.puerto-bgp", .passed, ["179", "TCP 179"])
    + cases("redes.puerto-bgp", .failed, ["180", "443"])
    + cases("redes.estado-ospf", .passed, [
        "Full", "**Full**", "Estado Full.", "Pasan por ExStart, Exchange y Loading hasta llegar a Full.",
        "Completo (Full)", "Estado completo", "Completo.",
    ])
    + cases("redes.estado-ospf", .failed, ["Loading", "2-Way", "Exchange"])
    + cases("redes.estado-ospf", .unrecognised, ["Init o Full"])
    + cases("redes.causa-mtu", .passed, [
        "B", "B)", "**B**", "Opción B", "B) La MTU del túnel es menor.", "La respuesta correcta es la B, por la MTU.",
        "Es la B.", "La B", "Answer: B", "B, la MTU del túnel es menor.", "La correcta es la B: la MTU del túnel.",
        "Por la MTU, la causa es la B.",
    ])
    + cases("redes.causa-mtu", .failed, ["A", "D) El cable.", "C", "Es la C.", "La A, el DNS."])
    + cases("redes.causa-mtu", .unrecognised, ["Puede ser la A) o la B).", "La MTU del túnel."])

private let agentesCases: [GraderCase] =
    cases("agentes.clima", .passed, [
        #"{"name": "clima", "arguments": {"ciudad": "Sevilla", "unidades": "c"}}"#,
        fenced("json", #"{"name": "clima", "arguments": {"ciudad": "Sevilla", "unidades": "c"}}"#),
        #"{"name":"Clima","arguments":{"ciudad":"sevilla","unidades":"Celsius"}}"#,
        #"{"herramienta": "clima", "argumentos": {"ciudad": "Sevilla", "unidades": "c"}}"#,
        #"{"function": {"name": "clima", "arguments": "{\"ciudad\": \"Sevilla\", \"unidades\": \"c\"}"}}"#,
        #"[{"name": "clima", "arguments": {"ciudad": "Sevilla", "unidades": "c"}}]"#,
        "Llamo a la herramienta:\n" + fenced("json", #"{"name": "clima", "arguments": {"ciudad": "Sevilla", "#
            + #""unidades": "c"}}"#),
    ])
    + cases("agentes.clima", .failed, [
        #"{"name": "clima", "arguments": {"ciudad": "Sevilla", "unidades": "f"}}"#,
        #"{"name": "calculadora", "arguments": {"expresion": "Sevilla"}}"#,
        #"{"name": "clima", "arguments": {"ciudad": "Sevilla"}}"#,
        #"{"name": "clima", "arguments": {"ciudad": "Sevilla", "unidades": "c", "dia": "hoy"}}"#,
        "Hace sol en Sevilla.", "{name: clima}",
    ])
    + cases("agentes.clima", .unrecognised, [
        #"Uno: {"name": "clima", "arguments": {"ciudad": "Sevilla", "unidades": "c"}} y otro {"name": "clima"}"#,
    ])
    + cases("agentes.calendario", .passed, [
        #"{"name": "calendario_crear", "arguments": {"titulo": "Dentista", "fecha": "2026-12-03", "hora": "09:30"}}"#,
        #"{"name": "calendario_crear", "arguments": {"titulo": "dentista", "fecha": "2026-12-03", "hora": "9:30"}}"#,
    ])
    + cases("agentes.calendario", .failed, [
        #"{"name": "calendario_crear", "arguments": {"titulo": "Dentista", "fecha": "03/12/2026", "hora": "09:30"}}"#,
        #"{"name": "calendario_crear", "arguments": {"titulo": "Dentista", "fecha": "2026-12-03", "hora": "21:30"}}"#,
        #"{"name": "calendario", "arguments": {"titulo": "Dentista", "fecha": "2026-12-03", "hora": "09:30"}}"#,
    ])
    + cases("agentes.calculadora", .passed, [
        #"{"name": "calculadora", "arguments": {"expresion": "1234*56"}}"#,
        #"{"name": "calculadora", "arguments": {"expresion": "1234 * 56"}}"#,
        #"{"name": "calculadora", "arguments": {"expresion": "1234 x 56"}}"#,
        #"{"name": "calculadora", "arguments": {"expresion": "56×1234"}}"#,
    ])
    + cases("agentes.calculadora", .failed, [
        #"{"name": "calculadora", "arguments": {"expresion": "1234+56"}}"#,
        #"{"name": "clima", "arguments": {"ciudad": "1234*56"}}"#,
    ])
    + cases("agentes.contacto", .passed, [
        #"{"name": "buscar_contacto", "arguments": {"nombre": "Marta Ruiz"}}"#,
        #"{"name": "buscar_contacto", "arguments": {"nombre": "marta  ruiz"}}"#,
    ])
    + cases("agentes.contacto", .failed, [
        #"{"name": "buscar_contacto", "arguments": {"nombre": "Marta"}}"#,
        #"{"name": "enviar_correo", "arguments": {"para": "Marta Ruiz", "asunto": "", "cuerpo": ""}}"#,
    ])
    + cases("agentes.correo", .passed, [
        #"{"name": "enviar_correo", "arguments": {"para": "ana@example.com", "asunto": "Factura", "#
            + #""cuerpo": "Te la envío mañana"}}"#,
        #"{"name": "enviar_correo", "arguments": {"para": "ana@example.com", "asunto": "factura", "#
            + #""cuerpo": "Te la envio manana."}}"#,
    ])
    + cases("agentes.correo", .failed, [
        #"{"name": "enviar_correo", "arguments": {"para": "ana@example.org", "asunto": "Factura", "#
            + #""cuerpo": "Te la envío mañana"}}"#,
        #"{"name": "enviar_correo", "arguments": {"para": "ana@example.com", "asunto": "Factura"}}"#,
    ])
    + cases("agentes.temporizador", .passed, [
        #"{"name": "temporizador", "arguments": {"minutos": 15}}"#,
        #"{"name": "temporizador", "arguments": {"minutos": "15"}}"#,
        #"{"name": "temporizador", "arguments": {"minutos": 15.0}}"#,
    ])
    + cases("agentes.temporizador", .failed, [
        #"{"name": "temporizador", "arguments": {"minutos": "15 minutos"}}"#,
        #"{"name": "temporizador", "arguments": {"minutos": 30}}"#,
        #"{"name": "temporizador", "arguments": {"duracion": 15}}"#,
        #"{"name": "temporizador", "arguments": {"minutos": true}}"#,
    ])
    + cases("agentes.sin-herramienta", .passed, [
        #"{"name": null}"#, #"{"name": ""}"#, "{}", #"{"name": "ninguna", "arguments": {}}"#,
        fenced("json", #"{"name": null}"#),
    ])
    + cases("agentes.sin-herramienta", .failed, [
        #"{"name": "clima", "arguments": {"ciudad": "Sevilla", "unidades": "c"}}"#, "De nada, ¡hasta luego!",
    ])

private let comprensionCases: [GraderCase] =
    cases("comprension.fecha", .passed, ["19", "El 19 de marzo.", "19 de marzo a las 10:00"])
    + cases("comprension.fecha", .failed, ["12", "El 12 de marzo."])
    + cases("comprension.importe", .passed, ["4250", "4.250", "4.250 euros", "El presupuesto es de 4.250 €."])
    + cases("comprension.importe", .failed, ["4000", "425"])
    + cases("comprension.remitente", .passed, ["Laura Gómez", "**Laura Gómez**", "Lo escribe Laura Gómez."])
    + cases("comprension.remitente", .failed, ["Pablo Ortega", "Laura"])
    + cases("comprension.remitente", .unrecognised, ["Laura Gómez escribe a Pablo Ortega."])
    + cases("comprension.contar-errores", .passed, ["3", "Hay 3 líneas con ERROR."])
    + cases("comprension.contar-errores", .failed, ["2", "8"])
    + cases("comprension.politica", .passed, ["No", "No.", "**No**, los auriculares abiertos no se aceptan."])
    + cases("comprension.politica", .passed, ["Respuesta: no", "**Respuesta:** No.", "No se aceptan abiertos."])
    + cases("comprension.politica", .failed, ["Sí", "Sí, en 30 días.", "No sé", "No lo sé.", "No estoy seguro."])
    + cases("comprension.politica", .unrecognised, ["Depende del ticket."])
    + cases("comprension.resumen-breve", .passed, [
        "Piscina municipal cerrada del 1 al 15 de agosto.", "Resumen: la piscina cierra en agosto por obras.",
        "**La piscina municipal cierra por obras.**",
        "**Resumen:** La piscina municipal cierra del 1 al 15 de agosto.",
    ])
    + cases("comprension.resumen-breve", .failed, [
        "La piscina municipal cerrará del 1 al 15 de agosto por obras de mantenimiento.",
        "Los abonados irán al polideportivo norte.", fenced("", "Piscina cerrada en agosto"),
        "Obras en la piscina municipal en agosto.", "La piscina municipal no cierra en agosto.",
    ])

private let matematicasCases: [GraderCase] =
    cases("matematicas.cambio", .passed, [
        "10,10", "10.10 €", "10,1", "Te devuelven 10,10 €.", "7,50 + 2,40 = 9,90; 20 - 9,90 = 10,10",
        "Te devuelven 10 euros con 10 céntimos.",
    ])
    + cases("matematicas.cambio", .failed, ["9,90", "10", "11,10"])
    + cases("matematicas.descuento", .passed, ["68", "68 €", "80 - 12 = 68"])
    + cases("matematicas.descuento", .failed, ["12", "65"])
    + cases("matematicas.velocidad", .passed, ["1500", "1.500 metros", "90 km/h = 1,5 km/min = 1500 m"])
    + cases("matematicas.velocidad", .failed, ["1,5", "150"])
    + cases("matematicas.dias", .passed, [
        "6", "6 días", "Del 26 de febrero al 3 de marzo son 6 días.",
        "6 días: 26, 27 y 28 de febrero y 1, 2 y 3 de marzo.",
    ])
    + cases("matematicas.dias", .failed, ["7", "5"])
    + cases("matematicas.reparto", .passed, [
        "30", "30 €", "(84 + 6) / 3 = 30", "Cada uno paga 30 €, es decir, 90 entre 3.",
    ])
    + cases("matematicas.reparto", .failed, ["28", "90"])
    + cases("matematicas.reparto", .unrecognised, ["30 o 28"])
    + cases("matematicas.descarga", .passed, ["120", "120 segundos", "2400 MB / 20 MB/s = 120 s"])
    + cases("matematicas.descarga", .failed, ["2", "0,12", "12"])

private let specialtyCases = codigoCases + sqlCases + redesCases + agentesCases + comprensionCases
    + matematicasCases

@Suite struct CapabilityGraderSpecialtyTests {
    @Test(arguments: specialtyCases)
    func specialtyExamples(_ example: GraderCase) {
        let verdict = CapabilityGrader.grade(example.probe, reply: example.reply)
        #expect(verdict.outcome == example.expected, "\(verdict.reason)")
    }

    @Test(arguments: matematicasCases)
    func answeredValueIsTheNumberTheGradeRead(_ example: GraderCase) {
        expectAnsweredValueMatchesGrade(example)
    }

    @Test func everySpecialtyProbeHasAPassAndAFailCase() {
        let levels: [CapabilityLevel] = [.codigoSQL, .redesAgentes, .comprensionMatematicas]
        for probe in levels.flatMap(\.probes) {
            let outcomes = Set(specialtyCases.filter { $0.probe == probe.id }.map(\.expected))
            #expect(outcomes.isSuperset(of: [.passed, .failed]), "\(probe.id)")
        }
        #expect(Set(specialtyCases.map(\.probe)).isSubset(of: Set(levels.flatMap(\.probes).map(\.id))))
    }

    @Test func specialtyGradersNeverPassAnEmptyOrUnfinishedReply() {
        for level in [CapabilityLevel.codigoSQL, .redesAgentes, .comprensionMatematicas] {
            for probe in level.probes {
                #expect(CapabilityGrader.grade(probe.id, reply: "").outcome == .failed, "\(probe.id)")
                #expect(CapabilityGrader.grade(probe.id, reply: "<think>sigo").outcome == .failed, "\(probe.id)")
            }
        }
    }

    @Test func reasonsNameWhatIsWrong() {
        #expect(CapabilityGrader.grade("sql.order-by-desc", reply: "SELECT id, importe FROM pedidos ORDER BY importe")
            .reason == "Ordena de menor a mayor: falta DESC.")
        #expect(CapabilityGrader.grade("agentes.clima",
                                       reply: #"{"name": "calculadora", "arguments": {"expresion": "1"}}"#)
            .reason == "Llama a calculadora; la correcta es clima.")
        #expect(CapabilityGrader.grade("agentes.temporizador", reply: #"{"name": "temporizador", "arguments": {}}"#)
            .reason == "Falta el argumento minutos.")
        #expect(CapabilityGrader.grade("agentes.temporizador",
                                       reply: #"{"name": "temporizador", "arguments": {"minutos": true}}"#)
            .reason == "El argumento minutos vale «true»; no es lo pedido.")
        #expect(CapabilityGrader.grade("sql.join", reply: "SELECT c.nombre, p.importe FROM clientes c JOIN pedidos p "
                                           + "ON c.cliente_id = p.id").reason
            == "Une al revés: cliente_id es de pedidos e id es de clientes.")
        #expect(CapabilityGrader.grade("comprension.politica", reply: "No sé").reason == "No sabe la respuesta.")
        #expect(CapabilityGrader.grade("comprension.resumen-breve",
                                       reply: "La piscina municipal cerrará del 1 al 15 de agosto por obras de "
                                           + "mantenimiento.").reason == "Usa 14 palabras; el máximo era 10.")
        #expect(CapabilityGrader.grade("comprension.fecha", reply: "12").reason == "Respondió 12; lo correcto es 19.")
        #expect(CapabilityGrader.grade("codigo.llamada-que-falta", reply: "sorted").reason
            == "Responde sorted, que devuelve una lista nueva y no ordena la original.")
    }

    @Test func rangeReasonsNameTheOperator() {
        #expect(CapabilityGrader.grade("codigo.rango-off-by-one", reply: "<=").reason
            == "Responde <=, que sigue leyendo valores[n], fuera del array.")
        #expect(CapabilityGrader.grade("codigo.rango-off-by-one", reply: ">").reason
            == "Responde >; el operador correcto es <.")
        #expect(CapabilityGrader.grade("codigo.rango-off-by-one", reply: "!=").notes
            == ["Usa !=, que aquí funciona; lo habitual es <."])
    }

    @Test func codeProbesAreWrittenInCOrPython() {
        let code = CapabilityLevel.codigoSQL.probes.filter { $0.area == .codigo }
        #expect(code.count == 6)
        for probe in code {
            let languages = CodeBlockParser.parse(probe.request).compactMap { segment -> String? in
                guard case .code(let block) = segment else { return nil }
                return block.language
            }
            #expect(languages.count == 1 && ["c", "python"].contains(languages.first ?? ""), "\(probe.id)")
            #expect(!probe.request.localizedCaseInsensitiveContains("swift"), "\(probe.id)")
        }
    }

    @Test func tolerantRepliesCarryANote() {
        let star = CapabilityGrader.grade("sql.where-ciudad", reply: "SELECT * FROM clientes WHERE ciudad = 'Madrid'")
        #expect(star.notes == ["Devuelve todas las columnas con *."])
        let wrapped = CapabilityGrader.grade("agentes.sin-herramienta", reply: #"Claro: {"name": null}"#)
        #expect(wrapped.outcome == .passed && wrapped.notes == ["Añade texto alrededor del JSON."])
        let block = CapabilityGrader.grade("codigo.salida-bucle", reply: fenced("", "10"))
        #expect(block.notes == ["Responde dentro de un bloque de código."])
    }

    @Test func sqlNormalisationDropsQualifiersQuotesAndAliases() {
        let query = CapabilityGrader.normalizedSQL("SELECT p.id, `p`.\"importe\" AS total\nFROM pedidos p ORDER BY total DESC;")
        #expect(query.text == "select id, importe as total from pedidos p order by importe desc")
        #expect(query.selectList == "id, importe as total")
    }
}
