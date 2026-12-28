import AppKit
import SwiftUI

enum Palette {
    static func color(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    static func adaptive(_ name: String, dark: UInt32, light: UInt32) -> NSColor {
        NSColor(name: NSColor.Name(name)) { appearance in
            color(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        }
    }
    static let canvasNS = adaptive("FinePrint.canvas", dark: 0x21222C, light: 0xF5F5FA)
    static let panelNS = adaptive("FinePrint.panel", dark: 0x282A36, light: 0xFFFFFF)
    static let insetNS = adaptive("FinePrint.inset", dark: 0x242630, light: 0xFAFAFD)
    static let borderNS = adaptive("FinePrint.border", dark: 0x414452, light: 0xE1E2EB)
    static let textNS = adaptive("FinePrint.text", dark: 0xF8F8F2, light: 0x292B39)
    static let secondaryNS = adaptive("FinePrint.secondary", dark: 0xACB0C6, light: 0x6B7086)
    static let accentNS = adaptive("FinePrint.accent", dark: 0xFF79C6, light: 0xB32D77)
    static let controlAccentNS = adaptive("FinePrint.controlAccent", dark: 0x3DC878, light: 0x205DA8)
    static let onAccentNS = adaptive("FinePrint.onAccent", dark: 0x282A36, light: 0xFFFFFF)
    static let cyanNS = adaptive("FinePrint.cyan", dark: 0x8BE9FD, light: 0x226F8D)
    static let greenNS = adaptive("FinePrint.green", dark: 0x8BE9A3, light: 0x287B48)
    static let purpleNS = adaptive("FinePrint.purple", dark: 0xBD93F9, light: 0x7950B5)
    static let orangeNS = adaptive("FinePrint.orange", dark: 0xFFB86C, light: 0x965C18)
    static let canvas = Color(nsColor: canvasNS)
    static let panel = Color(nsColor: panelNS)
    static let inset = Color(nsColor: insetNS)
    static let border = Color(nsColor: borderNS)
    static let text = Color(nsColor: textNS)
    static let secondary = Color(nsColor: secondaryNS)
    static let accent = Color(nsColor: accentNS)
    static let controlAccent = Color(nsColor: controlAccentNS)
    static let cyan = Color(nsColor: cyanNS)
    static let green = Color(nsColor: greenNS)
    static let purple = Color(nsColor: purpleNS)
    static let orange = Color(nsColor: orangeNS)
}

struct ChoicePills<Choice: Hashable>: View {
    let choices: [(String, Choice)]
    @Binding var selection: Choice
    var body: some View {
        HStack(spacing: 3) {
            ForEach(choices.indices, id: \.self) { index in
                let choice = choices[index]
                Button { selection = choice.1 } label: {
                    Text(choice.0).font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .foregroundStyle(selection == choice.1 ? Color(nsColor: Palette.onAccentNS) : Palette.secondary)
                        .background(selection == choice.1 ? Palette.controlAccent : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(RoundedRectangle(cornerRadius: 7))
                }.buttonStyle(.plain).accessibilityAddTraits(selection == choice.1 ? .isSelected : [])
            }
        }.padding(3).background(Palette.inset, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.border.opacity(0.8)))
    }
}

struct ToolButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 12).frame(height: 32)
            .foregroundStyle(primary ? Color(nsColor: Palette.onAccentNS) : Palette.text)
            .background(primary ? Palette.controlAccent : Palette.panel, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(primary ? .clear : Palette.border))
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

extension View {
    func panelCard() -> some View {
        background(Palette.panel).clipShape(RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(Palette.border))
    }
}
