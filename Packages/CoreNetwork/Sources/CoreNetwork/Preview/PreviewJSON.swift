#if DEBUG
import Foundation

/// A small JSON value, so preview data reads like the server's own answers.
enum PreviewJSON: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([PreviewJSON])
    case object([String: PreviewJSON])

    subscript(key: String) -> PreviewJSON {
        get {
            guard case let .object(fields) = self else { return .null }
            return fields[key] ?? .null
        }
        set {
            guard case var .object(fields) = self else { return }
            fields[key] = newValue
            self = .object(fields)
        }
    }

    /// Whether the field was sent at all, even as `null`.
    func has(_ key: String) -> Bool {
        guard case let .object(fields) = self else { return false }
        return fields[key] != nil
    }

    var text: String? {
        guard case let .string(value) = self else { return nil }
        return value
    }

    var double: Double? {
        guard case let .number(value) = self else { return nil }
        return value
    }

    var items: [PreviewJSON] {
        guard case let .array(values) = self else { return [] }
        return values
    }

    init(_ data: Data) {
        let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        self = Self.wrap(value ?? NSNull())
    }

    var foundation: Any {
        switch self {
        case .null: NSNull()
        case let .bool(value): value
        case let .number(value):
            if value.rounded() == value, abs(value) < 1e15 {
                Int(value)
            } else {
                value
            }
        case let .string(value): value
        case let .array(values): values.map(\.foundation)
        case let .object(fields): fields.mapValues(\.foundation)
        }
    }

    private static func wrap(_ value: Any) -> PreviewJSON {
        switch value {
        case let value as String: .string(value)
        case let value as [Any]: .array(value.map(wrap))
        case let value as [String: Any]: .object(value.mapValues(wrap))
        case let value as NSNumber:
            if String(cString: value.objCType) == "c" {
                .bool(value.boolValue)
            } else {
                .number(value.doubleValue)
            }
        default: .null
        }
    }
}

extension PreviewJSON: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral {
    init(stringLiteral value: String) {
        self = .string(value)
    }

    init(booleanLiteral value: Bool) {
        self = .bool(value)
    }
}

extension PreviewJSON: ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral, ExpressibleByNilLiteral {
    init(integerLiteral value: Int) {
        self = .number(Double(value))
    }

    init(floatLiteral value: Double) {
        self = .number(value)
    }

    init(nilLiteral: ()) {
        self = .null
    }
}

extension PreviewJSON: ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    init(arrayLiteral elements: PreviewJSON...) {
        self = .array(elements)
    }

    init(dictionaryLiteral elements: (String, PreviewJSON)...) {
        self = .object(Dictionary(elements) { _, last in last })
    }
}
#endif
