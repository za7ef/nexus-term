// شاشة الطرفية: الأسطر، سطر الأوامر مع مؤشر وامض، والكيبورد (الظاهر على الشاشة أو كيبورد الجهاز).
import SwiftUI

struct TerminalView: View {
    @ObservedObject var engine = TerminalEngine.shared
    @EnvironmentObject private var settings: AppSettings
    var showKeyboard = true
    @FocusState private var fieldFocused: Bool
    @State private var cursorOn = true

    private let blink = Timer.publish(every: 0.55, on: .main, in: .common).autoconnect()

    var body: some View {
        let t = settings.theme
        VStack(spacing: 6) {
            Panel(title: "TERMINAL", trailing: engine.busy ? "RUNNING…" : "MAIN SHELL") {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(engine.lines) { line in
                                Text(line.text.isEmpty ? " " : line.text)
                                    .font(Mono.font(11, line.kind == .accent ? .bold : .regular))
                                    .foregroundStyle(color(for: line.kind))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .transition(.opacity)
                                    .contextMenu {
                                        Button { UIPasteboard.general.string = line.text } label: { Label("نسخ السطر", systemImage: "doc.on.doc") }
                                        Button { UIPasteboard.general.string = engine.lines.map(\.text).joined(separator: "\n") } label: { Label("نسخ كل السجل", systemImage: "doc.on.doc.fill") }
                                    }
                            }
                            promptLine.id("prompt")
                        }
                    }
                    .onChange(of: engine.lines.count) { _, _ in
                        proxy.scrollTo("prompt", anchor: .bottom)
                    }
                    .onChange(of: engine.input) { _, _ in
                        proxy.scrollTo("prompt", anchor: .bottom)
                    }
                    .onAppear { proxy.scrollTo("prompt", anchor: .bottom) }
                }
                .contentShape(Rectangle())
                .onTapGesture { if settings.systemKeyboard { fieldFocused = true } }
            }

            if settings.systemKeyboard {
                // كيبورد الجهاز: حقل مخفي يستقبل الكتابة ويمرّرها للطرفية
                TextField("", text: $engine.input)
                    .focused($fieldFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.return)
                    .onSubmit {
                        engine.submit()
                        fieldFocused = true
                    }
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .onAppear { fieldFocused = true }
            } else if showKeyboard {
                KeyboardView(engine: engine)
                    .padding(.horizontal, 2)
            }
        }
        .onReceive(blink) { _ in cursorOn.toggle() }
        .onAppear { engine.boot() }
        .foregroundStyle(t.accent)
    }

    private var promptLine: some View {
        let t = settings.theme
        return (Text(engine.prompt + " ").foregroundColor(t.accent).bold()
                + Text(engine.input).foregroundColor(t.accent)
                + Text(cursorOn ? "█" : " ").foregroundColor(t.accent))
            .font(Mono.font(11))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func color(for kind: TermLine.Kind) -> Color {
        let t = settings.theme
        switch kind {
        case .input: return t.accent.opacity(0.85)
        case .output: return t.accent
        case .error: return Color(red: 1, green: 0.35, blue: 0.35)
        case .system: return t.accent.opacity(0.55)
        case .accent: return t.accent
        }
    }
}
