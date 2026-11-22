import Foundation

/// The closed set of JSON values the self-hosted push protocol emits or reads. Integers and doubles are
/// distinct cases so a count column is always written as an integer literal.
public indirect enum PushJSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([PushJSONValue])
    case object([String: PushJSONValue])

    var stringValue: String? { if case .string(let s) = self { return s } else { return nil } }
    var objectValue: [String: PushJSONValue]? { if case .object(let o) = self { return o } else { return nil } }
}

/// Raised for anything the protocol layer refuses to encode or accept. The message is diagnostic only
/// and never contains response bytes; callers map it to a safe category before display.
public struct PushProtocolError: Error, Equatable, CustomStringConvertible {
    public let description: String
    init(_ description: String) { self.description = description }
}

/// Canonical JSON: objects with members sorted by key (UTF-16 code unit order, which equals byte order
/// for the ASCII member names the protocol uses), no insignificant whitespace, integers as integer
/// literals and finite doubles in Swift's shortest round-trip form. Non-finite doubles cannot be
/// represented and are rejected here; the database projection maps them to `null` before this point.
enum PushCanonicalJSON {
    static func encode(_ value: PushJSONValue) throws -> String {
        var out = ""
        try append(value, to: &out)
        return out
    }

    private static func append(_ value: PushJSONValue, to out: inout String) throws {
        switch value {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .int(let i): out += String(i)
        case .double(let d):
            guard d.isFinite else { throw PushProtocolError("non-finite number is not valid JSON") }
            out += "\(d)"
        case .string(let s): appendQuoted(s, to: &out)
        case .array(let items):
            out += "["
            for (index, item) in items.enumerated() {
                if index > 0 { out += "," }
                try append(item, to: &out)
            }
            out += "]"
        case .object(let members):
            out += "{"
            for (index, key) in members.keys.sorted().enumerated() {
                if index > 0 { out += "," }
                appendQuoted(key, to: &out)
                out += ":"
                try append(members[key]!, to: &out)
            }
            out += "}"
        }
    }

    static func appendQuoted(_ value: String, to out: inout String) {
        out += "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    let hex = String(scalar.value, radix: 16)
                    out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
    }
}

/// Strict, bounded JSON reader for the two documents NOOP accepts from a receiver (capabilities and
/// acknowledgements). Duplicate object members are rejected rather than resolved.
struct PushJSONParser {
    private let bytes: [UInt8]
    private var index = 0
    private var depth = 0

    static func parse(_ data: Data) throws -> PushJSONValue {
        var parser = PushJSONParser(bytes: Array(data))
        parser.skipWhitespace()
        let value = try parser.parseValue()
        parser.skipWhitespace()
        guard parser.index == parser.bytes.count else { throw PushProtocolError("trailing JSON content") }
        return value
    }

    private init(bytes: [UInt8]) { self.bytes = bytes }

    private mutating func skipWhitespace() {
        while index < bytes.count, [0x20, 0x09, 0x0a, 0x0d].contains(bytes[index]) { index += 1 }
    }

    private mutating func parseValue() throws -> PushJSONValue {
        guard index < bytes.count else { throw PushProtocolError("unexpected end of JSON") }
        switch bytes[index] {
        case UInt8(ascii: "{"): return try parseObject()
        case UInt8(ascii: "["): return try parseArray()
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"): try expectLiteral("true"); return .bool(true)
        case UInt8(ascii: "f"): try expectLiteral("false"); return .bool(false)
        case UInt8(ascii: "n"): try expectLiteral("null"); return .null
        default: return try parseNumber()
        }
    }

    private mutating func expectLiteral(_ literal: String) throws {
        let lit = Array(literal.utf8)
        guard index + lit.count <= bytes.count, Array(bytes[index..<index + lit.count]) == lit else {
            throw PushProtocolError("invalid JSON literal")
        }
        index += lit.count
    }

    private mutating func enter() throws {
        depth += 1
        if depth > 16 { throw PushProtocolError("JSON nesting too deep") }
    }

    private mutating func parseObject() throws -> PushJSONValue {
        try enter(); defer { depth -= 1 }
        index += 1
        var members: [String: PushJSONValue] = [:]
        skipWhitespace()
        if index < bytes.count, bytes[index] == UInt8(ascii: "}") { index += 1; return .object(members) }
        while true {
            skipWhitespace()
            guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") else { throw PushProtocolError("expected member name") }
            let key = try parseString()
            skipWhitespace()
            guard index < bytes.count, bytes[index] == UInt8(ascii: ":") else { throw PushProtocolError("expected ':'") }
            index += 1
            skipWhitespace()
            let value = try parseValue()
            guard members[key] == nil else { throw PushProtocolError("duplicate JSON member") }
            members[key] = value
            skipWhitespace()
            guard index < bytes.count else { throw PushProtocolError("unterminated object") }
            if bytes[index] == UInt8(ascii: ",") { index += 1; continue }
            if bytes[index] == UInt8(ascii: "}") { index += 1; return .object(members) }
            throw PushProtocolError("expected ',' or '}'")
        }
    }

    private mutating func parseArray() throws -> PushJSONValue {
        try enter(); defer { depth -= 1 }
        index += 1
        var items: [PushJSONValue] = []
        skipWhitespace()
        if index < bytes.count, bytes[index] == UInt8(ascii: "]") { index += 1; return .array(items) }
        while true {
            skipWhitespace()
            items.append(try parseValue())
            skipWhitespace()
            guard index < bytes.count else { throw PushProtocolError("unterminated array") }
            if bytes[index] == UInt8(ascii: ",") { index += 1; continue }
            if bytes[index] == UInt8(ascii: "]") { index += 1; return .array(items) }
            throw PushProtocolError("expected ',' or ']'")
        }
    }

    private mutating func parseString() throws -> String {
        index += 1
        var scalars = String.UnicodeScalarView()
        var raw: [UInt8] = []
        func flushRaw() throws {
            guard !raw.isEmpty else { return }
            guard let s = String(bytes: raw, encoding: .utf8) else { throw PushProtocolError("invalid UTF-8") }
            scalars.append(contentsOf: s.unicodeScalars)
            raw.removeAll()
        }
        while index < bytes.count {
            let byte = bytes[index]
            if byte == UInt8(ascii: "\"") {
                index += 1
                try flushRaw()
                return String(scalars)
            }
            if byte < 0x20 { throw PushProtocolError("control character in string") }
            if byte == UInt8(ascii: "\\") {
                try flushRaw()
                index += 1
                guard index < bytes.count else { break }
                let escape = bytes[index]
                index += 1
                switch escape {
                case UInt8(ascii: "\""): scalars.append("\"")
                case UInt8(ascii: "\\"): scalars.append("\\")
                case UInt8(ascii: "/"): scalars.append("/")
                case UInt8(ascii: "b"): scalars.append("\u{08}")
                case UInt8(ascii: "f"): scalars.append("\u{0C}")
                case UInt8(ascii: "n"): scalars.append("\n")
                case UInt8(ascii: "r"): scalars.append("\r")
                case UInt8(ascii: "t"): scalars.append("\t")
                case UInt8(ascii: "u"):
                    var code = try parseHex4()
                    if (0xD800...0xDBFF).contains(code) {
                        guard index + 1 < bytes.count, bytes[index] == UInt8(ascii: "\\"), bytes[index + 1] == UInt8(ascii: "u") else {
                            throw PushProtocolError("unpaired surrogate")
                        }
                        index += 2
                        let low = try parseHex4()
                        guard (0xDC00...0xDFFF).contains(low) else { throw PushProtocolError("unpaired surrogate") }
                        code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                    }
                    guard let scalar = Unicode.Scalar(code) else { throw PushProtocolError("invalid escape") }
                    scalars.append(scalar)
                default: throw PushProtocolError("invalid escape")
                }
                continue
            }
            raw.append(byte)
            index += 1
        }
        throw PushProtocolError("unterminated string")
    }

    private mutating func parseHex4() throws -> UInt32 {
        guard index + 4 <= bytes.count,
              let value = UInt32(String(decoding: bytes[index..<index + 4], as: UTF8.self), radix: 16) else {
            throw PushProtocolError("invalid unicode escape")
        }
        index += 4
        return value
    }

    private mutating func parseNumber() throws -> PushJSONValue {
        let start = index
        if index < bytes.count, bytes[index] == UInt8(ascii: "-") { index += 1 }
        let intStart = index
        while index < bytes.count, (0x30...0x39).contains(bytes[index]) { index += 1 }
        guard index > intStart else { throw PushProtocolError("invalid JSON value") }
        if index - intStart > 1, bytes[intStart] == 0x30 { throw PushProtocolError("leading zero") }
        var isInteger = true
        if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
            isInteger = false
            index += 1
            let fracStart = index
            while index < bytes.count, (0x30...0x39).contains(bytes[index]) { index += 1 }
            guard index > fracStart else { throw PushProtocolError("invalid fraction") }
        }
        if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
            isInteger = false
            index += 1
            if index < bytes.count, bytes[index] == UInt8(ascii: "+") || bytes[index] == UInt8(ascii: "-") { index += 1 }
            let expStart = index
            while index < bytes.count, (0x30...0x39).contains(bytes[index]) { index += 1 }
            guard index > expStart else { throw PushProtocolError("invalid exponent") }
        }
        let text = String(decoding: bytes[start..<index], as: UTF8.self)
        if isInteger, let i = Int64(text) { return .int(i) }
        guard let d = Double(text), d.isFinite else { throw PushProtocolError("invalid number") }
        return .double(d)
    }
}
