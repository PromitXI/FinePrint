import Foundation

enum CodeLanguage: String, CaseIterable, Identifiable {
    case python = "Python", javascript = "JavaScript", jsonPath = "JSONPath", jq = "jq"
    var id: String { rawValue }
    var usesResponseVariable: Bool { self == .python || self == .javascript }
    func responseVariableError(_ name: String) -> String? { RootVariable.validationError(name, language: self) }
}

enum RootVariable {
    static let pythonKeywords = Set(["False", "None", "True", "and", "as", "assert", "async", "await", "break", "class", "continue", "def", "del", "elif", "else", "except", "finally", "for", "from", "global", "if", "import", "in", "is", "lambda", "nonlocal", "not", "or", "pass", "raise", "return", "try", "while", "with", "yield"])
    static let javascriptKeywords = Set(["await", "break", "case", "catch", "class", "const", "continue", "debugger", "default", "delete", "do", "else", "enum", "export", "extends", "false", "finally", "for", "function", "if", "implements", "import", "in", "instanceof", "interface", "let", "new", "null", "package", "private", "protected", "public", "return", "static", "super", "switch", "this", "throw", "true", "try", "typeof", "var", "void", "while", "with", "yield"])

    static func validationError(_ name: String, language: CodeLanguage) -> String? {
        guard language.usesResponseVariable else { return nil }
        guard !name.isEmpty else { return "Enter the variable holding your response." }
        let pattern = language == .javascript ? #"\A[A-Za-z_$][A-Za-z_0-9$]*\z"# : #"\A[A-Za-z_][A-Za-z_0-9]*\z"#
        guard name.range(of: pattern, options: .regularExpression) != nil else {
            return language == .javascript ? "Use a JavaScript variable name: letters, digits, _ or $, starting with a letter, _ or $." : "Use a Python variable name: letters, digits or _, starting with a letter or _."
        }
        let keywords = language == .javascript ? javascriptKeywords : pythonKeywords
        guard !keywords.contains(name) else { return "\"\(name)\" is reserved in \(language.rawValue). Choose another variable name." }
        return nil
    }
}

enum AccessStep {
    case index(Int), key(Value), attribute(String), field(String), decodeJSON, unavailable(String)
}

struct InspectionTarget {
    let range: NSRange
    let path: [AccessStep]
    let type: String
    let preview: String
    var value: Value? = nil
    var valueIsJSON = false

    var displayedValue: String {
        guard let value else { return preview }
        return (try? PrettyPrinter(indent: 2, json: valueIsJSON, decodeStrings: false).render(value)) ?? preview
    }

    var sourcePath: String? { sourcePath(rootName: "response") }

    func sourcePath(rootName: String, language: CodeLanguage = .python) -> String? {
        guard snippetError(language: language, rootName: rootName) == nil else { return nil }
        let code = snippet(language: language, rootName: rootName)
        if language == .jsonPath || language == .jq { return code }
        guard let last = code.components(separatedBy: "\n").last else { return nil }
        let prefix = language == .python ? "value = " : "const \(rootName == "value" ? "extractedValue" : "value") = "
        guard last.hasPrefix(prefix) else { return nil }
        let expression = String(last.dropFirst(prefix.count))
        return language == .javascript ? String(expression.dropLast()) : expression
    }

    func snippet(language: CodeLanguage, rootName: String = "response") -> String {
        do { return try buildSnippet(language: language, rootName: rootName) }
        catch {
            let prefix = language == .javascript ? "// " : language == .jsonPath ? "JSONPath unavailable: " : "# "
            return prefix + error.localizedDescription
        }
    }

    func snippetError(language: CodeLanguage, rootName: String = "response") -> String? {
        do { _ = try buildSnippet(language: language, rootName: rootName); return nil }
        catch { return error.localizedDescription }
    }

    private func buildSnippet(language: CodeLanguage, rootName: String) throws -> String {
        if let error = language.responseVariableError(rootName) { throw RenderFailure(message: error) }
        if language == .jsonPath || language == .jq { return try query(language: language) }
        var expression = rootName
        var needsJSON = false
        var needsBuiltins = false
        let jsonHelper = language == .python ? (rootName == "json" ? "_fineprint_json" : "json") : (rootName == "JSON" ? "globalThis.JSON" : "JSON")
        for step in path {
            switch step {
            case .index(let index): expression += "[\(index)]"
            case .key(let key):
                if language == .javascript {
                    guard case .string = key else { throw RenderFailure(message: "This Python dictionary uses a non-string key. Choose Python to access it.") }
                }
                expression += "[" + (try Self.keyLiteral(key, language: language)) + "]"
            case .attribute(let name), .field(let name):
                if language == .javascript { expression += "[" + Self.quote(name) + "]" }
                else if Self.pythonAttribute(name) { expression += "." + name }
                else {
                    let getter: String
                    if rootName == "getattr" { needsBuiltins = true; getter = "_fineprint_builtins.getattr" } else { getter = "getattr" }
                    expression = getter + "(" + expression + ", " + Self.quote(name) + ")"
                }
            case .decodeJSON:
                needsJSON = true
                expression = jsonHelper + (language == .python ? ".loads(" : ".parse(") + expression + ")"
            case .unavailable(let message): throw RenderFailure(message: message)
            }
        }
        var imports: [String] = []
        if needsJSON && language == .python { imports.append(rootName == "json" ? "import json as _fineprint_json" : "import json") }
        if needsBuiltins { imports.append("import builtins as _fineprint_builtins") }
        let prefix = imports.isEmpty ? "" : imports.joined(separator: "\n") + "\n\n"
        let declaration = language == .python ? "value = " : "const \(rootName == "value" ? "extractedValue" : "value") = "
        return prefix + declaration + expression + (language == .javascript ? ";" : "")
    }

    private func query(language: CodeLanguage) throws -> String {
        var expression = language == .jsonPath ? "$" : "."
        for step in path {
            switch step {
            case .index(let index): expression += "[\(index)]"
            case .key(let key):
                guard case .string(let name) = key else { throw RenderFailure(message: "\(language.rawValue) requires JSON object keys to be strings. Choose Python for this dictionary key.") }
                expression += "[" + Self.quote(name) + "]"
            case .attribute(let name):
                // The JSON view encodes SDK constructors as {$type, $fields, $args}.
                expression += "[\"$fields\"][" + Self.quote(name) + "]"
            case .field(let name): expression += "[" + Self.quote(name) + "]"
            case .decodeJSON:
                guard language == .jq else { throw RenderFailure(message: "Standard JSONPath cannot decode a JSON string. Choose jq, Python, or JavaScript to extract values inside it.") }
                expression += " | fromjson | ."
            case .unavailable(let message): throw RenderFailure(message: message)
            }
        }
        if language == .jq && expression.hasSuffix(" | .") { expression = String(expression.dropLast(" | .".count)) }
        return expression
    }

    private static func quote(_ text: String) -> String {
        PrettyPrinter(indent: 4, json: true, decodeStrings: false).quote(text)
    }
    private static func keyLiteral(_ value: Value, language: CodeLanguage) throws -> String {
        switch value {
        case .string(let s): return quote(s)
        case .number(let n): return n
        case .bool(let b): return language == .python ? (b ? "True" : "False") : (b ? "true" : "false")
        case .null: return language == .python ? "None" : "null"
        case .tuple(let values): return "(" + (try values.map { try keyLiteral($0, language: language) }).joined(separator: ", ") + (values.count == 1 ? "," : "") + ")"
        default: throw RenderFailure(message: "This key cannot be represented as an access expression.")
        }
    }
    private static func pythonAttribute(_ name: String) -> Bool {
        name.range(of: #"^[A-Za-z_][A-Za-z_0-9]*$"#, options: .regularExpression) != nil && !RootVariable.pythonKeywords.contains(name)
    }
}

struct InspectedDocument {
    let text: String
    let targets: [InspectionTarget]

    func target(at selection: NSRange) -> InspectionTarget? {
        guard selection.location != NSNotFound, selection.location <= (text as NSString).length else { return nil }
        let ns = text as NSString
        var selected = selection
        guard NSMaxRange(selected) <= ns.length else { return nil }
        while selected.length > 0 && Self.space(ns.character(at: selected.location)) { selected.location += 1; selected.length -= 1 }
        while selected.length > 0 && Self.space(ns.character(at: NSMaxRange(selected) - 1)) { selected.length -= 1 }
        return targets.filter {
            if selected.length == 0 { return selected.location >= $0.range.location && selected.location < NSMaxRange($0.range) }
            return selected.location >= $0.range.location && NSMaxRange(selected) <= NSMaxRange($0.range)
        }.min { $0.range.length < $1.range.length }
    }
    private static func space(_ c: unichar) -> Bool { c == 32 || c == 9 || c == 10 || c == 13 }
}

extension Value {
    var inspectionPreview: String {
        switch self {
        case .string(let s): return String(s.prefix(110)) + (s.count > 110 ? "…" : "")
        case .number(let n): return n
        case .bool(let b): return b ? "true / True" : "false / False"
        case .null: return "null / None"
        case .array(let a), .tuple(let a): return "\(a.count) \(a.count == 1 ? "item" : "items")"
        case .dictionary(let d): return "\(d.count) \(d.count == 1 ? "entry" : "entries")"
        case .object(let name, _, let fields): return "\(name) · \(fields.count) fields"
        case .fields(let fields): return "\(fields.count) model fields"
        }
    }
}

/// Writes the same layout as PrettyPrinter and records UTF-16 ranges for each
/// value and key. Paths always address the original response, including when
/// the JSON view adds metadata or expands an encoded JSON string.
final class DocumentRenderer {
    private let printer: PrettyPrinter
    private let sourceIsJSON: Bool
    private var text = ""
    private var length = 0
    private var targets: [InspectionTarget] = []
    init(indent: Int, json: Bool, decodeStrings: Bool, sourceIsJSON: Bool? = nil) {
        printer = PrettyPrinter(indent: indent, json: json, decodeStrings: decodeStrings)
        self.sourceIsJSON = sourceIsJSON ?? json
    }
    func render(_ value: Value) throws -> InspectedDocument {
        text = ""; length = 0; targets = []
        try emit(value, path: [], level: 0, decode: printer.decodeStrings)
        return InspectedDocument(text: text, targets: targets)
    }
    private func append(_ string: String) { text += string; length += string.utf16.count }
    private func mark(from start: Int, value: Value, path: [AccessStep]) {
        let decoded = path.contains { if case .decodeJSON = $0 { return true }; return false }
        let json = sourceIsJSON || decoded
        let type: String
        switch value {
        case .dictionary: type = json ? "JSON object (dictionary)" : "Python dictionary"
        case .array: type = json ? "JSON array (list)" : "Python list"
        default: type = value.typeName(json: json)
        }
        targets.append(InspectionTarget(range: NSRange(location: start, length: length - start), path: path, type: type, preview: value.inspectionPreview, value: value, valueIsJSON: json))
    }
    private func key(_ name: String, value: Value, path: [AccessStep]) {
        let start = length; append(printer.quote(name)); mark(from: start, value: value, path: path)
    }
    private func block(_ open: String, _ close: String, level: Int, count: Int, singletonComma: Bool = false, row: (Int) throws -> Void) rethrows {
        append(open)
        if count > 0 {
            append("\n")
            for index in 0..<count {
                append(String(repeating: " ", count: (level + 1) * printer.indent))
                try row(index)
                if index < count - 1 || (singletonComma && count == 1) { append(",") }
                append("\n")
            }
            append(String(repeating: " ", count: level * printer.indent))
        }
        append(close)
    }
    private func emit(_ value: Value, path: [AccessStep], level: Int, decode: Bool) throws {
        if case .string(let s) = value, decode, let embedded = Value.embedded(s) {
            try emit(embedded, path: path + [.decodeJSON], level: level, decode: false)
            return
        }
        let start = length
        switch value {
        case .string(let s): append(printer.quote(s))
        case .number(let n): append(n)
        case .bool(let b): append(printer.json ? (b ? "true" : "false") : (b ? "True" : "False"))
        case .null: append(printer.json ? "null" : "None")
        case .array(let values), .tuple(let values):
            let tuple: Bool = { if case .tuple = value { return !printer.json }; return false }()
            try block(tuple ? "(" : "[", tuple ? ")" : "]", level: level, count: values.count, singletonComma: tuple) { index in
                try emit(values[index], path: path + [.index(index)], level: level + 1, decode: decode)
            }
        case .dictionary(let pairs):
            var occurrences: [Data: Int] = [:]
            for (key, _) in pairs {
                if case .string(let s) = key { occurrences[Data(s.utf8), default: 0] += 1 }
            }
            try block("{", "}", level: level, count: pairs.count) { index in
                let (k, v) = pairs[index]
                if printer.json { guard case .string = k else { throw RenderFailure(message: "JSON requires string dictionary keys. Use Formatted to preserve this dictionary.") } }
                var childPath = path + [.key(k)]
                if case .string(let s) = k, (occurrences[Data(s.utf8)] ?? 0) > 1 {
                    childPath.append(.unavailable("Duplicate key " + printer.quote(s) + ". Parsing keeps a single value; use unique keys before extracting this entry."))
                }
                let keyStart = length
                append(try PrettyPrinter(indent: printer.indent, json: printer.json, decodeStrings: false).render(k, level: level + 1))
                mark(from: keyStart, value: v, path: childPath)
                append(": ")
                try emit(v, path: childPath, level: level + 1, decode: decode)
            }
        case .object(let name, let args, let fields):
            if printer.json {
                try block("{", "}", level: level, count: args.isEmpty ? 2 : 3) { index in
                    if index == 0 {
                        let metadataPath = path + [.unavailable("$type is generated class metadata; it is not a field in your original response.")]
                        key("$type", value: .string(name), path: metadataPath); append(": ")
                        try emit(.string(name), path: metadataPath, level: level + 1, decode: false)
                    } else if !args.isEmpty && index == 1 {
                        let argPath = path + [.unavailable("A constructor's positional arguments do not reveal the object's runtime attribute names.")]
                        key("$args", value: .array(args), path: argPath); append(": ")
                        try emit(.array(args), path: argPath, level: level + 1, decode: decode)
                    } else {
                        key("$fields", value: value, path: path); append(": ")
                        let fieldsStart = length
                        try block("{", "}", level: level + 1, count: fields.count) { fieldIndex in
                            let (name, field) = fields[fieldIndex]
                            let childPath = path + [.attribute(name)]
                            key(name, value: field, path: childPath); append(": ")
                            try emit(field, path: childPath, level: level + 2, decode: decode)
                        }
                        mark(from: fieldsStart, value: value, path: path)
                    }
                }
            } else {
                try block(name + "(", ")", level: level, count: args.count + fields.count) { index in
                    if index < args.count {
                        try emit(args[index], path: path + [.unavailable("A constructor's positional arguments do not reveal the object's runtime attribute names.")], level: level + 1, decode: decode)
                    } else {
                        let (name, field) = fields[index - args.count]
                        let childPath = path + [.attribute(name)]
                        let keyStart = length; append(name); mark(from: keyStart, value: field, path: childPath); append("=")
                        try emit(field, path: childPath, level: level + 1, decode: decode)
                    }
                }
            }
        case .fields(let fields):
            if printer.json {
                try block("{", "}", level: level, count: fields.count) { index in
                    let (name, field) = fields[index]
                    let childPath = path + [.field(name)]
                    key(name, value: field, path: childPath); append(": ")
                    try emit(field, path: childPath, level: level + 1, decode: decode)
                }
            } else {
                for (index, pair) in fields.enumerated() {
                    if index > 0 { append("\n" + String(repeating: " ", count: level * printer.indent)) }
                    let childPath = path + [.field(pair.0)]
                    let fieldStart = length; append(pair.0); mark(from: fieldStart, value: pair.1, path: childPath); append("=")
                    try emit(pair.1, path: childPath, level: level, decode: decode)
                }
            }
        }
        mark(from: start, value: value, path: path)
    }
}
