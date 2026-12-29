import AppKit
import SwiftUI

struct SmallLabel: View {
    let text: String
    var body: some View { Text(text).font(.system(size: 9, weight: .semibold)).tracking(1.3).foregroundStyle(Palette.secondary) }
}

struct MainView: View {
    @ObservedObject var model: Workspace
    var body: some View {
        VStack(spacing: 14) {
            header
            formatSection
            HSplitView {
                MessyPane(model: model).frame(minWidth: 330, idealWidth: 460, maxWidth: .infinity).padding(.trailing, 7)
                CleanPane(model: model).frame(minWidth: 460, idealWidth: 650, maxWidth: .infinity).padding(.leading, 7)
            }.frame(minHeight: 280)
            InspectorView(model: model)
            HStack(spacing: 7) {
                Image(systemName: "lock.shield").foregroundStyle(Palette.green)
                Text("Local & private")
                Text("·").foregroundStyle(Palette.secondary.opacity(0.5))
                Text("No uploads or automatic history")
                Spacer()
                if model.busy { Text("Formatting…").foregroundStyle(Palette.accent) }
                else { Circle().fill(model.error == nil ? Palette.green : Palette.orange).frame(width: 5, height: 5) }
                Text("\(model.input.count.formatted()) characters")
                Text("·")
                Text(model.output.isEmpty ? "Ready" : "\(model.output.components(separatedBy: "\n").count) clean lines")
            }.font(.system(size: 10)).foregroundStyle(Palette.secondary).monospacedDigit()
        }
        .padding(20).frame(minWidth: 1040, minHeight: 740)
        .foregroundStyle(Palette.text).background(Palette.canvas).tint(Palette.controlAccent)
        .preferredColorScheme(model.theme.scheme)
    }
    private var header: some View {
        HStack(spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 43, height: 43)
            VStack(alignment: .leading, spacing: 3) {
                Text("FinePrint").font(.system(size: 23, weight: .semibold, design: .rounded))
                Text("Make sense of every response.").font(.system(size: 11)).foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 20)
            ChoicePills(choices: Theme.allCases.map { ($0.rawValue, $0) }, selection: $model.theme).frame(width: 175)
                .help("Appearance follows your choice; System follows macOS")
            Divider().frame(height: 25).padding(.horizontal, 3)
            Menu {
                Button("SDK tool-call response", action: model.example)
                Button("Python field=value model output") { model.loadExample(fieldDumpExampleInput) }
                Button("JSON API response") { model.loadExample(#"{"data":{"orders":[{"id":"A102","status":"completed","customer":{"name":"Avery"},"items":[{"sku":"FP-01","quantity":2}]}]}}"#) }
                Button("Literal dotted key vs nested key") { model.loadExample(#"{"user.name":"literal key value","user":{"name":"nested value"}}"#) }
                Button("Python list of dictionaries") { model.loadExample("[{'id': 'A102', 'status': 'completed', 'items': [{'sku': 'FP-01', 'qty': 2}]}]") }
            } label: { Label("Examples", systemImage: "square.stack").font(.system(size: 11, weight: .medium)) }
                .menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 5)
            Button(action: model.paste) { Label("Paste", systemImage: "doc.on.clipboard") }.buttonStyle(ToolButtonStyle(primary: true))
            Button(action: model.copy) { Label(model.copied ? "Copied" : "Copy Clean", systemImage: model.copied ? "checkmark" : "doc.on.doc") }
                .buttonStyle(ToolButtonStyle()).disabled(model.output.isEmpty || model.busy)
            Button(action: model.save) { Image(systemName: "square.and.arrow.down") }
                .buttonStyle(ToolButtonStyle()).help("Save Clean · ⌘S").disabled(model.output.isEmpty || model.busy)
        }.frame(height: 48)
    }
    private var formatSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: model.error == nil ? "curlybraces" : "exclamationmark.triangle")
                    .font(.system(size: 21, weight: .medium)).foregroundStyle(model.error == nil ? Palette.cyan : Palette.orange)
                    .frame(width: 36, height: 36).background(Palette.cyan.opacity(0.075), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 5) {
                    SmallLabel(text: "INPUT FORMAT")
                    Text(model.busy ? "Detecting…" : model.parsed?.syntaxName ?? (model.error == nil ? "Ready for input" : "Incomplete input"))
                        .font(.system(size: 13, weight: .semibold))
                }.frame(minWidth: 148, alignment: .leading)
                Divider().frame(height: 28).padding(.horizontal, 4)
                VStack(alignment: .leading, spacing: 5) {
                    SmallLabel(text: "NESTED STRUCTURE")
                    Text(model.busy ? "Detecting…" : model.parsed?.structureSummary ?? (model.error ?? "JSON, Python dictionaries, and SDK outputs."))
                        .font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(Palette.purple)
                        .lineLimit(2).textSelection(.enabled).help(model.parsed?.detail ?? "")
                }
                Spacer(minLength: 0)
                if model.busy { ProgressView().controlSize(.small) }
                else if let parsed = model.parsed {
                    HStack(spacing: 6) {
                        Circle().fill(parsed.isJSON ? Palette.green : Palette.accent).frame(width: 5, height: 5)
                        Text(parsed.isJSON ? "JSON: Yes" : "JSON: No").font(.system(size: 11, weight: .semibold))
                    }.foregroundStyle(parsed.isJSON ? Palette.green : Palette.accent)
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .background((parsed.isJSON ? Palette.green : Palette.accent).opacity(0.08), in: Capsule())
                        .help("Classification describes the original input, even when Clean is converted to JSON.")
                }
            }
            if !model.busy, let embedded = model.parsed?.embeddedSummary {
                Rectangle().fill(Palette.border.opacity(0.65)).frame(height: 1)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    SmallLabel(text: "EMBEDDED JSON")
                    Text(embedded).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Palette.secondary)
                        .lineLimit(2).textSelection(.enabled).help(embedded)
                }
            }
        }.padding(14).panelCard()
    }
}

struct MessyPane: View {
    @ObservedObject var model: Workspace
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "text.alignleft").foregroundStyle(Palette.orange)
                Text("Messy").font(.system(size: 17, weight: .semibold, design: .rounded))
                Spacer()
                Button(action: model.copyInput) {
                    Label(model.copiedInput ? "Copied" : "Copy", systemImage: model.copiedInput ? "checkmark" : "doc.on.doc")
                }.buttonStyle(ToolButtonStyle()).disabled(model.input.isEmpty)
                    .help("Copy the full original input").accessibilityLabel("Copy Messy")
                Button { model.input = ""; model.schedule() } label: { Label("Clear", systemImage: "xmark.circle").font(.system(size: 11)) }
                    .buttonStyle(.plain).foregroundStyle(Palette.secondary).disabled(model.input.isEmpty)
            }.padding(.horizontal, 15).frame(height: 48)
            Rectangle().fill(Palette.border.opacity(0.7)).frame(height: 1)
            ZStack(alignment: .topLeading) {
                CodeEditor(text: $model.input, editable: true, highlight: false, onChange: model.schedule, label: "Messy")
                if model.input.isEmpty {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Paste something messy.").font(.system(size: 14, weight: .medium))
                        Text("JSON, Python dictionaries,\nor a tool-call response.").font(.system(size: 12, design: .monospaced)).lineSpacing(5)
                        Text("{\"hello\": \"world\"}").font(.system(size: 12, design: .monospaced)).foregroundStyle(Palette.cyan.opacity(0.6))
                    }.foregroundStyle(Palette.secondary).padding(.leading, 63).padding(.top, 24).allowsHitTesting(false)
                }
            }
            Rectangle().fill(Palette.border.opacity(0.7)).frame(height: 1)
            HStack(spacing: 6) {
                Circle().fill(Palette.green).frame(width: 4, height: 4)
                Text("Live formatting")
                Spacer()
                Text("⌘V to paste")
            }.font(.system(size: 10)).foregroundStyle(Palette.secondary).padding(.horizontal, 14).frame(height: 40)
        }.panelCard()
    }
}

struct CleanPane: View {
    @ObservedObject var model: Workspace
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "text.badge.checkmark").foregroundStyle(Palette.green)
                Text("Clean").font(.system(size: 17, weight: .semibold, design: .rounded))
                Spacer()
                Button(action: model.copy) {
                    Label(model.copied ? "Copied" : "Copy", systemImage: model.copied ? "checkmark" : "doc.on.doc")
                }.buttonStyle(ToolButtonStyle()).disabled(model.output.isEmpty || model.busy)
                    .help("Copy the full formatted output").accessibilityLabel("Copy Clean")
                Button { model.findInClean?() } label: { Image(systemName: "magnifyingglass").font(.system(size: 12)) }
                    .buttonStyle(.plain).foregroundStyle(Palette.secondary).help("Find in Clean · ⌘F")
                ChoicePills(choices: CleanPresentation.allCases.map { ($0.rawValue, $0) }, selection: $model.presentation).frame(width: 116)
            }.padding(.horizontal, 13).frame(height: 48)
            Rectangle().fill(Palette.border.opacity(0.7)).frame(height: 1)
            HStack(spacing: 10) {
                ChoicePills(choices: [("Formatted", false), ("JSON", true)], selection: $model.jsonOutput)
                    .frame(width: 151).disabled(model.presentation == .tree).opacity(model.presentation == .tree ? 0.4 : 1)
                Picker("Indentation", selection: $model.indentation) { Text("2 spaces").tag(2); Text("4 spaces").tag(4) }
                    .labelsHidden().frame(width: 87).controlSize(.small).disabled(model.presentation == .tree)
                Spacer()
                Text(model.presentation == .tree ? "Original structure" : "Select a key or value")
                    .font(.system(size: 9)).foregroundStyle(Palette.secondary).lineLimit(1)
            }.padding(.horizontal, 12).frame(height: 38)
            Rectangle().fill(Palette.border.opacity(0.5)).frame(height: 1)
            ZStack {
                if model.presentation == .tree, let parsed = model.parsed {
                    TreeView(value: parsed.value, isJSON: parsed.isJSON, decodeStrings: model.decodeStrings, rootName: model.responseVariable, onSelect: model.selectTree)
                        .id(model.documentRevision).disabled(model.busy)
                } else if model.presentation == .text {
                    CodeEditor(text: $model.output, editable: false, highlight: true, onChange: {}, onSelection: model.select, label: "Clean")
                }
                if model.parsed == nil || (model.presentation == .text && model.output.isEmpty) {
                    VStack(spacing: 14) {
                        Image(systemName: model.error != nil || model.renderingError != nil ? "exclamationmark.bubble" : "curlybraces")
                            .font(.system(size: 31, weight: .light)).foregroundStyle(Palette.accent.opacity(0.7))
                        Text(model.error != nil ? "Check the input in Messy." : model.renderingError != nil ? "Try the Formatted view." : "A little clarity, right here.")
                            .font(.system(size: 14, weight: .medium))
                        Text(model.renderingError ?? "Your structured response will appear here.\nSelect any value to see how to access it.")
                            .font(.system(size: 11)).foregroundStyle(Palette.secondary).multilineTextAlignment(.center).lineSpacing(4).frame(maxWidth: 320)
                    }.padding(24)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Rectangle().fill(Palette.border.opacity(0.7)).frame(height: 1)
            HStack(spacing: 11) {
                Button { model.decodeStrings.toggle() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: model.decodeStrings ? "checkmark.square.fill" : "square").foregroundStyle(model.decodeStrings ? Palette.controlAccent : Palette.secondary)
                        Text("Decode JSON strings")
                    }.font(.system(size: 10, weight: .medium))
                }.buttonStyle(.plain).accessibilityLabel("Decode JSON strings").accessibilityValue(model.decodeStrings ? "On" : "Off")
                Text(model.conversionNote).font(.system(size: 9.5)).foregroundStyle(Palette.secondary).lineLimit(2).help(model.conversionNote)
                Spacer(minLength: 0)
            }.padding(.horizontal, 13).frame(height: 40)
        }.panelCard()
    }
}

struct InspectorView: View {
    @ObservedObject var model: Workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button { model.inspectorExpanded.toggle() } label: {
                    HStack(spacing: 9) {
                        Image(systemName: model.inspectorExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.controlAccent)
                        Image(systemName: "chevron.left.forwardslash.chevron.right").foregroundStyle(Palette.accent)
                        Text("Get this value").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.text)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .help(model.inspectorExpanded ? "Collapse inspector · ⌥⌘I" : "Expand inspector · ⌥⌘I")
                    .accessibilityLabel(model.inspectorExpanded ? "Collapse value inspector" : "Expand value inspector")
                    .accessibilityValue(model.inspectorExpanded ? "Expanded" : "Collapsed")
                if let selected = model.selected {
                    Text(selected.type).font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.accent)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(Palette.accent.opacity(0.09), in: Capsule())
                }
                Spacer(minLength: 5)
                if model.inspectorExpanded {
                    ChoicePills(choices: CodeLanguage.allCases.map { ($0.rawValue, $0) }, selection: $model.language).frame(width: 294)
                    Button(action: model.copyCode) { Label(model.copiedCode ? "Copied" : "Copy code", systemImage: model.copiedCode ? "checkmark" : "doc.on.doc") }
                        .buttonStyle(ToolButtonStyle()).disabled(!model.canCopyCode)
                } else {
                    Text("Show snippet & selected value").font(.system(size: 10)).foregroundStyle(Palette.secondary)
                }
            }.frame(height: 32)
            if model.inspectorExpanded {
                HStack(spacing: 10) {
                    SmallLabel(text: model.language.usesResponseVariable ? "RESPONSE VARIABLE" : "QUERY ROOT")
                    if model.language.usesResponseVariable {
                        TextField("response", text: $model.responseVariable)
                            .textFieldStyle(.plain).font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.text)
                            .padding(.horizontal, 9).frame(width: 170, height: 27).background(Palette.inset, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(model.variableError == nil ? Palette.border : Palette.orange))
                            .accessibilityLabel("Response variable").accessibilityIdentifier("ResponseVariable")
                        if let error = model.variableError {
                            Label(error, systemImage: "exclamationmark.circle").font(.system(size: 10)).foregroundStyle(Palette.orange).lineLimit(1).help(error)
                        } else {
                            Text("Your parsed response object").font(.system(size: 10)).foregroundStyle(Palette.secondary)
                        }
                    } else {
                        Text(model.language == .jsonPath ? "$" : ".").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(Palette.cyan)
                        Text("Independent of the response variable name").font(.system(size: 10)).foregroundStyle(Palette.secondary)
                    }
                    Spacer(minLength: 0)
                }.frame(height: 27)
                if let path = model.selectedPath {
                    HStack(spacing: 10) {
                        SmallLabel(text: model.language.usesResponseVariable ? "SOURCE PATH" : "QUERY")
                        Text(path).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Palette.cyan).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(path)
                    }.frame(height: 14)
                }
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        SmallLabel(text: "GENERATED SNIPPET")
                        ZStack(alignment: .topLeading) {
                            CodeEditor(text: .constant(model.snippet), editable: false, highlight: true, onChange: {}, label: "Access code")
                            if model.selected == nil {
                                Text("Select a key or value in Clean to reveal its access code.")
                                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.secondary)
                                    .padding(16).allowsHitTesting(false)
                            }
                        }.frame(height: 82).background(Palette.inset).clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Palette.border.opacity(0.7)))
                    }.frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 6) {
                        SmallLabel(text: "SELECTED VALUE")
                        ZStack(alignment: .topLeading) {
                            CodeEditor(text: .constant(model.selectedValueText), editable: false, highlight: true, onChange: {}, label: "Selected value")
                            if model.selected == nil {
                                Text("No value selected").font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.secondary)
                                    .padding(16).allowsHitTesting(false)
                            }
                        }.frame(height: 82).background(Palette.inset).clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Palette.border.opacity(0.7)))
                    }.frame(width: 255)
                }
                Text(model.snippetHint)
                    .font(.system(size: 10)).foregroundStyle(model.snippetError == nil ? Palette.secondary : Palette.orange).lineLimit(2)
                    .help("Python SDK object fields use attributes. JavaScript assumes equivalent objects and arrays. Generated metadata has no source field.")
            }
        }.padding(.horizontal, 14).padding(.vertical, model.inspectorExpanded ? 14 : 8).panelCard()
    }
}
