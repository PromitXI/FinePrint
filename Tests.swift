import Foundation

@main struct Tests {
    static var checks = 0
    static func check(_ condition: Bool, _ name: String) {
        checks += 1
        if !condition { print("FAIL: \(name)"); exit(1) }
    }
    static func output(_ input: String, json: Bool = false, decode: Bool = false, indent: Int = 4) throws -> String {
        let p = try ParsedInput.parse(input)
        return try PrettyPrinter(indent: indent, json: json || p.isJSON, decodeStrings: decode).render(p.value)
    }
    static func rejects(_ input: String) -> Bool { (try? ParsedInput.parse(input)) == nil }
    static func main() throws {
        let example = try ParsedInput.parse(exampleInput)
        check(example.label == "Python object representation", "user example classification")
        check(example.value.embeddedJSONCount == 1, "embedded JSON detection")
        let pretty = try output(exampleInput)
        check(pretty.contains("async_=None"), "Markdown escaped underscore normalization")
        check(pretty.contains("\n    ResponseFunctionToolCall(\n        arguments="), "object nesting and indentation")
        check(tryParse(pretty), "formatted representation reparses")
        let converted = try output(exampleInput, json: true)
        let convertedData = converted.data(using: .utf8)!
        let objects = try JSONSerialization.jsonObject(with: convertedData) as! [[String: Any]]
        check(objects[0]["$type"] as? String == "ResponseFunctionToolCall", "object type retained in JSON")
        let fields = objects[0]["$fields"] as! [String: Any]
        check(fields["arguments"] as? String == "{\"order_id\":\"A102\"}", "JSON string type preserved")
        check(fields["async_"] is NSNull, "None converts to null")
        let expanded = try output(exampleInput, json: true, decode: true)
        let expandedObject = try JSONSerialization.jsonObject(with: expanded.data(using: .utf8)!) as! [[String: Any]]
        let expandedFields = expandedObject[0]["$fields"] as! [String: Any]
        check((expandedFields["arguments"] as? [String: String])?["order_id"] == "A102", "optional nested JSON decoding")
        let json = try ParsedInput.parse("{\"ok\":true,\"n\":null,\"items\":[1,2]}")
        check(json.label == "JSON object", "JSON object classification")
        check((try? ParsedInput.parse("{\"a\":1}"))?.isJSON == true, "ambiguous dictionary classified by strict JSON syntax")
        check((try? ParsedInput.parse("{'a': True, 'b': None}"))?.label == "Python dictionary", "dictionary classification")
        check((try? ParsedInput.parse("[1,2]"))?.label == "JSON array", "JSON array classification")
        check((try? ParsedInput.parse("(1, None)"))?.label == "Python tuple", "tuple classification")
        check(tryParse(try output("(1,)")), "single tuple keeps comma")
        check((try? output("{1: 'one'}", json: true)) == nil, "non-string JSON keys error")
        check(tryParse(try output("{'url': 'a\\/b'}")), "unknown Python escapes round trip")
        let slash = try output("{'url': 'a\\/b'}")
        check(slash.contains("a\\\\/b"), "Python escaped slash preserved")
        check((try? ParsedInput.parse("{\r\n  \"ok\": true\r\n}"))?.isJSON == true, "Windows line endings")
        check((try? output(#"{"x":"\uD83D\uDE80"}"#))?.contains("🚀") == true, "Unicode surrogate pair")
        check((try? output(#"{'x':'\U0001F680', 'y':'\x41'}"#))?.contains("🚀") == true, "Python Unicode escapes")
        check((try? output("{\"n\":123456789012345678901234567890}"))?.contains("123456789012345678901234567890") == true, "large integers preserve precision")
        check((try? output("{\"n\":1.2300e+99}"))?.contains("1.2300e+99") == true, "number spelling preserved")
        check((try? ParsedInput.parse("```python\n{'a': None}\n```"))?.label == "Python dictionary", "code fence removal")
        check(rejects("{'x': [1, 2}"), "unbalanced input rejected")
        check(rejects("os.system('touch /tmp/nope') + 1"), "expressions rejected")
        check(rejects("__import__('os').system('echo nope')"), "execution chains rejected")
        check(rejects("Thing(x=1, x=2)"), "duplicate keyword rejected")
        check(rejects("Thing(x=1, 2)"), "invalid argument ordering rejected")
        check(rejects("{[1]: 'x'}"), "unhashable dictionary keys rejected")
        check(rejects(String(repeating: "[", count: 130) + "0" + String(repeating: "]", count: 130)), "depth limit")
        check(rejects(String(repeating: "a", count: 1_000_001)), "input limit")
        check(rejects("{\"x\":01}"), "leading zero rejected")
        check((try? Parser(#"{"x":"\q"}"#, json: true).parse()) == nil, "invalid JSON escapes rejected")
        check((try? Parser("[1,]", json: true).parse()) == nil, "strict JSON trailing comma rejected")
        check((try? ParsedInput.parse("[1,]"))?.label == "Python list", "Python trailing comma accepted")
        check((try? output("{'a': None}", indent: 2))?.contains("\n  \"a\": None") == true, "two-space indentation")
        check(tryParse(try output("Outer(inner=Inner(value=[True, None, 'comma, bracket]']))")), "nested objects and quoted delimiters")
        let nested = try output("{'text': '{\"a\": 1}'}", json: true, decode: true)
        check((try? JSONSerialization.jsonObject(with: nested.data(using: .utf8)!)) != nil, "decoded output valid JSON")
        let corpus = ["null", "true", "123", "\"hi\"", "[]", "{}", "[{}, [1, false, null]]", "{'emoji': '👨‍👩‍👧‍👦', 's': 'é'}", "(None, False, (1,))", "Thing()", "Thing(1, nested=Item(id='a'))", "{(1, 2): 'value'}"]
        for item in corpus {
            let once = try output(item)
            let twice = try output(once)
            check(once == twice, "stable formatting: \(item)")
        }
        try inspectionChecks()
        try structureChecks()
        try AccessFormatTests.run(check: check)
        try dottedKeyChecks()
        try fieldDumpChecks()
        print("Passed \(checks) formatter and value-access checks.")
    }
    static func fieldDumpChecks() throws {
        let parsed = try ParsedInput.parse(fieldDumpExampleInput)
        check(!parsed.isJSON && parsed.label == "Python field=value output", "exact user payload detected as field dump")
        guard case .fields(let fields) = parsed.value else { check(false, "field dump AST"); return }
        check(fields.count == 12, "all original model fields retained")
        let formatted = try output(fieldDumpExampleInput)
        check(formatted.hasPrefix("name=\"orders\"\ntitle=None\nversion=\"\""), "plain fields on separate lines without invented constructor")
        check(formatted == (try output(formatted)), "field dump formatting is stable")
        let doc = try document(fieldDumpExampleInput)
        check(doc.text == formatted, "field dump text and annotated renderer agree")
        let name = target(doc, text: "\"orders\"")!
        check(name.snippet(language: .python) == "value = response.name", "root model field uses attribute")
        check(name.snippet(language: .jsonPath) == #"$["name"]"#, "unwrapped root has no synthetic fields wrapper")
        check(name.displayedValue == "\"orders\"", "field selected value")
        let tool = target(doc, text: "get_order_status")!
        check(tool.snippet(language: .python) == "value = response.tools[0].name", "nested Tool uses SDK attributes")
        check(tool.snippet(language: .javascript) == #"const value = response["tools"][0]["name"];"#, "nested Tool JS path")
        check(tool.snippet(language: .jsonPath) == #"$["tools"][0]["$fields"]["name"]"#, "JSONPath wraps only named Tool")
        check(tool.snippet(language: .jq) == #".["tools"][0]["$fields"]["name"]"#, "jq field dump path")
        let json = try output(fieldDumpExampleInput, json: true)
        let data = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
        check(data["name"] as? String == "orders" && data["$fields"] == nil && data["$type"] == nil, "JSON field dump direct object")
        check((data["tools"] as? [[String: Any]])?.first?["$type"] as? String == "Tool", "JSON conversion retains Tool type")
        check((data["title"] is NSNull) && data["ttl_ms"] as? Int == 0, "None and zero preserved")
        let jsonDoc = try document(fieldDumpExampleInput, json: true)
        check(jsonDoc.text == json, "JSON annotation layout agrees with formatter")
        check(target(jsonDoc, text: "get_order_status")?.sourcePath == "response.tools[0].name", "JSON view retains original access path")
        let continued = "name='orders'\\\ntitle=None tools=[\\\nTool(name='get_order_status',\\\ninput_schema={'type':\\\n'object'})]"
        check(tryParse(continued), "continuations throughout nested containers")
        check(tryParse(continued.replacingOccurrences(of: "\n", with: "\r\n")), "CRLF continuations")
        check((try output("a='x=y z' b='comma, and ) brackets]' c='C:\\\\temp' d=True")).contains("x=y z"), "strings remain intact around field separators")
        check((try output("a=1, b=2,")).contains("b=2"), "optional commas")
        check((try output("a=Tool() b={} c=[]")).contains("a=Tool()"), "empty constructors and containers")
        check(rejects("a=1b=2"), "missing field separator rejected")
        check(rejects("a=1 a=2"), "duplicate model fields rejected")
        check(rejects("a=1 garbage"), "stray text rejected")
        check(rejects("a="), "missing model field value rejected")
        check(rejects("a=1 b"), "missing equals rejected")
        check(rejects("a=1\\"), "dangling continuation rejected")
        check(rejects("a=1; print('x')"), "statements rejected")
        check(rejects("a=__import__('os').system('x')"), "chained expressions rejected")
        check(rejects("a=" + String(repeating: "[", count: 129) + "0" + String(repeating: "]", count: 129)), "field dumps retain nesting limit")
        check((try? Parser("{\"a\":1,\\\n\"b\":2}", json: true).parse()) == nil, "strict JSON disallows continuations")
        let encoded = try document(#"payload='{"x":42}' note='literal\\ntext'"#, decode: true)
        check(target(encoded, text: "42")?.sourcePath == #"json.loads(response.payload)["x"]"#, "field dump encoded JSON path")
        for spaces in [2,4] {
            for jsonView in [false,true] {
                for decode in [false,true] {
                    check((try output(fieldDumpExampleInput, json: jsonView, decode: decode, indent: spaces)) == (try document(fieldDumpExampleInput, json: jsonView, decode: decode, indent: spaces)).text, "all field dump render modes agree")
                }
            }
        }
    }
    static func tryParse(_ text: String) -> Bool { (try? ParsedInput.parse(text)) != nil }
    static func dottedKeyChecks() throws {
        let d = try document(#"{"user.name":"literal key value","user":{"name":"nested value"}}"#)
        let literal = target(d, text: "literal key value")!
        let nested = target(d, text: "nested value")!
        check(literal.sourcePath == #"response["user.name"]"#, "literal dotted key stays one dictionary key")
        check(nested.sourcePath == #"response["user"]["name"]"#, "nested key remains two steps")
        check(literal.displayedValue == #""literal key value""#, "literal key displays its exact quoted value")
        check(nested.displayedValue == #""nested value""#, "nested key displays a different exact value")
        check(target(d, text: "\"user.name\"")?.displayedValue == literal.displayedValue, "selecting dotted key shows corresponding value")
        check(literal.snippet(language: .javascript) == #"const value = response["user.name"];"#, "JavaScript literal dotted key")
        check(nested.snippet(language: .javascript) == #"const value = response["user"]["name"];"#, "JavaScript nested key")
        check(literal.snippet(language: .jsonPath) == #"$["user.name"]"#, "JSONPath literal dotted key")
        check(nested.snippet(language: .jsonPath) == #"$["user"]["name"]"#, "JSONPath nested key")
        check(literal.snippet(language: .jq) == #".["user.name"]"#, "jq literal dotted key")
        check(nested.snippet(language: .jq) == #".["user"]["name"]"#, "jq nested key")
        let empty = try document(#"{"a":"","b":null,"c":"null"}"#)
        check(target(empty, text: "\"\"")?.displayedValue == "\"\"", "empty string is explicit")
        check(target(empty, text: "null")?.displayedValue == "null", "null remains a null value")
        check(target(empty, text: "\"null\"")?.displayedValue == "\"null\"", "string null retains quotes")
        let long = String(repeating: "x", count: 200)
        let longDoc = try document("{\"a\":\"" + long + "\"}")
        check(target(longDoc, text: long)?.displayedValue == "\"" + long + "\"", "value box retains values beyond old preview limit")
    }

    static func document(_ text: String, json: Bool = false, decode: Bool = false, indent: Int = 4) throws -> InspectedDocument {
        let p = try ParsedInput.parse(text)
        return try DocumentRenderer(indent: indent, json: json || p.isJSON, decodeStrings: decode, sourceIsJSON: p.isJSON).render(p.value)
    }
    static func target(_ document: InspectedDocument, text: String, last: Bool = false) -> InspectionTarget? {
        document.target(at: (document.text as NSString).range(of: text, options: last ? .backwards : []))
    }
    static func inspectionChecks() throws {
        let nested = #"{"data":{"orders":[{"id":"same"},{"id":"same","details":{"x":42}}]}}"#
        let d = try document(nested)
        check(target(d, text: "42")?.snippet(language: .python) == #"value = response["data"]["orders"][1]["details"]["x"]"#, "deep JSON path")
        check(target(d, text: "42")?.snippet(language: .javascript) == #"const value = response["data"]["orders"][1]["details"]["x"];"#, "deep JavaScript path")
        check(target(d, text: "42")?.sourcePath == #"response["data"]["orders"][1]["details"]["x"]"#, "inspector source path")
        check(target(d, text: "same")?.snippet(language: .python) == #"value = response["data"]["orders"][0]["id"]"#, "first duplicate value has first index")
        check(target(d, text: "same", last: true)?.snippet(language: .python) == #"value = response["data"]["orders"][1]["id"]"#, "second duplicate value has second index")
        check(target(d, text: "\"x\"")?.type == "Number", "selecting a key selects its value")
        check(d.target(at: NSRange(location: 0, length: d.text.utf16.count))?.snippet(language: .python) == "value = response", "whole root selection")
        check(d.target(at: NSRange(location: NSNotFound, length: 0)) == nil, "missing selection")
        check(d.target(at: NSRange(location: d.text.utf16.count + 1, length: 0)) == nil, "out of bounds selection")
        let user = try document(exampleInput)
        check(target(user, text: "get_order_status")?.snippet(language: .python) == "value = response[0].name", "SDK object attribute")
        check(target(user, text: "get_order_status")?.snippet(language: .javascript) == #"const value = response[0]["name"];"#, "JavaScript object property")
        check(target(user, text: "async_")?.snippet(language: .python) == "value = response[0].async_", "normalized SDK field")
        let expanded = try document(exampleInput, decode: true)
        check(target(expanded, text: "A102")?.snippet(language: .python) == "import json\n\nvalue = json.loads(response[0].arguments)[\"order_id\"]", "embedded JSON Python access")
        check(target(expanded, text: "A102")?.snippet(language: .javascript) == #"const value = JSON.parse(response[0]["arguments"])["order_id"];"#, "embedded JSON JavaScript access")
        check(target(expanded, text: "A102")?.sourcePath == #"json.loads(response[0].arguments)["order_id"]"#, "decoded source path omits import and assignment")
        let duplicate = try document(#"{"id":1,"id":2}"#)
        check(target(duplicate, text: "1")?.snippet(language: .python).hasPrefix("# Duplicate key") == true, "duplicate JSON keys do not produce a misleading path")
        check(target(duplicate, text: "2")?.sourcePath == nil, "ambiguous keys omit source-path breadcrumb")
        let converted = try document(exampleInput, json: true, decode: true)
        check(target(converted, text: "A102")?.snippet(language: .python) == "import json\n\nvalue = json.loads(response[0].arguments)[\"order_id\"]", "JSON metadata wrappers do not change original access path")
        check(target(converted, text: "ResponseFunctionToolCall")?.snippet(language: .python).hasPrefix("# $type") == true, "generated metadata is not a false runtime path")
        let special = try document(#"{"a.b":{"space key":{"quote\"key":"🎉"}},"emoji":"👨‍👩‍👧‍👦","after":99}"#)
        check(target(special, text: "🎉")?.snippet(language: .python) == #"value = response["a.b"]["space key"]["quote\"key"]"#, "keys with dots spaces and quotes")
        check(target(special, text: "99")?.snippet(language: .python) == #"value = response["after"]"#, "UTF-16 offsets after emoji")
        let primitive = try document("42")
        check(target(primitive, text: "42")?.snippet(language: .python) == "value = response", "scalar root")
        let tupleKey = try document("{(1, 'x'): 7, True: None}")
        check(target(tupleKey, text: "7")?.snippet(language: .python) == #"value = response[(1, "x")]"#, "tuple dictionary key")
        check(target(tupleKey, text: "7")?.snippet(language: .javascript).hasPrefix("// This Python") == true, "non-string JavaScript key explanation")
        let reserved = try document("Thing(class=1)")
        check(target(reserved, text: "1")?.snippet(language: .python) == #"value = getattr(response, "class")"#, "Python reserved attribute")
        let positional = try document("Thing(3)")
        check(target(positional, text: "3")?.snippet(language: .python).contains("runtime attribute names") == true, "positional arguments cannot invent attributes")
        let empty = try document(#"{"a":[],"b":{},"c":"","d":null,"e":false}"#)
        for (needle, expected) in [("[]", "a"), ("{}", "b"), ("\"\"", "c"), ("null", "d"), ("false", "e")] {
            check(target(empty, text: needle)?.snippet(language: .python) == "value = response[\"\(expected)\"]", "empty and primitive value: \(expected)")
        }
        let corpus = [nested, exampleInput, #"{"key":"{\"a\":[1,2]}"}"#, "(1, None, ('x',))", "Thing(1, field=Inner(v=True))", "[]", "{}", "{1: 'one'}", #"{"{\"a\":1}":2}"#]
        for item in corpus {
            for indent in [2, 4] {
                for json in [false, true] {
                    for decode in [false, true] {
                        let reference = try? output(item, json: json, decode: decode, indent: indent)
                        let annotated = try? document(item, json: json, decode: decode, indent: indent)
                        check(reference == annotated?.text, "annotated renderer matches formatter")
                    }
                }
            }
        }
    }
    static func structureChecks() throws {
        let example = try ParsedInput.parse(exampleInput)
        check(!example.isJSON, "SDK repr explicitly not JSON")
        check(example.syntaxName == "Python representation", "SDK syntax name")
        check(example.structureSummary == "List → ResponseFunctionToolCall object", "SDK list structure")
        check(example.embeddedSummary == "response[0].arguments → JSON string → Object (dictionary)", "embedded JSON field path and shape")
        let dictionaries = try ParsedInput.parse("[{'id': 1}, {'id': 2}]")
        check(!dictionaries.isJSON && dictionaries.syntaxName == "Python literal", "Python list syntax")
        check(dictionaries.structureSummary == "List → Dictionary", "dictionary inside a list")
        let json = try ParsedInput.parse(#"[{"id":1},{"id":2}]"#)
        check(json.isJSON && json.syntaxName == "JSON", "JSON array syntax")
        check(json.structureSummary == "Array (list) → Object (dictionary)", "JSON array of objects shape")
        check((try ParsedInput.parse("[[{'id': 1}]]")).structureSummary == "List → List → Dictionary", "nested list dictionary shape")
        check((try ParsedInput.parse("[1, 'a', {'x': None}]")).structureSummary == "List → (Number | String | Dictionary)", "mixed list element types")
        check((try ParsedInput.parse("[]")).structureSummary == "Array (list) (empty)", "empty array shape")
        check((try ParsedInput.parse("{'id': 1}")).structureSummary == "Dictionary", "root Python dictionary")
        let objectDoc = try document("[{'id': 1}]")
        check(target(objectDoc, text: "{\n        \"id\": 1\n    }")?.type == "Python dictionary", "selected Python dictionary label")
        let jsonDoc = try document(#"[{"id":1}]"#)
        check(target(jsonDoc, text: "{\n        \"id\": 1\n    }")?.type == "JSON object (dictionary)", "selected JSON object label")
        let stringDoc = try document(exampleInput)
        check(target(stringDoc, text: "order_id")?.type == "String containing a JSON object", "selected encoded JSON string label")
        let convertedPython = try document("[{'id': 1}]", json: true)
        check(target(convertedPython, text: "{\n        \"id\": 1\n    }")?.type == "Python dictionary", "output conversion preserves source type classification")
    }
}
