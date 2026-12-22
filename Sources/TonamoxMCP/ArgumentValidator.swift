import Foundation

/// Validates tool arguments against the JSON Schema subset Tonamox's own schemas use: `type`, `properties`,
/// `required`, `additionalProperties: false`, `enum`, `minLength`/`maxLength`, `minimum`/`maximum`, `items`,
/// `maxItems`. Messages name schema keys only, never argument values or client-supplied keys.
enum ArgumentValidator {
    static func validate(_ arguments: [String: JSONValue], against schema: JSONValue) -> String? {
        check(.object(arguments), schema: schema, at: "arguments")
    }

    private static func check(_ value: JSONValue, schema: JSONValue, at path: String) -> String? {
        guard let rules = schema.objectValue else { return nil }
        if let type = rules["type"]?.stringValue, !matches(value, type: type) {
            return "\(path) must be of type \(type)"
        }
        if case .array(let allowed)? = rules["enum"], !allowed.contains(value) {
            return "\(path) is not one of the allowed values"
        }
        switch value {
        case .object(let members): return checkObject(members, rules: rules, at: path)
        case .array(let elements): return checkArray(elements, rules: rules, at: path)
        case .string(let text): return checkString(text, rules: rules, at: path)
        case .int(let number): return checkNumber(Double(number), rules: rules, at: path)
        case .double(let number): return checkNumber(number, rules: rules, at: path)
        default: return nil
        }
    }

    private static func checkObject(_ members: [String: JSONValue], rules: [String: JSONValue],
                                    at path: String) -> String? {
        let properties = rules["properties"]?.objectValue ?? [:]
        if case .array(let required)? = rules["required"],
           let missing = required.compactMap(\.stringValue).first(where: { members[$0] == nil }) {
            return "\(path).\(missing) is required"
        }
        if rules["additionalProperties"] == .bool(false), members.keys.contains(where: { properties[$0] == nil }) {
            return "\(path) has an unknown property"
        }
        for key in members.keys.sorted() {
            guard let propertySchema = properties[key], let member = members[key] else { continue }
            if let problem = check(member, schema: propertySchema, at: "\(path).\(key)") { return problem }
        }
        return nil
    }

    private static func checkArray(_ elements: [JSONValue], rules: [String: JSONValue], at path: String) -> String? {
        if case .int(let limit)? = rules["maxItems"], elements.count > limit {
            return "\(path) has more than \(limit) items"
        }
        guard let itemSchema = rules["items"] else { return nil }
        for (index, element) in elements.enumerated() {
            if let problem = check(element, schema: itemSchema, at: "\(path)[\(index)]") { return problem }
        }
        return nil
    }

    private static func checkString(_ text: String, rules: [String: JSONValue], at path: String) -> String? {
        if case .int(let limit)? = rules["maxLength"], text.count > limit {
            return "\(path) is longer than \(limit) characters"
        }
        if case .int(let limit)? = rules["minLength"], text.count < limit {
            return "\(path) is shorter than \(limit) characters"
        }
        return nil
    }

    private static func checkNumber(_ number: Double, rules: [String: JSONValue], at path: String) -> String? {
        if let limit = numeric(rules["minimum"]), number < limit { return "\(path) is below \(format(limit))" }
        if let limit = numeric(rules["maximum"]), number > limit { return "\(path) is above \(format(limit))" }
        return nil
    }

    private static func matches(_ value: JSONValue, type: String) -> Bool {
        switch (type, value) {
        case ("object", .object), ("array", .array), ("string", .string), ("boolean", .bool), ("null", .null),
             ("integer", .int), ("number", .int), ("number", .double):
            return true
        case ("integer", .double(let number)):
            return number.rounded() == number
        default:
            return false
        }
    }

    private static func numeric(_ value: JSONValue?) -> Double? {
        switch value {
        case .int(let number)?: return Double(number)
        case .double(let number)?: return number
        default: return nil
        }
    }

    private static func format(_ number: Double) -> String {
        number.rounded() == number ? String(Int64(number)) : String(number)
    }
}
