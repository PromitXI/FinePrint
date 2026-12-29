import Foundation

enum AccessFormatTests {
    private static func target(_ path: [AccessStep]) -> InspectionTarget {
        InspectionTarget(range: NSRange(location: 0, length: 1), path: path, type: "Test", preview: "")
    }
    private static func renderedTarget(_ source: String, selecting text: String, decode: Bool = false) throws -> InspectionTarget {
        let parsed = try ParsedInput.parse(source)
        let document = try DocumentRenderer(indent: 4, json: parsed.isJSON, decodeStrings: decode, sourceIsJSON: parsed.isJSON).render(parsed.value)
        guard let selected = document.target(at: (document.text as NSString).range(of: text)) else {
            throw RenderFailure(message: "Test selection not found: " + text)
        }
        return selected
    }

    static func run(check: (Bool, String) -> Void) throws {
        let deep = target([.key(.string("data")), .key(.string("orders")), .index(1), .key(.string("details")), .key(.string("x"))])
        check(deep.snippet(language: .python, rootName: "result") == #"value = result["data"]["orders"][1]["details"]["x"]"#, "custom Python root variable")
        check(deep.snippet(language: .javascript, rootName: "$payload") == #"const value = $payload["data"]["orders"][1]["details"]["x"];"#, "custom JavaScript root supports dollar sign")
        check(deep.sourcePath(rootName: "$payload", language: .javascript) == #"$payload["data"]["orders"][1]["details"]["x"]"#, "JavaScript breadcrumb uses JavaScript validation")
        check(deep.snippet(language: .javascript, rootName: "value") == #"const extractedValue = value["data"]["orders"][1]["details"]["x"];"#, "JavaScript output avoids shadowing root value")
        check(deep.sourcePath(rootName: "value", language: .javascript) == #"value["data"]["orders"][1]["details"]["x"]"#, "breadcrumb strips alternate JavaScript binding")
        check(deep.snippet(language: .python, rootName: "value") == #"value = value["data"]["orders"][1]["details"]["x"]"#, "Python value root remains valid")
        check(deep.snippet(language: .jsonPath, rootName: "ignored") == #"$["data"]["orders"][1]["details"]["x"]"#, "JSONPath bracket selectors")
        check(deep.snippet(language: .jq, rootName: "ignored") == #".["data"]["orders"][1]["details"]["x"]"#, "jq bracket filter")
        check(deep.sourcePath(rootName: "", language: .jsonPath) == #"$["data"]["orders"][1]["details"]["x"]"#, "JSONPath source path ignores variable field")
        for language in [CodeLanguage.python, .javascript] {
            for name in ["", " ", " data", "data ", "1data", "data.items", "data-name", "data[0]", "a\nb", "data\n", "data\r", "data\r\n"] {
                check(language.responseVariableError(name) != nil, "invalid \(language.rawValue) variable: \(String(reflecting: name))")
                check(deep.snippetError(language: language, rootName: name) != nil, "invalid variable disables extraction")
            }
        }
        for name in ["class", "None", "False", "async", "return"] {
            check(CodeLanguage.python.responseVariableError(name) != nil, "Python reserved variable rejected")
        }
        for name in ["class", "const", "this", "await", "null", "private"] {
            check(CodeLanguage.javascript.responseVariableError(name) != nil, "JavaScript reserved variable rejected")
        }
        for name in ["response", "data", "_result", "payload2", "value", "match"] {
            check(CodeLanguage.python.responseVariableError(name) == nil, "valid Python identifier accepted")
        }
        check(CodeLanguage.python.responseVariableError("$data") != nil, "Python rejects dollar identifiers")
        check(CodeLanguage.javascript.responseVariableError("$data") == nil, "JavaScript accepts dollar identifiers")
        check(CodeLanguage.jsonPath.responseVariableError("not a variable") == nil && CodeLanguage.jq.responseVariableError("") == nil, "query formats do not validate unused variable")
        check(target([]).snippet(language: .jsonPath) == "$", "JSONPath root")
        check(target([]).snippet(language: .jq) == ".", "jq identity root")

        let SDK = try renderedTarget(exampleInput, selecting: "get_order_status")
        check(SDK.snippet(language: .python, rootName: "result") == "value = result[0].name", "custom variable preserves SDK attributes")
        check(SDK.snippet(language: .jsonPath) == #"$[0]["$fields"]["name"]"#, "JSONPath addresses SDK JSON projection")
        check(SDK.snippet(language: .jq) == #".[0]["$fields"]["name"]"#, "jq addresses SDK JSON projection")
        let nestedSDK = target([.attribute("outer"), .attribute("inner"), .key(.string("x"))])
        check(nestedSDK.snippet(language: .jsonPath) == #"$["$fields"]["outer"]["$fields"]["inner"]["x"]"#, "each nested SDK level maps its fields")

        let decoded = try renderedTarget(exampleInput, selecting: "A102", decode: true)
        check(decoded.snippetError(language: .jsonPath)?.contains("cannot decode") == true, "standard JSONPath cannot decode encoded JSON")
        check(decoded.sourcePath(rootName: "response", language: .jsonPath) == nil, "unavailable JSONPath omits breadcrumb")
        check(decoded.snippet(language: .jq) == #".[0]["$fields"]["arguments"] | fromjson | .["order_id"]"#, "jq decodes JSON strings using fromjson")
        check(decoded.snippet(language: .python, rootName: "payload") == "import json\n\nvalue = json.loads(payload[0].arguments)[\"order_id\"]", "Python decoder uses custom variable")
        check(decoded.snippet(language: .python, rootName: "json") == "import json as _fineprint_json\n\nvalue = _fineprint_json.loads(json[0].arguments)[\"order_id\"]", "Python JSON import does not shadow root named json")
        check(decoded.snippet(language: .javascript, rootName: "JSON") == #"const value = globalThis.JSON.parse(JSON[0]["arguments"])["order_id"];"#, "JavaScript decoder does not shadow root named JSON")
        let reservedAttribute = target([.attribute("class")])
        check(reservedAttribute.snippet(language: .python, rootName: "getattr") == "import builtins as _fineprint_builtins\n\nvalue = _fineprint_builtins.getattr(getattr, \"class\")", "Python getter helper does not shadow response variable")
        let nonStringKey = target([.key(.tuple([.number("1"), .string("x")]))])
        for language in [CodeLanguage.jsonPath, .jq, .javascript] {
            check(nonStringKey.snippetError(language: language) != nil, "unsupported non-string key explains limitation")
        }
        check(nonStringKey.snippet(language: .python, rootName: "data") == #"value = data[(1, "x")]"#, "Python tuple key with custom root")
        let unavailable = target([.unavailable("Generated metadata has no source field.")])
        for language in CodeLanguage.allCases {
            check(unavailable.snippetError(language: language) == "Generated metadata has no source field.", "unsupported metadata preserves explanation")
        }
        let escaped = target([.key(.string("quote\"key")), .key(.string("line\nkey"))])
        check(escaped.snippet(language: .jsonPath) == #"$["quote\"key"]["line\nkey"]"#, "JSONPath uses quoted JSON string escaping")

        // Execute generated filters using the installed jq, with JSON input on
        // stdin and the filter as a structured argument (no shell expansion).
        let nestedJSON = #"{"data":{"orders":[{"details":{"x":1}},{"details":{"x":42}}]}}"#
        check(try evaluateJQ(deep.snippet(language: .jq), input: nestedJSON) == "42", "jq deeply nested extraction executes")
        let parsedSDK = try ParsedInput.parse(exampleInput)
        let projection = try PrettyPrinter(indent: 4, json: true, decodeStrings: false).render(parsedSDK.value)
        check(try evaluateJQ(SDK.snippet(language: .jq), input: projection) == #""get_order_status""#, "jq SDK projection filter executes")
        check(try evaluateJQ(decoded.snippet(language: .jq), input: projection) == #""A102""#, "jq fromjson extraction executes")
        let dump = try ParsedInput.parse(fieldDumpExampleInput)
        let dumpJSON = try PrettyPrinter(indent: 2, json: true, decodeStrings: false).render(dump.value)
        let dumpTool = try renderedTarget(fieldDumpExampleInput, selecting: "get_order_status")
        check(try evaluateJQ(dumpTool.snippet(language: .jq), input: dumpJSON) == #""get_order_status""#, "jq extracts nested Tool from field-dump JSON")
        let weirdKeys = ["a.b", "space key", "quote\"key", "\\(1+1)", "\n", "", "🎉"]
        for key in weirdKeys {
            let input = String(data: try JSONSerialization.data(withJSONObject: [key: 42]), encoding: .utf8)!
            let filter = target([.key(.string(key))]).snippet(language: .jq)
            check(try evaluateJQ(filter, input: input) == "42", "jq treats arbitrary keys as literal strings")
        }
        let twiceDecoded = target([.key(.string("outer")), .decodeJSON, .key(.string("inner")), .decodeJSON, .key(.string("x"))])
        let inner = #"{"x":42}"#
        let middle = String(data: try JSONSerialization.data(withJSONObject: ["inner": inner]), encoding: .utf8)!
        let outer = String(data: try JSONSerialization.data(withJSONObject: ["outer": middle]), encoding: .utf8)!
        check(try evaluateJQ(twiceDecoded.snippet(language: .jq), input: outer) == "42", "jq chains multiple JSON decoders")
        let decoderRoot = target([.decodeJSON])
        check(decoderRoot.snippet(language: .jq) == ". | fromjson", "jq root decoder omits redundant identity stage")
    }

    private static func evaluateJQ(_ filter: String, input: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/jq")
        process.arguments = ["-c", filter]
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin; process.standardOutput = stdout; process.standardError = stderr
        try process.run()
        stdin.fileHandleForWriting.write(Data((input + "\n").utf8))
        try stdin.fileHandleForWriting.close()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        let error = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw RenderFailure(message: String(data: error, encoding: .utf8) ?? "jq failed") }
        return (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
