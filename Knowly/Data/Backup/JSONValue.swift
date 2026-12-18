import Foundation

/// Lossless JSON tree used for backup-v2 payloads. Knowly's AppState has
/// hundreds of fields (Phase 0 doc 01) and gains new ones over time; the
/// native store preserves each entity's JSON verbatim (payload columns)
/// and extracts only the fields it queries on. Unknown fields therefore
/// survive import -> export, which is the backup-v2 contract (spec 9.5).
enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(any value: Any) {
        switch value {
        case is NSNull:
            self = .null
        case let number as NSNumber:
            // JSONSerialization bridges booleans to NSNumber; distinguish
            // them or `true` would re-export as `1`.
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else {
                self = .number(number.doubleValue)
            }
        case let string as String:
            self = .string(string)
        case let array as [Any]:
            self = .array(array.map(JSONValue.init(any:)))
        case let object as [String: Any]:
            self = .object(object.mapValues(JSONValue.init(any:)))
        default:
            self = .null
        }
    }

    var anyValue: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let value): return value
        case .number(let value):
            // Epoch-ms timestamps and counts must stay integers on export.
            if value == value.rounded(), abs(value) < 9_007_199_254_740_992 {
                return NSNumber(value: Int64(value))
            }
            return NSNumber(value: value)
        case .string(let value): return value
        case .array(let values): return values.map(\.anyValue)
        case .object(let values): return values.mapValues(\.anyValue)
        }
    }

    subscript(key: String) -> JSONValue? {
        guard case .object(let object) = self else { return nil }
        return object[key]
    }

    var objectValue: [String: JSONValue]? {
        guard case .object(let object) = self else { return nil }
        return object
    }

    var arrayValue: [JSONValue]? {
        guard case .array(let array) = self else { return nil }
        return array
    }

    var stringValue: String? {
        guard case .string(let string) = self else { return nil }
        return string
    }

    var numberValue: Double? {
        guard case .number(let number) = self else { return nil }
        return number
    }

    var boolValue: Bool? {
        guard case .bool(let bool) = self else { return nil }
        return bool
    }

    mutating func set(_ key: String, _ value: JSONValue?) {
        guard case .object(var object) = self else { return }
        object[key] = value
        self = .object(object)
    }

    /// Deterministic serialization (sorted keys). `pretty` matches the web
    /// download format `JSON.stringify(bundle, null, 2)`.
    func serializedData(pretty: Bool = false) throws -> Data {
        var options: JSONSerialization.WritingOptions = [.sortedKeys]
        if pretty { options.insert(.prettyPrinted) }
        return try JSONSerialization.data(withJSONObject: anyValue, options: options)
    }

    static func parse(_ data: Data) throws -> JSONValue {
        let raw = try JSONSerialization.jsonObject(with: data)
        return JSONValue(any: raw)
    }
}
