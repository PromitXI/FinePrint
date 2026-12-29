import AppKit
import SwiftUI
import Combine
import UniformTypeIdentifiers


enum Theme: String, CaseIterable, Identifiable {
    case system = "System", light = "Light", dark = "Dark"
    var id: String { rawValue }
    var scheme: ColorScheme? { self == .system ? nil : self == .dark ? .dark : .light }
}

enum CleanPresentation: String, CaseIterable, Identifiable {
    case text = "Text", tree = "Tree"
    var id: String { rawValue }
}

final class Workspace: ObservableObject {
    @Published var input = ""
    @Published var output = ""
    @Published var parsed: ParsedInput?
    @Published var error: String?
    @Published var renderingError: String?
    @Published var jsonOutput = false { didSet { refreshOutput() } }
    @Published var decodeStrings = false { didSet { refreshOutput() } }
    @Published var indentation = 4 { didSet { refreshOutput() } }
    @Published var copied = false
    @Published var copiedInput = false
    @Published var copiedCode = false
    @Published var busy = false
    @Published var selected: InspectionTarget?
    @Published var inspectorExpanded = true
    @Published var responseVariable = "response" { didSet { copiedCode = false } }
    @Published var presentation = CleanPresentation.text { didSet { selected = nil; copiedCode = false } }
    @Published private(set) var documentRevision = 0
    @Published var language = CodeLanguage.python { didSet { copiedCode = false } }
    @Published var theme = Theme(rawValue: UserDefaults.standard.string(forKey: "FinePrint.theme") ?? "System") ?? .system {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "FinePrint.theme"); applyTheme() }
    }
    private var document: InspectedDocument?
    private var pending: DispatchWorkItem?
    private var generation = 0
    private let parserQueue = DispatchQueue(label: "app.fineprint.parser", qos: .userInitiated)
    var findInClean: (() -> Void)?
    var snippet: String { selected?.snippet(language: language, rootName: responseVariable) ?? "" }
    var selectedValueText: String { selected?.displayedValue ?? "" }
    var variableError: String? { language.responseVariableError(responseVariable) }
    var snippetError: String? { selected?.snippetError(language: language, rootName: responseVariable) ?? variableError }
    var canCopyCode: Bool { selected != nil && !busy && snippetError == nil }
    var selectedPath: String? { selected?.sourcePath(rootName: responseVariable, language: language) }
    var snippetHint: String {
        if let snippetError { return snippetError }
        if language.usesResponseVariable { return "\(responseVariable) is your parsed API response. Paths refer to original input; decoding adds json.loads / JSON.parse where needed." }
        return "Queries use JSON text with decoding off. Field dumps have direct root keys; named SDK objects use $fields. jq is a filter."
    }
    var conversionNote: String {
        if decodeStrings { return "Decoded JSON strings become values in Clean, copied output, and saved files." }
        if jsonOutput && parsed?.value.containsObject == true { return "JSON view adds $type and $fields metadata. Access code still addresses your original response." }
        let count = parsed?.value.embeddedJSONCount ?? 0
        if count > 0 { return "\(count) embedded JSON \(count == 1 ? "string" : "strings"). Enable decoding to select values inside." }
        return "Select a value or key in Clean to see how to access it below."
    }
    func applyTheme() { NSApp.appearance = theme == .system ? nil : NSAppearance(named: theme == .dark ? .darkAqua : .aqua) }
    func schedule() {
        generation += 1
        let version = generation
        pending?.cancel()
        copiedInput = false
        selected = nil; copiedCode = false
        documentRevision += 1
        let text = input
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parsed = nil; error = nil; output = ""; document = nil; renderingError = nil; busy = false
            return
        }
        busy = true
        let work = DispatchWorkItem { [weak self] in
            let result = Result { try ParsedInput.parse(text) }
            DispatchQueue.main.async {
                guard let self, self.generation == version else { return }
                self.busy = false
                switch result {
                case .success(let parsed): self.parsed = parsed; self.error = nil; self.refreshOutput()
                case .failure(let error): self.parsed = nil; self.error = String(describing: error); self.output = ""; self.document = nil; self.renderingError = nil
                }
            }
        }
        pending = work
        parserQueue.asyncAfter(deadline: .now() + 0.22, execute: work)
    }
    func refreshOutput() {
        copied = false; selected = nil; copiedCode = false
        documentRevision += 1
        guard let parsed else { output = ""; document = nil; return }
        do {
            let rendered = try DocumentRenderer(indent: indentation, json: jsonOutput || parsed.isJSON, decodeStrings: decodeStrings, sourceIsJSON: parsed.isJSON).render(parsed.value)
            document = rendered; output = rendered.text; renderingError = nil
        } catch { output = ""; document = nil; renderingError = error.localizedDescription }
    }
    func select(_ range: NSRange) {
        guard !busy else { return }
        selected = document?.target(at: range); copiedCode = false
    }
    func selectTree(_ target: InspectionTarget) {
        guard !busy else { return }
        selected = target; copiedCode = false
    }
    func paste() { guard let text = NSPasteboard.general.string(forType: .string) else { return }; input = text; schedule() }
    func example() { input = exampleInput; schedule() }
    func loadExample(_ text: String) { input = text; schedule() }
    func copy() {
        guard !output.isEmpty && !busy else { return }
        copyText(output); copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { self.copied = false }
    }
    func copyInput() {
        guard !input.isEmpty else { return }
        copyText(input); copiedInput = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { self.copiedInput = false }
    }
    func copyCode() {
        guard canCopyCode else { return }
        copyText(snippet); copiedCode = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { self.copiedCode = false }
    }
    private func copyText(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
    func save() {
        guard !output.isEmpty && !busy else { return }
        let panel = NSSavePanel()
        let isJSON = jsonOutput || parsed?.isJSON == true
        panel.allowedContentTypes = [isJSON ? .json : .plainText]
        panel.nameFieldStringValue = isJSON ? "clean.json" : "clean.txt"
        panel.begin { result in
            if result == .OK, let url = panel.url {
                do { try self.output.write(to: url, atomically: true, encoding: .utf8) }
                catch { NSAlert(error: error).runModal() }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Workspace()
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular); model.applyTheme(); buildMenu()
        let frame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 1000)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: min(1300, frame.width - 60), height: min(890, frame.height - 60)), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "FinePrint"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.backgroundColor = Palette.canvasNS
        window.contentView = NSHostingView(rootView: MainView(model: model))
        window.minSize = NSSize(width: 1080, height: 790); window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("FinePrint.MainWindow")
        if !window.setFrameUsingName("FinePrint.MainWindow") { window.center() }
        model.findInClean = { [weak self] in self?.findClean() }
        window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        useOriginalDockIcon()
        if CommandLine.arguments.contains("--demo") { model.example() }
        if CommandLine.arguments.contains("--field-dump-demo") { model.loadExample(fieldDumpExampleInput) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { window.makeKeyAndOrderFront(nil); return true }
    @objc func showWindow() { window.makeKeyAndOrderFront(nil) }
    @objc func focusMessy() { focus("Messy") }
    @objc func focusClean() { focus("Clean") }
    @objc func findClean() {
        model.presentation = .text
        showWindow()
        openFindWhenReady(attempts: 20)
    }
    private func openFindWhenReady(attempts: Int) {
        guard model.presentation == .text else { return }
        guard let view = textView(named: "Clean"), view.window != nil else {
            if attempts > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in self?.openFindWhenReady(attempts: attempts - 1) } }
            return
        }
        window.makeFirstResponder(view)
        let action = NSMenuItem(); action.tag = NSTextFinder.Action.showFindInterface.rawValue
        view.performFindPanelAction(action)
    }
    private func useOriginalDockIcon() {
        let image = Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage
        NSApp.applicationIconImage = image
        let view = NSImageView(frame: NSRect(origin: .zero, size: NSApp.dockTile.size))
        view.image = image; view.imageScaling = .scaleProportionallyUpOrDown; view.imageFrameStyle = .none
        NSApp.dockTile.contentView = view; NSApp.dockTile.display()
    }
    private func focus(_ label: String) {
        showWindow()
        if let view = textView(named: label) { window.makeFirstResponder(view) }
    }
    private func textView(named label: String) -> NSTextView? {
        func find(_ root: NSView) -> NSTextView? {
            if let text = root as? NSTextView, text.identifier?.rawValue == label { return text }
            for child in root.subviews { if let text = find(child) { return text } }
            return nil
        }
        return window.contentView.flatMap(find)
    }
    @objc func copyOutput() { model.copy() }
    @objc func copyCode() { model.copyCode() }
    @objc func saveOutput() { model.save() }
    @objc func showExample() { model.example() }
    @objc func format() { model.schedule(); focusClean() }
    @objc func toggleInspector() { model.inspectorExpanded.toggle() }
    @objc func systemTheme() { model.theme = .system }
    @objc func lightTheme() { model.theme = .light }
    @objc func darkTheme() { model.theme = .dark }
    @objc func about() { NSApp.orderFrontStandardAboutPanel(options: [.applicationName: "FinePrint", .applicationVersion: "2.9", .credits: NSAttributedString(string: "Messy → Clean. Find any value.\nWorks entirely on your Mac.")]) }
    private func buildMenu() {
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu { let menu = NSMenu(title: title); let item = NSMenuItem(title: title, action: nil, keyEquivalent: ""); item.submenu = menu; main.addItem(item); return menu }
        let app = submenu("FinePrint")
        add("About FinePrint", to: app, action: #selector(about)); app.addItem(.separator())
        add("Hide FinePrint", to: app, action: #selector(NSApplication.hide(_:)), key: "h", target: NSApp)
        app.addItem(.separator()); add("Quit FinePrint", to: app, action: #selector(NSApplication.terminate(_:)), key: "q", target: NSApp)
        let file = submenu("File")
        add("Load Example", to: file, action: #selector(showExample))
        add("Save Clean…", to: file, action: #selector(saveOutput), key: "s")
        add("Close Window", to: file, action: #selector(NSWindow.performClose(_:)), key: "w")
        let edit = submenu("Edit")
        add("Undo", to: edit, action: Selector(("undo:")), key: "z")
        let redo = add("Redo", to: edit, action: Selector(("redo:")), key: "z"); redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        add("Cut", to: edit, action: #selector(NSText.cut(_:)), key: "x")
        add("Copy", to: edit, action: #selector(NSText.copy(_:)), key: "c")
        add("Paste", to: edit, action: #selector(NSText.paste(_:)), key: "v")
        add("Select All", to: edit, action: #selector(NSText.selectAll(_:)), key: "a")
        add("Find in Clean…", to: edit, action: #selector(findClean), key: "f")
        edit.addItem(.separator())
        let copy = add("Copy Clean", to: edit, action: #selector(copyOutput), key: "c"); copy.keyEquivalentModifierMask = [.command, .shift]
        let code = add("Copy Access Code", to: edit, action: #selector(copyCode), key: "c"); code.keyEquivalentModifierMask = [.command, .option]
        let view = submenu("View")
        add("Focus Messy", to: view, action: #selector(focusMessy), key: "1")
        add("Focus Clean", to: view, action: #selector(focusClean), key: "2")
        add("Format", to: view, action: #selector(format), key: "\r")
        let inspector = add("Toggle Value Inspector", to: view, action: #selector(toggleInspector), key: "i")
        inspector.keyEquivalentModifierMask = [.command, .option]
        view.addItem(.separator())
        add("System Appearance", to: view, action: #selector(systemTheme))
        add("Light Mode", to: view, action: #selector(lightTheme))
        add("Dark Mode", to: view, action: #selector(darkTheme))
        NSApp.mainMenu = main
    }
    @discardableResult private func add(_ title: String, to menu: NSMenu, action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? (["cut:", "copy:", "paste:", "selectAll:", "undo:", "redo:", "performClose:"].contains(NSStringFromSelector(action)) ? nil : self)
        menu.addItem(item); return item
    }
}

#if !FINEPRINT_UI_TEST
@main struct FinePrint {
    static func main() {
        let app = NSApplication.shared; let delegate = AppDelegate(); app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
