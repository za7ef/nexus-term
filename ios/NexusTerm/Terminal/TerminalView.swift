// شاشة الطرفية: الأسطر، سطر الأوامر مع مؤشر وامض، والكيبورد (الظاهر على الشاشة أو كيبورد الجهاز).
import SwiftUI

struct TerminalView: View {
    @ObservedObject var engine = TerminalEngine.shared
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var focus = InputFocus.shared
    @FocusState private var fieldFocused: Bool
    @State private var cursorOn = true

    private let blink = Timer.publish(every: 0.55, on: .main, in: .common).autoconnect()

    var body: some View {
        let t = settings.theme
        VStack(spacing: 6) {
            Panel(title: tr("TERMINAL", "الطرفية"), trailing: engine.busy ? tr("RUNNING…", "قيد التنفيذ…") : tr("MAIN SHELL", "الجلسة الرئيسية")) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(engine.lines) { line in
                                // السطر العربي يُحاذى لليمين، والباقي لليسار مثل الطرفيات المعتادة
                                let rtl = startsRTL(line.text)
                                Text(line.text.isEmpty ? " " : line.text)
                                    .font(Mono.font(11, line.kind == .accent ? .bold : .regular))
                                    .foregroundStyle(color(for: line.kind))
                                    .multilineTextAlignment(rtl ? .trailing : .leading)
                                    .frame(maxWidth: .infinity, alignment: rtl ? .trailing : .leading)
                                    .transition(.opacity)
                                    .hudContextMenu {
                                        [HUDMenuItem(title: tr("Copy line", "نسخ السطر"), icon: "doc.on.doc") { UIPasteboard.general.string = line.text },
                                         HUDMenuItem(title: tr("Copy all output", "نسخ كل السجل"), icon: "doc.on.doc.fill") {
                                             UIPasteboard.general.string = engine.lines.map(\.text).joined(separator: "\n")
                                         }]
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
                .onTapGesture { if settings.systemKeyboard { fieldFocused = true } else if focus.fieldActive { focus.releaseField() } else if engine.keyboardHidden { engine.keyboardHidden = false } }
                // الطرفية من اليسار لليمين دائمًا (الأوامر والمسارات إنجليزية)، والأسطر العربية تُحاذى لليمين
                .environment(\.layoutDirection, .leftToRight)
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
            } else if !focus.fieldActive {
                if engine.keyboardHidden {
                    // طريقة واضحة لإرجاع الكيبورد: هذا الزر، أو لمس الطرفية
                    HStack {
                        Spacer()
                        Button { engine.keyboardHidden = false; SoundFX.shared.play(.keyboard, volume: 0.5) } label: {
                            Label(tr("Keyboard", "الكيبورد"), systemImage: "keyboard")
                        }
                        .buttonStyle(HUDButtonStyle())
                    }
                    .padding(.horizontal, 2)
                } else {
                    KeyboardView(engine: engine)
                        .padding(.horizontal, 2)
                }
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
