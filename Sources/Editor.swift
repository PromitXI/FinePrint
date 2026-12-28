import AppKit
import SwiftUI

final class LineNumberRuler: NSRulerView {
    private weak var editor: NSTextView?
    private var starts = [0]
    private var scrollObserver: NSObjectProtocol?
    override var isFlipped: Bool { true }
    init(scroll: NSScrollView, editor: NSTextView) {
        self.editor = editor
        super.init(scrollView: scroll, orientation: .verticalRuler)
        clientView = editor; ruleThickness = 44
        reservedThicknessForMarkers = 0; reservedThicknessForAccessoryView = 0
        scroll.contentView.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak self] _ in self?.needsDisplay = true }
        rebuild()
    }
    required init(coder: NSCoder) { fatalError("Not supported") }
    deinit { if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) } }
    func rebuild() {
        starts = [0]
        if let editor {
            for (offset, unit) in editor.string.utf16.enumerated() where unit == 10 { starts.append(offset + 1) }
        }
        ruleThickness = max(44, CGFloat(String(starts.count).count) * 7 + 22)
        needsDisplay = true
    }
    override func drawHashMarksAndLabels(in rect: NSRect) {
        Palette.panelNS.setFill(); bounds.fill()
        Palette.borderNS.withAlphaComponent(0.6).setFill()
        NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height).fill()
        guard let editor, let manager = editor.layoutManager, let container = editor.textContainer else { return }
        manager.ensureLayout(for: container)
        let origin = editor.textContainerOrigin
        let visible = editor.visibleRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphs = manager.glyphRange(forBoundingRect: visible, in: container)
        let characters = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var lower = 0, upper = starts.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if starts[middle] < characters.location { lower = middle + 1 } else { upper = middle }
        }
        let count = (editor.string as NSString).length
        for index in max(0, lower - 1)..<starts.count {
            let start = starts[index]
            let y: CGFloat
            if start < count {
                let glyph = manager.glyphIndexForCharacter(at: start)
                y = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + origin.y
            } else { y = manager.extraLineFragmentRect.minY + origin.y }
            let point = convert(NSPoint(x: 0, y: y), from: editor)
            if point.y > bounds.maxY + 20 { break }
            if point.y < bounds.minY - 20 { continue }
            let selected = editor.selectedRange().location
            let active = selected >= start && (index + 1 == starts.count || selected < starts[index + 1])
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: active ? Palette.accentNS : Palette.secondaryNS.withAlphaComponent(0.65)]
            let label = String(index + 1) as NSString
            let width = label.size(withAttributes: attributes).width
            label.draw(at: NSPoint(x: ruleThickness - width - 11, y: point.y + 2), withAttributes: attributes)
        }
    }
}

struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    let editable: Bool
    let highlight: Bool
    let onChange: () -> Void
    var onSelection: ((NSRange) -> Void)? = nil
    var label = "Code"
    @Environment(\.colorScheme) private var scheme
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = !editable
        scroll.autohidesScrollers = true; scroll.drawsBackground = true
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isEditable = editable; view.isSelectable = true; view.isRichText = false; view.allowsUndo = editable
        view.isAutomaticQuoteSubstitutionEnabled = false; view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false; view.isAutomaticSpellingCorrectionEnabled = false; view.isContinuousSpellCheckingEnabled = false
        view.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        view.textColor = Palette.textNS; view.backgroundColor = Palette.panelNS
        view.insertionPointColor = Palette.accentNS
        view.selectedTextAttributes = [.backgroundColor: Palette.accentNS.withAlphaComponent(0.23), .foregroundColor: Palette.textNS]
        view.textContainerInset = NSSize(width: 14, height: 17)
        let style = NSMutableParagraphStyle(); style.lineSpacing = 4
        view.defaultParagraphStyle = style
        view.typingAttributes = [.font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular), .foregroundColor: Palette.textNS, .paragraphStyle: style]
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.isVerticallyResizable = true; view.isHorizontallyResizable = !editable
        view.autoresizingMask = [.width]; view.textContainer?.widthTracksTextView = editable
        if !editable { view.textContainer?.containerSize = NSSize(width: 100_000, height: CGFloat.greatestFiniteMagnitude) }
        view.usesFindBar = true; view.isIncrementalSearchingEnabled = true
        view.delegate = context.coordinator
        view.identifier = NSUserInterfaceItemIdentifier(label); view.setAccessibilityLabel(label)
        if label == "Messy" || label == "Clean" {
            scroll.verticalRulerView = LineNumberRuler(scroll: scroll, editor: view)
            scroll.hasVerticalRuler = true; scroll.rulersVisible = true
        }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        let themeChanged = context.coordinator.scheme != scheme
        scroll.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        context.coordinator.scheme = scheme
        scroll.backgroundColor = label == "Access code" ? Palette.insetNS : Palette.panelNS
        view.backgroundColor = scroll.backgroundColor
        context.coordinator.suppressSelection = true
        defer { context.coordinator.suppressSelection = false }
        if view.string != text {
            let origin = scroll.contentView.bounds.origin
            view.string = text
            if highlight { colorize(view) }
            (scroll.verticalRulerView as? LineNumberRuler)?.rebuild()
            scroll.contentView.scroll(to: origin)
        } else if themeChanged && highlight { colorize(view) }
        if !highlight { view.textColor = Palette.textNS }
        scroll.verticalRulerView?.needsDisplay = true
    }
    private static let tokenRegex = try! NSRegularExpression(pattern: #""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|(?m:#.*$|//.*$)|\b(?:True|False|None|true|false|null|import|from|const|let|var)\b|(?<![\w])[-+]?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?|[A-Za-z_][A-Za-z_0-9.]*(?=\s*[=(])"#)
    private func colorize(_ view: NSTextView) {
        guard let storage = view.textStorage else { return }
        let range = NSRange(location: 0, length: storage.length)
        let style = NSMutableParagraphStyle(); style.lineSpacing = 4
        storage.beginEditing()
        storage.setAttributes([.font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular), .foregroundColor: Palette.textNS, .paragraphStyle: style], range: range)
        let ns = view.string as NSString
        for match in Self.tokenRegex.matches(in: view.string, range: range) {
            let token = ns.substring(with: match.range)
            let color: NSColor
            if token.hasPrefix("#") || token.hasPrefix("//") { color = Palette.secondaryNS }
            else if token.hasPrefix("\"") || token.hasPrefix("'") {
                var next = NSMaxRange(match.range)
                while next < ns.length && (ns.character(at: next) == 32 || ns.character(at: next) == 9) { next += 1 }
                color = next < ns.length && ns.character(at: next) == 58 ? Palette.cyanNS : Palette.greenNS
            } else if ["True", "False", "None", "true", "false", "null"].contains(token) || token.first?.isNumber == true || token.first == "-" { color = Palette.purpleNS }
            else { color = Palette.accentNS }
            storage.addAttribute(.foregroundColor, value: color, range: match.range)
        }
        storage.endEditing()
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeEditor
        var suppressSelection = false
        var scheme: ColorScheme?
        init(_ parent: CodeEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard parent.editable, let view = notification.object as? NSTextView else { return }
            (view.enclosingScrollView?.verticalRulerView as? LineNumberRuler)?.rebuild()
            parent.text = view.string; parent.onChange()
        }
        func textViewDidChangeSelection(_ notification: Notification) {
            if let view = notification.object as? NSTextView { view.enclosingScrollView?.verticalRulerView?.needsDisplay = true }
            guard !suppressSelection, !parent.editable, let view = notification.object as? NSTextView else { return }
            let selection = view.selectedRange(), content = view.string
            DispatchQueue.main.async { [weak self] in
                guard let self, self.parent.text == content else { return }
                self.parent.onSelection?(selection)
            }
        }
    }
}
