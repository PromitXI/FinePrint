import Foundation
import SwiftUI
import AppKit

private final class TreeExpansionState: ObservableObject {
    @Published var expanded: Set<String> = ["root"]
    @Published var selectedID: String?
}

/// A native hit target keeps disclosure and selection actions available to
/// keyboard navigation and macOS accessibility even on SwiftUI runtimes that
/// omit virtual Button children from their in-process AX hierarchy.
private struct TreeActionButton: NSViewRepresentable {
    let identifier: String
    let label: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    func makeCoordinator() -> Coordinator { Coordinator(action) }
    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "", target: context.coordinator, action: #selector(Coordinator.press))
        button.isBordered = false; button.isTransparent = true
        button.isEnabled = isEnabled
        button.focusRingType = .default
        button.identifier = NSUserInterfaceItemIdentifier(identifier)
        button.setAccessibilityIdentifier(identifier); button.setAccessibilityLabel(label)
        return button
    }
    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.action = action
        button.isEnabled = isEnabled
        button.identifier = NSUserInterfaceItemIdentifier(identifier)
        button.setAccessibilityIdentifier(identifier); button.setAccessibilityLabel(label)
    }
    final class Coordinator: NSObject {
        var action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func press() { action() }
    }
}

/// A source-oriented node. Children are created only when an expanded row
/// requests them, rather than materializing the full response as a second tree.
final class TreeNode: Identifiable {
    let id: String
    let label: String
    let value: Value
    let path: [AccessStep]
    let isJSON: Bool
    let wasDecoded: Bool
    private let decodeChildren: Bool

    init(id: String = "root", label: String = "response", value: Value,
         path: [AccessStep] = [], isJSON: Bool, decodeStrings: Bool) {
        self.id = id; self.label = label
        if decodeStrings, case .string(let string) = value, let decoded = Value.embedded(string) {
            self.value = decoded
            self.path = path + [.decodeJSON]
            self.isJSON = true
            self.wasDecoded = true
            // Match the text renderer: one decoding pass for an embedded value.
            self.decodeChildren = false
        } else {
            self.value = value; self.path = path; self.isJSON = isJSON
            self.wasDecoded = false; self.decodeChildren = decodeStrings
        }
    }

    var childCount: Int {
        switch value {
        case .array(let values), .tuple(let values): return values.count
        case .dictionary(let pairs): return pairs.count
        case .object(_, let args, let fields): return args.count + fields.count
        case .fields(let fields): return fields.count
        default: return 0
        }
    }
    var isContainer: Bool {
        switch value { case .array, .tuple, .dictionary, .object, .fields: return true; default: return false }
    }
    var typeLabel: String {
        switch value {
        case .dictionary: return isJSON ? "JSON object" : "Dictionary"
        case .array: return isJSON ? "JSON array" : "List"
        case .string(let string) where Value.embedded(string) != nil: return "JSON string"
        case .object: return "SDK object"
        case .fields: return "Model fields"
        default: return value.typeName(json: isJSON)
        }
    }
    var preview: String {
        switch value {
        case .array(let values): return "[\(values.count) \(values.count == 1 ? "item" : "items")]"
        case .tuple(let values): return "(\(values.count) \(values.count == 1 ? "item" : "items"))"
        case .dictionary(let pairs): return "{\(pairs.count) \(pairs.count == 1 ? "entry" : "entries")}"
        case .object(let name, let args, let fields):
            return name + " · \(args.count + fields.count) \(args.count + fields.count == 1 ? "field" : "fields")"
        case .fields(let fields): return "\(fields.count) fields"
        case .string(let string):
            let short = String(string.prefix(100))
            return PrettyPrinter(indent: 2, json: true, decodeStrings: false).quote(short + (string.count > 100 ? "…" : ""))
        case .number(let number): return number
        case .bool(let value): return isJSON ? (value ? "true" : "false") : (value ? "True" : "False")
        case .null: return isJSON ? "null" : "None"
        }
    }
    var inspectionTarget: InspectionTarget {
        let type: String
        switch value {
        case .dictionary: type = isJSON ? "JSON object (dictionary)" : "Python dictionary"
        case .array: type = isJSON ? "JSON array (list)" : "Python list"
        default: type = value.typeName(json: isJSON)
        }
        return InspectionTarget(range: NSRange(location: NSNotFound, length: 0), path: path,
                                type: type, preview: value.inspectionPreview, value: value, valueIsJSON: isJSON)
    }

    /// The ordinal component of the ID keeps duplicate keys and repeated values
    /// separate in the tree. Exact string bytes avoid Unicode-normalization
    /// collisions when deciding whether a source key is duplicated.
    private lazy var duplicateKeys: Set<Data> = {
        guard case .dictionary(let pairs) = value else { return [] }
        var counts: [Data: Int] = [:]
        for (key, _) in pairs {
            if case .string(let string) = key { counts[Data(string.utf8), default: 0] += 1 }
        }
        return Set(counts.compactMap { $0.value > 1 ? $0.key : nil })
    }()

    func child(at index: Int) -> TreeNode? {
        guard index >= 0 && index < childCount else { return nil }
        switch value {
        case .array(let values), .tuple(let values):
            return TreeNode(id: id + "/i\(index)", label: "[\(index)]", value: values[index],
                            path: path + [.index(index)], isJSON: isJSON, decodeStrings: decodeChildren)
        case .dictionary(let pairs):
            let (key, child) = pairs[index]
            let name = (try? PrettyPrinter(indent: 2, json: false, decodeStrings: false).render(key)) ?? "?"
            var childPath = path + [.key(key)]
            if case .string(let string) = key, duplicateKeys.contains(Data(string.utf8)) {
                let quoted = PrettyPrinter(indent: 2, json: true, decodeStrings: false).quote(string)
                childPath.append(.unavailable("Duplicate key " + quoted + ". Parsing keeps a single value; use unique keys before extracting this entry."))
            }
            return TreeNode(id: id + "/k\(index)", label: name.replacingOccurrences(of: "\n", with: " "), value: child,
                            path: childPath, isJSON: isJSON, decodeStrings: decodeChildren)
        case .object(_, let args, let fields):
            if index < args.count {
                return TreeNode(id: id + "/a\(index)", label: "argument \(index)", value: args[index],
                                path: path + [.unavailable("A constructor's positional arguments do not reveal the object's runtime attribute names.")],
                                isJSON: isJSON, decodeStrings: decodeChildren)
            }
            let fieldIndex = index - args.count
            let (name, child) = fields[fieldIndex]
            return TreeNode(id: id + "/f\(fieldIndex)", label: name, value: child,
                            path: path + [.attribute(name)], isJSON: isJSON, decodeStrings: decodeChildren)
        case .fields(let fields):
            let (name, child) = fields[index]
            return TreeNode(id: id + "/f\(index)", label: name, value: child,
                            path: path + [.field(name)], isJSON: false, decodeStrings: decodeChildren)
        default: return nil
        }
    }
}

struct TreeView: View {
    let value: Value
    let isJSON: Bool
    let decodeStrings: Bool
    var rootName = "response"
    let onSelect: (InspectionTarget) -> Void
    @StateObject private var state = TreeExpansionState()

    var body: some View {
        let root = TreeNode(label: rootName.isEmpty ? "response" : rootName, value: value,
                            isJSON: isJSON, decodeStrings: decodeStrings)
        GeometryReader { geometry in
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    TreeRow(node: root, depth: 0, state: state, onSelect: onSelect)
                }
                .padding(.vertical, 10).padding(.horizontal, 8)
                .frame(minWidth: geometry.size.width, alignment: .leading)
            }
            .background(Palette.panel)
        }
        .accessibilityIdentifier("CleanTree")
    }
}

private struct TreeRow: View {
    let node: TreeNode
    let depth: Int
    @ObservedObject var state: TreeExpansionState
    let onSelect: (InspectionTarget) -> Void
    private var isExpanded: Bool { state.expanded.contains(node.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 0) {
                if node.childCount > 0 {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.secondary)
                            .frame(width: 23, height: 29).contentShape(Rectangle())
                    .overlay(TreeActionButton(identifier: "TreeDisclosure." + node.id,
                                              label: (isExpanded ? "Collapse " : "Expand ") + node.label) {
                        if isExpanded { state.expanded.remove(node.id) } else { state.expanded.insert(node.id) }
                    })
                    .help(isExpanded ? "Collapse \(node.label)" : "Expand \(node.label)")
                    .accessibilityLabel((isExpanded ? "Collapse " : "Expand ") + node.label)
                    .accessibilityIdentifier("TreeDisclosure." + node.id)
                } else {
                    Color.clear.frame(width: 23, height: 29)
                }
                    HStack(spacing: 9) {
                        Text(node.label).font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Palette.cyan).lineLimit(1)
                        Text(node.preview).font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(previewColor).lineLimit(1)
                        if node.wasDecoded {
                            Text("decoded").font(.system(size: 8.5, weight: .medium)).foregroundStyle(Palette.accent)
                                .padding(.horizontal, 5).padding(.vertical, 2).background(Palette.accent.opacity(0.08), in: Capsule())
                        }
                        Spacer(minLength: 12)
                        Text(node.typeLabel).font(.system(size: 9.5)).foregroundStyle(Palette.secondary)
                    }
                    .padding(.trailing, 9).frame(minHeight: 29).contentShape(Rectangle())
                .overlay(TreeActionButton(identifier: "TreeSelect." + node.id,
                                          label: "Select " + node.label) {
                    state.selectedID = node.id
                    onSelect(node.inspectionTarget)
                })
                .help("Select \(node.label) to get its access code")
                .accessibilityIdentifier("TreeSelect." + node.id)
            }
            .padding(.leading, CGFloat(depth) * 17)
            .background(state.selectedID == node.id ? Palette.accent.opacity(0.095) : .clear, in: RoundedRectangle(cornerRadius: 6))
            if isExpanded && node.childCount > 0 {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(0..<node.childCount, id: \.self) { index in
                        if let child = node.child(at: index) {
                            TreeRow(node: child, depth: depth + 1, state: state, onSelect: onSelect)
                        }
                    }
                }
            }
        }
    }
    private var previewColor: Color {
        switch node.value {
        case .string: return Palette.green
        case .number, .bool, .null: return Palette.purple
        default: return Palette.secondary
        }
    }
}
