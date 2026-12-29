import Foundation

indirect enum Value {
    case string(String), number(String), bool(Bool), null
    case array([Value]), tuple([Value]), dictionary([(Value, Value)])
    case object(String, [Value], [(String, Value)])
    case fields([(String, Value)])

    var containsObject: Bool {
        switch self {
        case .object: return true
        case .fields(let fields): return fields.contains { $0.1.containsObject }
        case .array(let values), .tuple(let values): return values.contains { $0.containsObject }
        case .dictionary(let pairs): return pairs.contains { $0.0.containsObject || $0.1.containsObject }
        default: return false
        }
    }

    var embeddedJSONCount: Int {
        switch self {
        case .string(let s): return Self.embedded(s) == nil ? 0 : 1
        case .array(let a), .tuple(let a): return a.reduce(0) { $0 + $1.embeddedJSONCount }
        case .dictionary(let d): return d.reduce(0) { $0 + $1.1.embeddedJSONCount }
        case .object(_, let a, let fields): return a.reduce(0) { $0 + $1.embeddedJSONCount } + fields.reduce(0) { $0 + $1.1.embeddedJSONCount }
        case .fields(let fields): return fields.reduce(0) { $0 + $1.1.embeddedJSONCount }
        default: return 0
        }
    }

    static func embedded(_ text: String) -> Value? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.first == "{" || s.first == "[" else { return nil }
        return try? Parser(s, json: true).parse()
    }
}

struct ParseFailure: Error, CustomStringConvertible {
    let message: String
    let line: Int
    let column: Int
    var description: String { "\(message) (line \(line), column \(column))" }
}

final class Parser {
    private let chars: [Character]
    private var index = 0
    private var depth = 0
    private let json: Bool
    init(_ input: String, json: Bool) { chars = Array(input.replacingOccurrences(of: "\r\n", with: "\n")); self.json = json }
    private var current: Character? { index < chars.count ? chars[index] : nil }
    private func fail(_ message: String) -> ParseFailure {
        let prefix = chars.prefix(index)
        return ParseFailure(message: message, line: prefix.filter { $0 == "\n" }.count + 1,
                            column: prefix.reversed().prefix { $0 != "\n" }.count + 1)
    }
    @discardableResult private func space() -> Bool {
        let start = index
        while let c = current {
            if json ? [" ", "\n", "\r", "\t"].contains(c) : c.isWhitespace { index += 1 }
            else if !json && c == "\\" && index + 1 < chars.count && chars[index + 1] == "\n" { index += 2 }
            else { break }
        }
        return index > start
    }
    @discardableResult private func take(_ c: Character) -> Bool { space(); if current == c { index += 1; return true }; return false }
    private func require(_ c: Character) throws { guard take(c) else { throw fail("Expected '\(c)'") } }
    func parse() throws -> Value {
        space()
        if !json {
            let start = index
            let isDump = (try? fieldIdentifier()) != nil && take("=")
            index = start
            if isDump { return try fieldDump() }
        }
        let value = try value()
        space()
        guard index == chars.count else { throw fail("Unexpected text after the value") }
        return value
    }
    private func fieldIdentifier() throws -> String {
        let name = try identifier()
        guard !name.contains(".") else { throw fail("Field names must be identifiers") }
        return name
    }
    private func fieldDump() throws -> Value {
        depth += 1
        defer { depth -= 1 }
        var fields: [(String, Value)] = []
        var names = Set<String>()
        while true {
            let name = try fieldIdentifier()
            guard names.insert(name).inserted else { throw fail("Duplicate field '\(name)'") }
            try require("=")
            fields.append((name, try value()))
            let separated = space()
            if current == nil { return .fields(fields) }
            if take(",") {
                space()
                if current == nil { return .fields(fields) }
            } else if !separated { throw fail("Expected whitespace or ',' between fields") }
        }
    }
    private func value() throws -> Value {
        depth += 1
        defer { depth -= 1 }
        guard depth <= 128 else { throw fail("Nesting is too deep (maximum 128 levels)") }
        space()
        guard let c = current else { throw fail("Expected a value") }
        if c == "\"" || (!json && c == "'") { return .string(try string()) }
        if c == "[" { index += 1; return .array(try sequence(end: "]")) }
        if c == "{" {
            index += 1
            var pairs: [(Value, Value)] = []
            if take("}") { return .dictionary(pairs) }
            while true {
                if json && currentAfterSpace() != "\"" { throw fail("JSON object keys must use double quotes") }
                let key = try value()
                if !json && !hashableKey(key) { throw fail("Dictionary keys must be hashable literals") }
                try require(":")
                pairs.append((key, try value()))
                if take("}") { break }
                try require(",")
                if !json && take("}") { break }
            }
            return .dictionary(pairs)
        }
        if !json && c == "(" {
            index += 1
            if take(")") { return .tuple([]) }
            let first = try value()
            if take(")") { return first }
            try require(",")
            if take(")") { return .tuple([first]) }
            return .tuple([first] + (try sequence(end: ")")))
        }
        if c == "-" || c.isNumber || (!json && c == "+") { return .number(try number()) }
        let name = try identifier()
        switch name {
        case "true" where json: return .bool(true)
        case "false" where json: return .bool(false)
        case "null" where json: return .null
        case "True" where !json: return .bool(true)
        case "False" where !json: return .bool(false)
        case "None" where !json: return .null
        default:
            guard !json else { throw fail("Expected a JSON value") }
            guard take("(") else { throw fail("Unknown literal '\(name)'") }
            var args: [Value] = [], fields: [(String, Value)] = []
            if take(")") { return .object(name, args, fields) }
            while true {
                space()
                let start = index
                if let key = try? identifier(), take("=") {
                    guard !fields.contains(where: { $0.0 == key }) else { throw fail("Duplicate keyword '\(key)'") }
                    fields.append((key, try value()))
                } else {
                    index = start
                    guard fields.isEmpty else { throw fail("Positional arguments must come before keyword arguments") }
                    args.append(try value())
                }
                if take(")") { break }
                try require(",")
                if take(")") { break }
            }
            return .object(name, args, fields)
        }
    }
    private func currentAfterSpace() -> Character? { space(); return current }
    private func hashableKey(_ value: Value) -> Bool {
        switch value {
        case .string, .number, .bool, .null: return true
        case .tuple(let a): return a.allSatisfy(hashableKey)
        default: return false
        }
    }
    private func sequence(end: Character) throws -> [Value] {
        var items: [Value] = []
        if take(end) { return items }
        while true {
            items.append(try value())
            if take(end) { return items }
            try require(",")
            if !json && take(end) { return items }
        }
    }
    private func identifier() throws -> String {
        space()
        guard let c = current, c.isLetter || c == "_" else { throw fail("Expected a literal or object name") }
        var name = ""
        while let c = current {
            if c.isLetter || c.isNumber || c == "_" || (!json && c == ".") { name.append(c); index += 1 }
            else if !json && c == "\\" && index + 1 < chars.count && chars[index + 1] == "_" { name.append("_"); index += 2 }
            else { break }
        }
        guard !name.hasSuffix(".") && !name.contains("..") else { throw fail("Invalid object name") }
        return name
    }
    private func number() throws -> String {
        let start = index
        if current == "-" || (!json && current == "+") { index += 1 }
        let integerStart = index
        while let c = current, c.isASCII && c.isNumber { index += 1 }
        guard index > integerStart else { throw fail("Expected digits") }
        if index - integerStart > 1 && chars[integerStart] == "0" { throw fail("Leading zeroes are not supported") }
        if current == "." {
            index += 1
            let fractionStart = index
            while let c = current, c.isASCII && c.isNumber { index += 1 }
            guard index > fractionStart else { throw fail("Expected digits after decimal point") }
        }
        if current == "e" || current == "E" {
            index += 1
            if current == "+" || current == "-" { index += 1 }
            let exponentStart = index
            while let c = current, c.isASCII && c.isNumber { index += 1 }
            guard index > exponentStart else { throw fail("Expected exponent digits") }
        }
        let result = String(chars[start..<index])
        return result.hasPrefix("+") ? String(result.dropFirst()) : result
    }
    private func string() throws -> String {
        guard let quote = current else { throw fail("Expected a string") }
        index += 1
        var result = ""
        while let c = current {
            index += 1
            if c == quote { return result }
            if c == "\\" {
                guard let escape = current else { throw fail("Unfinished escape sequence") }
                index += 1
                switch escape {
                case "\"": result.append("\"")
                case "'" where !json: result.append("'")
                case "\\": result.append("\\")
                case "/" where json: result.append("/")
                case "n": result.append("\n")
                case "r": result.append("\r")
                case "t": result.append("\t")
                case "b": result.append("\u{08}")
                case "f": result.append("\u{0C}")
                case "a" where !json: result.append("\u{07}")
                case "v" where !json: result.append("\u{0B}")
                case "\n" where !json: break
                case let escape where escape == "u" || (!json && (escape == "U" || escape == "x")):
                    let count = escape == "U" ? 8 : escape == "x" ? 2 : 4
                    var code = try hex(count)
                    if code >= 0xD800 && code <= 0xDBFF {
                        guard current == "\\", index + 1 < chars.count, chars[index + 1] == "u" else { throw fail("Missing Unicode low surrogate") }
                        index += 2
                        let low = try hex(4)
                        guard low >= 0xDC00 && low <= 0xDFFF else { throw fail("Invalid Unicode surrogate") }
                        code = 0x10000 + ((code - 0xD800) << 10) + low - 0xDC00
                    }
                    guard let scalar = UnicodeScalar(code) else { throw fail("Invalid Unicode escape") }
                    result.unicodeScalars.append(scalar)
                default:
                    if !json && escape >= "0" && escape <= "7" {
                        var digits = String(escape)
                        for _ in 0..<2 { if let c = current, c >= "0" && c <= "7" { digits.append(c); index += 1 } else { break } }
                        guard let n = UInt32(digits, radix: 8), let scalar = UnicodeScalar(n) else { throw fail("Invalid octal escape") }
                        result.unicodeScalars.append(scalar)
                    } else if !json { result.append("\\"); result.append(escape) }
                    else { throw fail("Invalid JSON escape '\\\(escape)'") }
                }
            } else {
                if json && c.unicodeScalars.contains(where: { $0.value < 32 }) { throw fail("Unescaped control character in string") }
                if !json && (c == "\n" || c == "\r") { throw fail("Unterminated string") }
                result.append(c)
            }
        }
        throw fail("Unterminated string")
    }
    private func hex(_ count: Int) throws -> UInt32 {
        guard index + count <= chars.count else { throw fail("Incomplete Unicode escape") }
        let s = String(chars[index..<(index + count)])
        guard s.allSatisfy({ $0.isASCII && $0.isHexDigit }), let value = UInt32(s, radix: 16) else { throw fail("Invalid hexadecimal escape") }
        index += count
        return value
    }
}

struct ParsedInput {
    let value: Value
    let isJSON: Bool
    var syntaxName: String {
        if case .fields = value { return "Python field=value output" }
        return isJSON ? "JSON" : value.containsObject ? "Python representation" : "Python literal"
    }
    var structureSummary: String { value.structureSummary(json: isJSON) }
    var embeddedSummary: String? {
        var descriptions: [String] = []
        func visit(_ value: Value, path: String) {
            guard descriptions.count < 3 else { return }
            switch value {
            case .string(let s):
                if let embedded = Value.embedded(s) { descriptions.append(path + " → JSON string → " + embedded.structureSummary(json: true)) }
            case .array(let a), .tuple(let a):
                for (index, child) in a.enumerated() { visit(child, path: path + "[\(index)]"); if descriptions.count >= 3 { break } }
            case .dictionary(let pairs):
                for (key, child) in pairs {
                    let keyText = (try? PrettyPrinter(indent: 2, json: false, decodeStrings: false).render(key)) ?? "?"
                    visit(child, path: path + "[" + keyText.replacingOccurrences(of: "\n", with: " ") + "]")
                    if descriptions.count >= 3 { break }
                }
            case .object(_, let args, let fields):
                for (index, child) in args.enumerated() { visit(child, path: path + ".<argument \(index)>") }
                for (name, child) in fields { visit(child, path: path + "." + name); if descriptions.count >= 3 { break } }
            case .fields(let fields):
                for (name, child) in fields { visit(child, path: path + "." + name); if descriptions.count >= 3 { break } }
            default: break
            }
        }
        visit(value, path: "response")
        guard !descriptions.isEmpty else { return nil }
        return descriptions.prefix(2).joined(separator: "  ·  ") + (descriptions.count > 2 ? "  ·  …" : "")
    }
    var label: String {
        if case .fields = value { return "Python field=value output" }
        if isJSON {
            switch value { case .dictionary: return "JSON object"; case .array: return "JSON array"; default: return "JSON value" }
        }
        if value.containsObject { return "Python object representation" }
        switch value { case .dictionary: return "Python dictionary"; case .array: return "Python list"; case .tuple: return "Python tuple"; default: return "Python literal" }
    }
    var detail: String {
        if isJSON { return "Valid JSON · original value types preserved" }
        switch value {
        case .array(let a): return "List · \(a.count) \(a.count == 1 ? "item" : "items")" + (value.containsObject ? " · contains object representations" : "")
        case .dictionary(let d): return "Dictionary · \(d.count) \(d.count == 1 ? "entry" : "entries")"
        case .object(let name, _, _): return name
        case .fields(let fields): return "Field dump · \(fields.count) fields · original model attributes"
        default: return "Python syntax · parsed without executing code"
        }
    }
    static func parse(_ text: String) throws -> ParsedInput {
        guard text.utf8.count <= 1_000_000 else { throw ParseFailure(message: "Input exceeds the 1 MB limit", line: 1, column: 1) }
        var source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if source.hasPrefix("```"), source.hasSuffix("```"), let firstLine = source.firstIndex(of: "\n") {
            source = String(source[source.index(after: firstLine)..<source.index(source.endIndex, offsetBy: -3)]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let value = try? Parser(source, json: true).parse() { return ParsedInput(value: value, isJSON: true) }
        return ParsedInput(value: try Parser(source, json: false).parse(), isJSON: false)
    }
}

extension Value {
    func typeName(json: Bool) -> String {
        switch self {
        case .array: return json ? "Array (list)" : "List"
        case .tuple: return "Tuple"
        case .dictionary: return json ? "Object (dictionary)" : "Dictionary"
        case .object(let name, _, _): return name + " object"
        case .fields: return "Field dump (model attributes)"
        case .string(let s):
            if let embedded = Value.embedded(s) {
                if case .array = embedded { return "String containing a JSON array" }
                return "String containing a JSON object"
            }
            return "String"
        case .number: return "Number"
        case .bool: return "Boolean"
        case .null: return json ? "Null" : "None"
        }
    }
    func structureSummary(json: Bool, depth: Int = 4) -> String {
        let name = typeName(json: json)
        let children: [Value]
        switch self {
        case .array(let a), .tuple(let a): children = a
        default: return name
        }
        if children.isEmpty { return name + " (empty)" }
        guard depth > 0 else { return name + " → …" }
        var shapes: [String] = []
        for child in children {
            let shape = child.structureSummary(json: json, depth: depth - 1)
            if !shapes.contains(shape) { shapes.append(shape) }
            if shapes.count == 4 { break }
        }
        return name + " → " + (shapes.count == 1 ? shapes[0] : "(" + shapes.prefix(3).joined(separator: " | ") + (shapes.count > 3 ? " | …" : "") + ")")
    }
}

struct RenderFailure: Error, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct PrettyPrinter {
    let indent: Int
    let json: Bool
    let decodeStrings: Bool
    func render(_ value: Value, level: Int = 0) throws -> String {
        let pad = String(repeating: " ", count: level * indent)
        let nextPad = pad + String(repeating: " ", count: indent)
        func block(_ open: String, _ close: String, _ rows: [String], singletonComma: Bool = false) -> String {
            if rows.isEmpty { return open + close }
            return open + "\n" + rows.map { nextPad + $0 }.joined(separator: ",\n") + (singletonComma && rows.count == 1 ? "," : "") + "\n" + pad + close
        }
        switch value {
        case .string(let s):
            if decodeStrings, let embedded = Value.embedded(s) { return try PrettyPrinter(indent: indent, json: json, decodeStrings: false).render(embedded, level: level) }
            return quote(s)
        case .number(let n): return n
        case .bool(let b): return json ? (b ? "true" : "false") : (b ? "True" : "False")
        case .null: return json ? "null" : "None"
        case .array(let a): return try block("[", "]", a.map { try render($0, level: level + 1) })
        case .tuple(let a): return try block(json ? "[" : "(", json ? "]" : ")", a.map { try render($0, level: level + 1) }, singletonComma: !json)
        case .dictionary(let d):
            let rows = try d.map { key, value in
                if json { guard case .string = key else { throw RenderFailure(message: "JSON requires string dictionary keys. Use Formatted to preserve this dictionary.") } }
                return try PrettyPrinter(indent: indent, json: json, decodeStrings: false).render(key, level: level + 1) + ": " + render(value, level: level + 1)
            }
            return block("{", "}", rows)
        case .object(let name, let args, let fields):
            if json {
                var pairs: [(Value, Value)] = [(.string("$type"), .string(name))]
                if !args.isEmpty { pairs.append((.string("$args"), .array(args))) }
                pairs.append((.string("$fields"), .dictionary(fields.map { (.string($0.0), $0.1) })))
                return try render(.dictionary(pairs), level: level)
            }
            let rows = try args.map { try render($0, level: level + 1) } + fields.map { try $0.0 + "=" + render($0.1, level: level + 1) }
            return block(name + "(", ")", rows)
        case .fields(let fields):
            if json { return try render(.dictionary(fields.map { (.string($0.0), $0.1) }), level: level) }
            return try fields.map { try $0.0 + "=" + render($0.1, level: level) }.joined(separator: "\n" + pad)
        }
    }
    func quote(_ string: String) -> String {
        var output = "\""
        for scalar in string.unicodeScalars {
            switch scalar.value {
            case 0x22: output += "\\\""
            case 0x5C: output += "\\\\"
            case 0x0A: output += "\\n"
            case 0x0D: output += "\\r"
            case 0x09: output += "\\t"
            case 0..<32, 127: output += String(format: "\\u%04X", scalar.value)
            default: output.unicodeScalars.append(scalar)
            }
        }
        return output + "\""
    }
}

let exampleInput = #"[ResponseFunctionToolCall(arguments='{"order_id":"A102"}', call_id='call_7bdb80c6985446499735d07a89502f94', name='get_order_status', type='function_call', id='fc_01f88dbd95bee5c5006b30b82f29e487d0ab76b6857d2bb6ec', async\_=None, caller=None, namespace=None, status='completed')]"#

let fieldDumpExampleInput = #"""
name='orders' title=None version='' description=None website_url=None icons=None\
meta={'io.modelcontextprotocol/serverInfo': {'name': 'orders', 'version': ''}} ttl_ms=0 cache_scope='private' next_cursor=None tools=[Tool(name='get_order_status', title=None, description='get the current status of the customers order', input_schema={'type': 'object', 'properties': {'order_id': {'type': 'string'}}, 'required': ['order_id']}, execution=None, output_schema={'properties': {'result': {'type': 'string'}}, 'required': ['result'], 'type': 'object'}, icons=None, annotations=None, meta=None)] result_type='complete'
"""#
