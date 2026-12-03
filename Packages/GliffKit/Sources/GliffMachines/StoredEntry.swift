import Foundation

/// A later version's stored list says its version; version 1 is a bare list and says none.
struct StoredVersion: Decodable {
    var version: Int
}

/// A stored list's entry: a machine; an object this build can't read as one, its JSON value
/// stored again; or anything else, which no version stores as a machine and is dropped.
enum StoredEntry: Codable {
    case machine(Machine)
    case unread(JSONValue)
    case dropped

    init(from decoder: any Decoder) throws {
        if let machine = try? Machine(from: decoder) {
            self = .machine(machine)
        } else if let value = try? JSONValue(from: decoder), case .object = value {
            self = .unread(value)
        } else {
            self = .dropped
        }
    }

    func encode(to encoder: any Encoder) throws {
        switch self {
        case .machine(let machine): try machine.encode(to: encoder)
        case .unread(let value): try value.encode(to: encoder)
        // The list never stores a dropped entry.
        case .dropped: try JSONValue.null.encode(to: encoder)
        }
    }
}

/// Any JSON value. An integer that fits 64 bits is kept as one; any other number as a double.
enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}
