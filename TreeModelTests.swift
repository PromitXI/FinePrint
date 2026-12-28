import Foundation

enum TreeModelTests {
    static func run(check: (Bool, String) -> Void) {
        do {
            let parsed = try ParsedInput.parse(#"[{"id":"same"},{"id":"same","nested":{"x":42}}]"#)
            let root = TreeNode(value: parsed.value, isJSON: parsed.isJSON, decodeStrings: false)
            check(root.childCount == 2 && root.typeLabel == "JSON array", "tree root describes a JSON array")
            check(root.child(at: -1) == nil && root.child(at: 2) == nil, "tree rejects invalid child indexes")
            let first = root.child(at: 0)!.child(at: 0)!
            let second = root.child(at: 1)!.child(at: 0)!
            check(first.id != second.id, "tree gives repeated values distinct identities")
            check(first.inspectionTarget.sourcePath == #"response[0]["id"]"#, "first repeated tree value has first source index")
            check(second.inspectionTarget.sourcePath == #"response[1]["id"]"#, "second repeated tree value has second source index")
            let x = root.child(at: 1)!.child(at: 1)!.child(at: 0)!
            check(x.inspectionTarget.sourcePath == #"response[1]["nested"]["x"]"#, "tree preserves deep dictionary and array paths")
            check(x.preview == "42" && !x.isContainer && x.childCount == 0, "tree scalar preview is selectable without children")

            let sdk = try ParsedInput.parse(exampleInput)
            let sdkRoot = TreeNode(value: sdk.value, isJSON: false, decodeStrings: true)
            let object = sdkRoot.child(at: 0)!
            check(object.typeLabel == "SDK object", "tree identifies SDK object representations")
            let arguments = object.child(at: 0)!
            check(arguments.wasDecoded && arguments.typeLabel == "JSON object" && arguments.childCount == 1, "tree expands encoded JSON into its object")
            let order = arguments.child(at: 0)!
            check(order.inspectionTarget.sourcePath == #"json.loads(response[0].arguments)["order_id"]"#, "tree encoded SDK field path includes decoding")
            check(object.child(at: 2)?.inspectionTarget.sourcePath == "response[0].name", "tree SDK fields use original attributes")

            let nestedString = Value.dictionary([(.string("outer"), .string(#"{"inner":"{\"x\":1}"}"#))])
            let singleDecode = TreeNode(value: nestedString, isJSON: false, decodeStrings: true)
            let inner = singleDecode.child(at: 0)!.child(at: 0)!
            check(!inner.wasDecoded && !inner.isContainer && inner.childCount == 0, "tree decodes exactly one layer inside each encoded JSON value")
            check(inner.inspectionTarget.sourcePath == #"json.loads(response["outer"])["inner"]"#, "single-pass tree decode matches formatted-text path")
            check(inner.path.filter { if case .decodeJSON = $0 { return true }; return false }.count == 1, "tree does not add a second decode operation")

            let duplicate = try ParsedInput.parse(#"{"id":1,"id":2}"#)
            let duplicateRoot = TreeNode(value: duplicate.value, isJSON: true, decodeStrings: false)
            check(duplicateRoot.child(at: 0)?.id != duplicateRoot.child(at: 1)?.id, "duplicate tree keys have separate row identities")
            check(duplicateRoot.child(at: 0)?.inspectionTarget.snippet(language: .python).hasPrefix("# Duplicate key") == true, "tree duplicate keys explain ambiguity")
            check(duplicateRoot.child(at: 1)?.inspectionTarget.sourcePath == nil, "ambiguous tree value has no fabricated breadcrumb")

            let unicode = Value.dictionary([(.string("é"), .number("1")), (.string("e\u{301}"), .number("2"))])
            let unicodeRoot = TreeNode(value: unicode, isJSON: true, decodeStrings: false)
            check(unicodeRoot.child(at: 0)?.inspectionTarget.sourcePath != nil && unicodeRoot.child(at: 1)?.inspectionTarget.sourcePath != nil, "tree duplicate detection preserves exact Unicode key bytes")
            let empty = TreeNode(value: .dictionary([]), isJSON: false, decodeStrings: false)
            check(empty.isContainer && empty.childCount == 0 && empty.inspectionTarget.type == "Python dictionary", "empty tree dictionaries remain inspectable")
            let positional = TreeNode(value: .object("Thing", [.number("3")], []), isJSON: false, decodeStrings: false)
            check(positional.child(at: 0)?.inspectionTarget.sourcePath == nil, "tree positional constructor argument cannot invent an attribute")
            let tuple = TreeNode(value: .tuple([.null]), isJSON: false, decodeStrings: false)
            check(tuple.typeLabel == "Tuple" && tuple.child(at: 0)?.inspectionTarget.sourcePath == "response[0]", "tree handles Python tuples")
            let large = TreeNode(value: .array(Array(repeating: .number("0"), count: 10_000)), isJSON: true, decodeStrings: false)
            check(large.childCount == 10_000 && large.child(at: 9_999)?.inspectionTarget.sourcePath == "response[9999]", "tree accesses an individual large-array child without flattening descendants")
        } catch { check(false, "tree model fixtures parse: \(error)") }
    }
}
