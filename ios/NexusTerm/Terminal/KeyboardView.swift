// الكيبورد الظاهر على الشاشة بنمط eDEX-UI: مفاتيح بإطار متوهج تومض عند الضغط، مع Shift وCaps وTab والسجل.
import SwiftUI

struct KeySpec: Identifiable {
    enum Action { case char(String, shifted: String), backspace, enter, tab, shift, caps, space, up, down, interrupt, clear }
    let id = UUID()
    let label: String
    let action: Action
    var weight: CGFloat = 1
}

struct KeyboardView: View {
    @ObservedObject var engine: TerminalEngine
    @EnvironmentObject private var settings: AppSettings
    @State private var shift = false
    @State private var caps = false

    private static func row(_ s: String, _ shifted: String) -> [KeySpec] {
        zip(s, shifted).map { KeySpec(label: String($0), action: .char(String($0), shifted: String($1))) }
    }

    private static let rows: [[KeySpec]] = {
        [
            KeyboardView.row("`1234567890-", "~!@#$%^&*()_") + [KeySpec(label: "⌫", action: .backspace, weight: 1.6)],
            [KeySpec(label: "TAB", action: .tab, weight: 1.5)] + KeyboardView.row("qwertyuiop/", "QWERTYUIOP?"),
            [KeySpec(label: "CAPS", action: .caps, weight: 1.7)] + KeyboardView.row("asdfghjkl;", "ASDFGHJKL:") + [KeySpec(label: "↵", action: .enter, weight: 1.6)],
            [KeySpec(label: "⇧", action: .shift, weight: 2)] + KeyboardView.row("zxcvbnm,.", "ZXCVBNM<>") + [KeySpec(label: "⇧", action: .shift, weight: 2)],
            [KeySpec(label: "^C", action: .interrupt, weight: 1.4),
             KeySpec(label: "CLR", action: .clear, weight: 1.4),
             KeySpec(label: "\"", action: .char("\"", shifted: "'")),
             KeySpec(label: "=", action: .char("=", shifted: "+")),
             KeySpec(label: "", action: .space, weight: 5),
             KeySpec(label: "|", action: .char("|", shifted: "\\")),
             KeySpec(label: "↑", action: .up, weight: 1.2),
             KeySpec(label: "↓", action: .down, weight: 1.2)],
        ]
    }()

    var body: some View {
        VStack(spacing: 4) {
            ForEach(Array(Self.rows.enumerated()), id: \.offset) { _, row in
                GeometryReader { geo in
                    let total = row.reduce(0) { $0 + $1.weight }
                    let spacing: CGFloat = 4
                    let avail = geo.size.width - spacing * CGFloat(row.count - 1)
                    HStack(spacing: spacing) {
                        ForEach(row) { key in
                            KeyButton(label: display(key), highlighted: isHighlighted(key)) { press(key) }
                                .frame(width: max(avail * key.weight / total, 10))
                        }
                    }
                }
                .frame(height: 34)
            }
        }
    }

    private func display(_ key: KeySpec) -> String {
        if case .char(let c, let s) = key.action {
            let upper = shift != caps
            if c.first?.isLetter == true { return upper ? s : c }
            return shift ? s : c
        }
        return key.label
    }

    private func isHighlighted(_ key: KeySpec) -> Bool {
        switch key.action {
        case .shift: return shift
        case .caps: return caps
        default: return false
        }
    }

    private func press(_ key: KeySpec) {
        SoundFX.shared.play(.stdin, volume: 0.45)
        SoundFX.shared.tap()
        switch key.action {
        case .char:
            engine.type(display(key))
            shift = false
        case .backspace: engine.backspace()
        case .enter: engine.submit()
        case .tab: engine.complete()
        case .shift: shift.toggle()
        case .caps: caps.toggle()
        case .space: engine.type(" ")
        case .up: engine.historyUp()
        case .down: engine.historyDown()
        case .interrupt: engine.interrupt()
        case .clear: engine.clear()
        }
    }
}

private struct KeyButton: View {
    let label: String
    let highlighted: Bool
    let action: () -> Void
    @EnvironmentObject private var settings: AppSettings
    @State private var pressed = false

    var body: some View {
        let t = settings.theme
        let lit = pressed || highlighted
        Text(label)
            .font(Mono.font(13, .medium))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(lit ? Color.black : t.accent)
            .background(lit ? t.accent : t.faint.opacity(0.6))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(t.accent.opacity(pressed ? 1 : 0.55), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .shadow(color: t.accent.opacity(pressed ? 0.9 : 0), radius: pressed ? 8 : 0)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !pressed {
                            pressed = true
                            action()
                        }
                    }
                    .onEnded { _ in
                        withAnimation(.easeOut(duration: 0.18)) { pressed = false }
                    }
            )
    }
}
