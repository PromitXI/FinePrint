import AppKit
import Foundation

final class UITestRun {
    let delegate = AppDelegate()
    let reportURL: URL = {
        let folder = ProcessInfo.processInfo.environment["FINEPRINT_UI_TEST_OUTPUT"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory.appendingPathComponent("FinePrint-UI-Checks")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("fineprint-ui-check.txt")
    }()
    let oldTheme = UserDefaults.standard.string(forKey: "FinePrint.theme")
    var lines: [String] = []
    func element(_ identifier: String) -> NSObject? {
        var visited = Set<ObjectIdentifier>()
        var fallback: NSObject?
        func objectValue(_ object: NSObject, _ name: String) -> AnyObject? {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { return nil }
            return object.perform(selector)?.takeUnretainedValue()
        }
        func find(_ object: Any, depth: Int) -> NSObject? {
            guard depth < 80, let accessible = object as? NSObject,
                  visited.insert(ObjectIdentifier(accessible)).inserted else { return nil }
            let matchesView = (accessible as? NSView)?.identifier?.rawValue == identifier
            let matchesAX = objectValue(accessible, "accessibilityIdentifier") as? String == identifier
            if matchesView || matchesAX {
                if let button = accessible as? NSButton { return button }
                fallback = accessible
            }
            var children: [Any] = []
            for name in ["accessibilityChildren", "accessibilityChildrenInNavigationOrder", "accessibilityVisibleChildren"] {
                if let values = objectValue(accessible, name) as? [Any] { children.append(contentsOf: values) }
            }
            if let window = accessible as? NSWindow, let content = window.contentView { children.append(content) }
            if let view = accessible as? NSView { children.append(contentsOf: view.subviews) }
            for child in children { if let match = find(child, depth: depth + 1) { return match } }
            return nil
        }
        return find(delegate.window!, depth: 0) ?? fallback
    }
    func press(_ identifier: String) {
        guard let button = element(identifier) else { check(false, "find accessible button " + identifier); return }
        if let nativeButton = button as? NSButton {
            nativeButton.performClick(nil)
            check(true, "press native tree button " + identifier)
            return
        }
        let selector = NSSelectorFromString("accessibilityPerformPress")
        if button.responds(to: selector), let implementation = button.method(for: selector) {
            typealias Press = @convention(c) (AnyObject, Selector) -> Bool
            let action = unsafeBitCast(implementation, to: Press.self)
            if action(button, selector) { check(true, "press accessible button " + identifier); return }
        }
        let legacy = NSSelectorFromString("accessibilityPerformAction:")
        guard button.responds(to: legacy), let implementation = button.method(for: legacy) else { check(false, "accessible button has no working press action " + identifier); return }
        typealias Action = @convention(c) (AnyObject, Selector, NSString) -> Void
        let action = unsafeBitCast(implementation, to: Action.self)
        action(button, legacy, "AXPress")
        check(true, "press legacy accessible button " + identifier)
    }
    func check(_ condition: Bool, _ message: String) {
        lines.append("\(condition ? "PASS" : "FAIL"): \(message)")
        if !condition { finish(success: false) }
    }
    func editor(_ label: String) -> NSTextView? {
        func find(_ root: NSView) -> NSTextView? {
            if let view = root as? NSTextView, view.identifier?.rawValue == label { return view }
            for child in root.subviews { if let view = find(child) { return view } }
            return nil
        }
        guard let root = delegate.window?.contentView else { return nil }
        return find(root)
    }
    func start() {
        TreeModelTests.run(check: check)
        check(delegate.window != nil, "main window exists")
        check(NSApp.windows.filter { $0.isVisible && $0.title.hasPrefix("FinePrint") }.count == 1, "one visible app window")
        check(editor("Messy") != nil && editor("Clean") != nil && editor("Access code") != nil, "split editors and code text box exist")
        check(NSApp.dockTile.contentView is NSImageView, "original artwork is used directly by the Dock")
        check(editor("Messy")?.enclosingScrollView?.verticalRulerView is LineNumberRuler, "Messy has a line-number gutter")
        check(editor("Clean")?.enclosingScrollView?.verticalRulerView is LineNumberRuler, "Clean has a line-number gutter")
        let source = #"{"emoji":"🎉","data":{"items":[{"value":"same"},{"value":"same","x":42}]}}"#
        let view = editor("Messy")!
        delegate.window.makeFirstResponder(view)
        view.insertText(source, replacementRange: NSRange(location: 0, length: view.string.utf16.count))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self.checkSelection() }
    }
    func checkSelection() {
        check(delegate.model.parsed?.isJSON == true, "editing Messy detects JSON")
        let clean = editor("Clean")!
        check(clean.string == delegate.model.output && !clean.string.isEmpty, "Clean updates from native text editing")
        let range = (clean.string as NSString).range(of: "same", options: .backwards)
        let color = clean.textStorage?.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor
        check(color != nil && color != NSColor.labelColor, "syntax color survives editor updates")
        delegate.window.makeFirstResponder(clean); clean.setSelectedRange(range)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            self.check(self.delegate.model.snippet == #"value = response["data"]["items"][1]["value"]"#, "native selection generates exact duplicate-value path")
            self.check(self.editor("Access code")?.string == self.delegate.model.snippet, "access code appears in native code text box")
            self.delegate.model.language = .javascript
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.check(self.editor("Access code")?.string == #"const value = response["data"]["items"][1]["value"];"#, "language switch updates code text box")
                self.delegate.model.language = .python
                self.delegate.model.input = exampleInput
                self.delegate.model.decodeStrings = true
                self.delegate.model.schedule()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.checkEmbedded() }
            }
        }
    }
    func checkEmbedded() {
        check(delegate.model.selected == nil, "input change clears old selection")
        let clean = editor("Clean")!
        clean.setSelectedRange((clean.string as NSString).range(of: "A102"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            self.check(self.delegate.model.snippet == "import json\n\nvalue = json.loads(response[0].arguments)[\"order_id\"]", "decoded SDK JSON value produces json.loads access code")
            self.delegate.model.theme = .dark
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.checkDark() }
        }
    }
    func checkDark() {
        check(editor("Clean")?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, "dark mode reaches native editor")
        let code = editor("Access code")!
        let color = code.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        check(color == Palette.accentNS, "access code uses Dracula syntax colors")
        capture("fineprint-dark.png")
        delegate.model.theme = .light
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.check(self.editor("Clean")?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua, "light mode reaches native editor")
            self.capture("fineprint-light.png")
            self.checkTreeFeatures()
        }
    }
    func checkTreeFeatures() {
        delegate.model.loadExample(#"{"data":{"items":[{"x":41},{"x":42}]}}"#)
        delegate.model.decodeStrings = false
        delegate.model.presentation = .tree
        delegate.model.responseVariable = "api_result"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            self.check(self.editor("Clean") == nil, "Tree replaces the text editor")
            self.capture("fineprint-tree-debug.png")
            self.press("TreeDisclosure.root/k0")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.press("TreeDisclosure.root/k0/k0")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    self.press("TreeDisclosure.root/k0/k0/i1")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        self.press("TreeSelect.root/k0/k0/i1/k0")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.checkTreeSelection() }
                    }
                }
            }
        }
    }
    func checkTreeSelection() {
        check(delegate.model.snippet == #"value = api_result["data"]["items"][1]["x"]"#, "tree leaf selection uses edited response variable")
        check(editor("Access code")?.string == delegate.model.snippet, "tree selection updates the code text box")
        delegate.model.responseVariable = "payload"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            self.check(self.editor("Access code")?.string == #"value = payload["data"]["items"][1]["x"]"#, "variable edits update displayed code immediately")
            self.delegate.model.responseVariable = "bad-name"
            self.check(self.delegate.model.variableError != nil && !self.delegate.model.canCopyCode, "invalid variables disable Copy code")
            self.delegate.model.language = .jsonPath
            self.check(self.delegate.model.snippet == #"$["data"]["items"][1]["x"]"#, "JSONPath uses its own root")
            self.check(self.delegate.model.canCopyCode, "JSONPath ignores invalid programming variable names")
            self.delegate.model.language = .jq
            self.check(self.delegate.model.snippet == #".["data"]["items"][1]["x"]"#, "jq filter reaches the selected tree value")
            self.delegate.model.theme = .dark
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                self.capture("fineprint-tree.png")
                self.press("TreeDisclosure.root/k0")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    self.check(self.element("TreeSelect.root/k0/k0/i1/k0") == nil, "collapsing a branch removes its descendant rows")
                    self.delegate.model.language = .python
                    self.delegate.model.responseVariable = "response"
                    self.checkDottedKeys()
                }
            }
        }
    }
    func checkDottedKeys() {
        delegate.model.presentation = .text
        delegate.model.loadExample(#"{"user.name":"literal key value","user":{"name":"nested value"}}"#)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let clean = self.editor("Clean")!
            clean.setSelectedRange((clean.string as NSString).range(of: "literal key value"))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                self.check(self.delegate.model.snippet == #"value = response["user.name"]"#, "literal dotted key selects one path step")
                self.check(self.editor("Selected value")?.string == #""literal key value""#, "literal dotted key value appears beside snippet")
                self.capture("fineprint-literal-key.png")
                clean.setSelectedRange((clean.string as NSString).range(of: "nested value"))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    self.check(self.delegate.model.snippet == #"value = response["user"]["name"]"#, "nested key selects two path steps")
                    self.check(self.editor("Selected value")?.string == #""nested value""#, "nested selection replaces displayed value")
                    self.delegate.model.language = .jsonPath
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        self.check(self.editor("Selected value")?.string == #""nested value""#, "language switch keeps selected value")
                        self.delegate.model.presentation = .tree
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            self.press("TreeDisclosure.root/k1")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                self.press("TreeSelect.root/k1/k0")
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                    self.check(self.delegate.model.snippet == #"$["user"]["name"]"#, "tree dotted-key fixture keeps nested JSONPath")
                                    self.check(self.editor("Selected value")?.string == #""nested value""#, "tree selection displays value beside query")
                                    self.capture("fineprint-nested-key.png")
                                    self.delegate.model.language = .python
                                    self.checkFieldDump()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    func scrollFieldTree() {
        func find(_ root: NSView) -> NSScrollView? {
            if let scroll = root as? NSScrollView, let document = scroll.documentView, !(document is NSTextView) { return scroll }
            for child in root.subviews { if let scroll = find(child) { return scroll } }
            return nil
        }
        guard let root = delegate.window.contentView, let scroll = find(root), let document = scroll.documentView else { return }
        let y = min(CGFloat(300), max(0, document.frame.height - scroll.contentView.bounds.height))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
    func checkFieldDump() {
        delegate.model.presentation = .text
        delegate.model.jsonOutput = false
        delegate.model.loadExample(fieldDumpExampleInput)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            self.check(self.delegate.model.parsed?.label == "Python field=value output", "field dump format detected in native UI")
            let clean = self.editor("Clean")!
            self.check(clean.string.hasPrefix("name=\"orders\"\ntitle=None"), "field dump is formatted on separate lines")
            clean.setSelectedRange((clean.string as NSString).range(of: "get_order_status"))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                self.check(self.delegate.model.snippet == "value = response.tools[0].name", "field dump nested Tool path in text")
                self.check(self.editor("Selected value")?.string == "\"get_order_status\"", "nested Tool value displayed")
                self.capture("fineprint-field-dump.png")
                self.delegate.model.presentation = .tree
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    self.scrollFieldTree()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    self.press("TreeDisclosure.root/f10")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        self.scrollFieldTree()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        self.press("TreeDisclosure.root/f10/i0")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            self.scrollFieldTree()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            self.press("TreeSelect.root/f10/i0/f0")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                self.check(self.delegate.model.snippet == "value = response.tools[0].name", "field dump tree preserves attribute access")
                                self.delegate.model.language = .jq
                                self.check(self.delegate.model.snippet == #".["tools"][0]["$fields"]["name"]"#, "jq field dump uses direct root plus named Tool wrapper")
                                self.capture("fineprint-field-tree.png")
                                self.delegate.model.language = .python
                                self.checkFindAndErrors()
                            }
                            }
                        }
                        }
                    }
                    }
                }
            }
        }
    }
    func checkFindAndErrors() {
        delegate.findClean()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            self.check(self.editor("Clean")?.enclosingScrollView?.isFindBarVisible == true, "Find opens the Clean search bar")
            let action = NSMenuItem(); action.tag = NSTextFinder.Action.hideFindInterface.rawValue
            self.editor("Clean")?.performFindPanelAction(action)
            self.delegate.model.loadExample("{'broken': [1, 2}")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.check(self.delegate.model.error != nil && self.delegate.model.output.isEmpty, "invalid input clears stale output")
                self.check(self.delegate.model.selected == nil && self.delegate.model.snippet.isEmpty, "invalid input clears access code")
                self.check(self.editor("Selected value")?.string.isEmpty == true, "invalid input clears selected value")
                self.delegate.model.loadExample("")
                self.check(self.delegate.model.error == nil && self.delegate.model.parsed == nil, "empty input returns to ready state")
                self.finish(success: true)
            }
        }
    }
    func capture(_ filename: String) {
        guard let root = delegate.window.contentView else { return }
        root.layoutSubtreeIfNeeded(); root.displayIfNeeded()
        guard let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return }
        root.cacheDisplay(in: root.bounds, to: bitmap)
        if let data = bitmap.representation(using: .png, properties: [:]) {
            try? data.write(to: reportURL.deletingLastPathComponent().appendingPathComponent(filename))
        }
    }
    func finish(success: Bool) {
        delegate.model.theme = Theme(rawValue: oldTheme ?? "System") ?? .system
        if oldTheme == nil { UserDefaults.standard.removeObject(forKey: "FinePrint.theme") }
        lines.append(success ? "Native UI integration checks passed." : "Native UI integration check failed.")
        try? lines.joined(separator: "\n").write(to: reportURL, atomically: true, encoding: .utf8)
        exit(success ? 0 : 1)
    }
}

@main struct UIIntegrationTests {
    static func main() {
        let app = NSApplication.shared
        app.applicationIconImage = NSImage(contentsOfFile: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("AppIcon.icns").path)
        let run = UITestRun(); app.delegate = run.delegate
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { run.start() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 35) { run.check(false, "UI test timed out") }
        withExtendedLifetime(run) { app.run() }
    }
}
