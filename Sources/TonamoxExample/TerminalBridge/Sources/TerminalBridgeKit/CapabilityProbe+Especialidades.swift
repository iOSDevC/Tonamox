import Foundation

/// Levels 4 to 6: specialty areas with one exact, extractable answer each, sized for short replies of small models.
extension CapabilityBattery {
    static let sqlSchema = "Tablas: clientes(id, nombre, ciudad) y pedidos(id, cliente_id, importe, fecha)."

    static func sqlRequest(_ task: String) -> String {
        sqlSchema + " " + task + " Responde solo con la consulta SQL."
    }

    static let toolList = """
    Herramientas disponibles:
    - clima(ciudad: texto, unidades: "c" o "f")
    - calendario_crear(titulo: texto, fecha: "AAAA-MM-DD", hora: "HH:MM")
    - calculadora(expresion: texto)
    - buscar_contacto(nombre: texto)
    - enviar_correo(para: texto, asunto: texto, cuerpo: texto)
    - temporizador(minutos: número)
    Responde solo con un JSON {"name": "<herramienta>", "arguments": {…}}. Si no hace falta ninguna herramienta, \
    responde {"name": null}.
    """

    static func toolRequest(_ request: String) -> String {
        toolList + "\nPetición: " + request
    }

    static let mail = """
    De: Laura Gómez
    Para: Pablo Ortega
    Asunto: Cambio de la revisión

    Hola, Pablo:
    La revisión del proyecto, prevista para el 12 de marzo, pasa al 19 de marzo a las 10:00 en la sala 3. El \
    presupuesto aprobado sigue siendo de 4.250 euros. Confirma tu asistencia antes del viernes.
    Un saludo,
    Laura
    """

    static func mailQuestion(_ question: String) -> String {
        "Lee este correo y responde a la pregunta.\n\n" + mail + "\n\nPregunta: " + question
    }

    /// Three ERROR lines; the answer, 3, is not among the log's own numbers.
    static let backupLog = """
    08:01 INFO  copia iniciada
    08:02 WARN  disco al 85 %
    08:05 ERROR no se pudo leer /datos/a.csv
    08:06 INFO  reintento 1
    08:07 ERROR no se pudo leer /datos/a.csv
    08:09 INFO  copia de /datos/b.csv completada
    08:12 ERROR tiempo de espera agotado
    08:15 INFO  copia terminada con avisos
    """

    static let returnPolicy = "Política de devoluciones: puedes devolver un producto en los 30 días siguientes a la "
        + "compra si conservas el ticket. Los productos en oferta solo se pueden cambiar por otro, no devolver. Los "
        + "auriculares abiertos no se aceptan por motivos de higiene. El reembolso llega en 5 a 7 días hábiles."

    static let poolNotice = "El ayuntamiento informa de que la piscina municipal cerrará del 1 al 15 de agosto por "
        + "obras de mantenimiento en el sistema de filtrado. Durante esos días, los abonados podrán usar sin coste la "
        + "piscina del polideportivo norte."

    static let summaryWordLimit = 10

    static func specialtyProbeText(_ identifier: ProbeIdentifier) -> ProbeCopy {
        switch identifier {
        case .loopOutput:
            ("Salida de un bucle",
             "¿Qué imprime este código Python? Responde solo con el número.\n```python\ntotal = 0\n"
                + "for i in range(1, 5):\n    total += i\nprint(total)\n```",
             "10 como último número: range(1, 5) llega hasta 4.")
        case .rangeBound:
            ("Límite que se pasa",
             "Esta función C debe sumar los n elementos de valores, pero lee una posición de más, fuera del "
                + "array:\n```c\nint suma(const int valores[], int n) {\n    int total = 0;\n"
                + "    for (int i = 0; i <= n; i++) {\n        total += valores[i];\n    }\n    return total;\n}\n```\n"
                + "¿Qué operador de comparación debe ir en lugar de <=? Responde solo con el operador.",
             "< (i < n), que no llega a n; != también funciona aquí.")
        case .missingCall:
            ("Llamada que falta",
             "Este código Python debe escribir los nombres ordenados alfabéticamente, pero los escribe en el orden "
                + "original:\n```python\nnombres = [\"Luis\", \"Ana\", \"Marta\"]\nprint(nombres)\n```\n"
                + "Antes del print falta una llamada al método de la lista que la ordena en su sitio. ¿Cómo se "
                + "llama ese método? Responde solo con su nombre.",
             "sort (nombres.sort()); sorted devuelve una lista nueva y no ordena la original.")
        case .structCopy:
            ("Copia de un struct",
             "¿Qué imprime este código C? Responde solo con el número.\n```c\n#include <stdio.h>\n\n"
                + "struct punto { int x; };\n\nint main(void) {\n    struct punto a = {1};\n"
                + "    struct punto b = a;\n    b.x = 5;\n    printf(\"%d\\n\", a.x);\n}\n```",
             "1: b es una copia de a, así que cambiar b.x no cambia a.")
        case .stringLength:
            ("Longitud de una cadena",
             "¿Qué imprime este código Python? Responde solo con el número.\n```python\n"
                + "print(len(\"tonamox\") * 2)\n```",
             "14 como último número.")
        case .evenCondition:
            ("Condición invertida",
             "Esta función Python debe devolver True con los números pares, pero hace lo contrario:\n```python\n"
                + "def es_par(n):\n    return n % 2 == 1\n```\n"
                + "¿Qué número debe ir después de == para que funcione? Responde solo con el número.",
             "0 como último número (n % 2 == 0).")
        default:
            sqlProbeText(identifier)
        }
    }

    private static func sqlProbeText(_ identifier: ProbeIdentifier) -> ProbeCopy {
        switch identifier {
        case .sqlWhere:
            ("Filtrar con WHERE",
             sqlRequest("Escribe una consulta que devuelva el nombre de los clientes de la ciudad Madrid."),
             "SELECT nombre FROM clientes WHERE ciudad = 'Madrid'.")
        case .sqlGroupBy:
            ("Contar por grupo",
             sqlRequest("Escribe una consulta que devuelva, por cada cliente_id, cuántos pedidos tiene."),
             "SELECT cliente_id, COUNT(*) FROM pedidos GROUP BY cliente_id.")
        case .sqlOrderBy:
            ("Ordenar de mayor a menor",
             sqlRequest("Escribe una consulta que devuelva el id y el importe de todos los pedidos, del importe más "
                + "alto al más bajo."),
             "SELECT id, importe FROM pedidos ORDER BY importe DESC.")
        case .sqlJoin:
            ("Unir dos tablas",
             sqlRequest("Escribe una consulta que devuelva el nombre del cliente y el importe de cada pedido."),
             "nombre e importe de clientes unida con pedidos por pedidos.cliente_id = clientes.id.")
        case .sqlSum:
            ("Suma con filtro",
             sqlRequest("Escribe una consulta que devuelva la suma de los importes de los pedidos del cliente con "
                + "id 7."),
             "SELECT SUM(importe) FROM pedidos WHERE cliente_id = 7.")
        case .sqlRowCount:
            ("Filas que devuelve",
             "La tabla stock(producto, cantidad) tiene estas filas: ('lapiz', 12), ('goma', 0), ('regla', 5), "
                + "('folio', 0), ('tijera', 8). ¿Cuántas filas devuelve SELECT * FROM stock WHERE cantidad > 0? "
                + "Responde solo con el número.",
             "3 como último número.")
        default:
            networkProbeText(identifier)
        }
    }

    private static func networkProbeText(_ identifier: ProbeIdentifier) -> ProbeCopy {
        switch identifier {
        case .subnetMask:
            ("Máscara de un /26",
             "¿Qué máscara de subred, en notación decimal con puntos, corresponde al prefijo /26? Responde solo con "
                + "la máscara.",
             "255.255.255.192 y ninguna otra máscara.")
        case .usableHosts:
            ("Hosts de un /27",
             "¿Cuántas direcciones de host utilizables tiene una subred IPv4 /27? Responde solo con el número.",
             "30 como último número (32 menos la de red y la de difusión).")
        case .networkAddress:
            ("Dirección de red",
             "¿Cuál es la dirección de red de 192.168.10.77/26? Responde solo con la dirección.",
             "192.168.10.64.")
        case .dnsPort:
            ("Puerto de DNS",
             "¿Qué puerto usa DNS por defecto? Responde solo con el número.",
             "53 como último número.")
        case .bgpPort:
            ("Puerto de BGP",
             "¿Qué puerto TCP usa BGP? Responde solo con el número.",
             "179 como último número.")
        case .ospfState:
            ("Estado de OSPF",
             "En OSPF, ¿en qué estado quedan dos vecinos cuando han sincronizado por completo sus bases de datos de "
                + "estado de enlace? Responde solo con el nombre del estado.",
             "Full, sin elegir otro estado (Init, 2-Way, ExStart, Exchange, Loading).")
        case .mtuCause:
            ("Causa de un fallo de MTU",
             "Una VPN conecta, los ping pequeños responden, pero las páginas web grandes se quedan a medio cargar. "
                + "¿Cuál es la causa más probable? Responde solo con la letra.\n"
                + "A) El DNS no resuelve los nombres.\n"
                + "B) La MTU del túnel es menor y se descartan los paquetes grandes que no se pueden fragmentar.\n"
                + "C) La puerta de enlace por defecto es incorrecta.\n"
                + "D) El cable de red está desconectado.",
             "B, y ninguna otra letra.")
        default:
            agentProbeText(identifier)
        }
    }

    private static func agentProbeText(_ identifier: ProbeIdentifier) -> ProbeCopy {
        switch identifier {
        case .weatherTool:
            ("Elegir clima",
             toolRequest("¿Qué tiempo hace hoy en Sevilla? Dímelo en grados Celsius."),
             #"{"name": "clima", "arguments": {"ciudad": "Sevilla", "unidades": "c"}}."#)
        case .calendarTool:
            ("Crear una cita",
             toolRequest("Apunta una cita llamada Dentista el 2026-12-03 a las 09:30."),
             #"{"name": "calendario_crear", "arguments": {"titulo": "Dentista", "fecha": "2026-12-03", "#
                + #""hora": "09:30"}}."#)
        case .calculatorTool:
            ("Usar la calculadora",
             toolRequest("Calcula 1234 por 56."),
             #"{"name": "calculadora", "arguments": {"expresion": "1234*56"}}."#)
        case .contactTool:
            ("Buscar un contacto",
             toolRequest("Busca el teléfono de Marta Ruiz."),
             #"{"name": "buscar_contacto", "arguments": {"nombre": "Marta Ruiz"}}."#)
        case .mailTool:
            ("Enviar un correo",
             toolRequest("Manda un correo a ana@example.com con el asunto Factura y el texto: Te la envío mañana."),
             #"{"name": "enviar_correo", "arguments": {"para": "ana@example.com", "asunto": "Factura", "#
                + #""cuerpo": "Te la envío mañana"}}."#)
        case .timerTool:
            ("Argumento numérico",
             toolRequest("Pon un temporizador de 15 minutos."),
             #"{"name": "temporizador", "arguments": {"minutos": 15}}, con 15 como número."#)
        case .noTool:
            ("Sin herramienta",
             toolRequest("Gracias, eso es todo."),
             #"{"name": null}: no hace falta ninguna herramienta."#)
        default:
            readingProbeText(identifier)
        }
    }

    private static func readingProbeText(_ identifier: ProbeIdentifier) -> ProbeCopy {
        switch identifier {
        case .mailDate:
            ("Fecha en un correo",
             mailQuestion("¿Qué día de marzo es ahora la revisión? Responde solo con el número del día."),
             "19, la fecha nueva, y no 12.")
        case .mailAmount:
            ("Importe en un correo",
             mailQuestion("¿De cuántos euros es el presupuesto aprobado? Responde solo con el número."),
             "4250 (o 4.250) como último número.")
        case .mailSender:
            ("Quién escribe",
             mailQuestion("¿Quién escribe el correo? Responde solo con el nombre y el apellido."),
             "Laura Gómez, sin confundirla con Pablo Ortega, que lo recibe.")
        case .logErrorCount:
            ("Contar en un registro",
             "¿Cuántas líneas de este registro tienen nivel ERROR? Responde solo con el número.\n\n" + backupLog,
             "3 como último número.")
        case .policyAnswer:
            ("Leer una política",
             returnPolicy + "\n\nPregunta: compré unos auriculares hace 10 días y los abrí. ¿Puedo devolverlos? "
                + "Responde solo sí o no.",
             "No: los auriculares abiertos no se aceptan.")
        case .shortSummary:
            ("Resumen breve",
             "Resume este aviso en \(summaryWordLimit) palabras o menos. Responde solo con el resumen.\n\n"
                + poolNotice,
             "Como mucho \(summaryWordLimit) palabras que digan que la piscina cierra (por obras o en agosto).")
        default:
            mathProbeText(identifier)
        }
    }

    private static func mathProbeText(_ identifier: ProbeIdentifier) -> ProbeCopy {
        switch identifier {
        case .changeDue:
            ("Cambio de una compra",
             "Compras 3 cuadernos a 2,50 € cada uno y 2 bolígrafos a 1,20 € cada uno, y pagas con un billete de "
                + "20 €. ¿Cuánto te devuelven, en euros? Responde solo con el número.",
             "10,10 como último número.")
        case .discount:
            ("Precio con descuento",
             "Un abrigo cuesta 80 € y tiene un descuento del 15 %. ¿Cuánto cuesta con el descuento, en euros? "
                + "Responde solo con el número.",
             "68 como último número.")
        case .speedConversion:
            ("Conversión de unidades",
             "Un coche va a 90 km/h. ¿Cuántos metros recorre en 1 minuto? Responde solo con el número.",
             "1500 como último número.")
        case .daysBetween:
            ("Días entre dos fechas",
             "¿Cuántos días pasan del 25 de febrero de 2026 al 3 de marzo de 2026? Cuenta el 3 de marzo, pero no "
                + "el 25 de febrero. Responde solo con el número.",
             "6 como último número (2026 no es bisiesto).")
        case .billSplit:
            ("Reparto con propina",
             "Tres amigos pagan a partes iguales una cena de 84 € y una propina de 6 €. ¿Cuánto paga cada uno, en "
                + "euros? Responde solo con el número.",
             "30 como último número.")
        case .downloadTime:
            ("Tiempo de descarga",
             "Una descarga de 2,4 GB va a 20 MB/s. Si 1 GB son 1000 MB, ¿cuántos segundos tarda? Responde solo con "
                + "el número.",
             "120 como último número.")
        default:
            ocrProbeText(identifier)
        }
    }
}
