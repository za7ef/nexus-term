// كيبورد التطبيق بنمط eDEX-UI: مفاتيح بإطار متوهج تومض عند الضغط، بلغتين (إنجليزي وعربي).
// يعمل في وضعين: وضع الطرفية (يرسل الأوامر إلى محرك الطرفية)، ووضع الحقول (يكتب في الحقل النشط،
// ومنها حقول صفحات الويب داخل المتصفح).
import SwiftUI
import UIKit
import WebKit

struct KeySpec: Identifiable {
    enum Action { case char(String, shifted: String), backspace, enter, tab, shift, caps, space, up, down, left, right, interrupt, clear, language, dismiss }
    let id = UUID()
    let label: String
    let action: Action
    var weight: CGFloat = 1
}

/// حدث ضغطة مفتاح بعد تطبيق Shift وCaps.
enum KeyEvent { case text(String), backspace, enter, tab, up, down, left, right, interrupt, clear, dismiss }

struct KeyboardView: View {
    enum Mode { case terminal, field }
    let mode: Mode
    let onKey: (KeyEvent) -> Void
    @EnvironmentObject private var settings: AppSettings
    @AppStorage("keyboardArabic") private var arabic = false
    @State private var shift = false
    @State private var caps = false

    init(engine: TerminalEngine) {
        mode = .terminal
        onKey = { [weak engine] e in
            guard let engine else { return }
            switch e {
            case .text(let s): engine.type(s)
            case .backspace: engine.backspace()
            case .enter: engine.submit()
            case .tab: engine.complete()
            case .up: engine.historyUp()
            case .down: engine.historyDown()
            case .interrupt: engine.interrupt()
            case .clear: engine.clear()
            case .dismiss: engine.keyboardHidden = true
            case .left, .right: break
            }
        }
    }

    init(mode: Mode, onKey: @escaping (KeyEvent) -> Void) {
        self.mode = mode
        self.onKey = onKey
    }

    private static func row(_ s: [String], _ shifted: [String]) -> [KeySpec] {
        zip(s, shifted).map { KeySpec(label: $0, action: .char($0, shifted: $1)) }
    }

    private static func chars(_ s: String) -> [String] { s.map { String($0) } }

    private static let digits = row(chars("`1234567890-"), chars("~!@#$%^&*()_")) + [KeySpec(label: "⌫", action: .backspace, weight: 1.6)]

    private static let english: [[KeySpec]] = [
        digits,
        [KeySpec(label: "TAB", action: .tab, weight: 1.5)] + row(chars("qwertyuiop/"), chars("QWERTYUIOP?")),
        [KeySpec(label: "CAPS", action: .caps, weight: 1.7)] + row(chars("asdfghjkl;'"), chars("ASDFGHJKL:\"")) + [KeySpec(label: "↵", action: .enter, weight: 1.6)],
        [KeySpec(label: "⇧", action: .shift, weight: 2)] + row(chars("zxcvbnm,.="), chars("ZXCVBNM<>+")) + [KeySpec(label: "⇧", action: .shift, weight: 2)],
    ]

    // ترتيب كيبورد آبل العربي، وطبقة Shift فيها الحركات والهمزات وعلامات الترقيم.
    private static let arabicRows: [[KeySpec]] = [
        // الأرقام لاتينية لأن الأوامر والعناوين تُكتب بها
        row(chars("ذ1234567890-"), chars("ّ!@#$%^&*)(_")) + [KeySpec(label: "⌫", action: .backspace, weight: 1.6)],
        [KeySpec(label: "TAB", action: .tab, weight: 1.5)] + row(chars("ضصثقفغعهخحج"), ["َ", "ً", "ُ", "ٌ", "ِ", "ٍ", "ْ", "÷", "×", "؛", "/"]),
        [KeySpec(label: "CAPS", action: .caps, weight: 1.7)] + row(chars("شسيبلاتنمكط"), chars("ـ[]أإآ'\":؟\"")) + [KeySpec(label: "↵", action: .enter, weight: 1.6)],
        [KeySpec(label: "⇧", action: .shift, weight: 2)] + row(chars("ئءؤرىةوزظد"), chars("}{<>()«»,.")) + [KeySpec(label: "⇧", action: .shift, weight: 2)],
    ]

    private var bottomRow: [KeySpec] {
        let lang = KeySpec(label: arabic ? "EN" : "ع", action: .language, weight: 1.3)
        switch mode {
        case .terminal:
            return [KeySpec(label: "^C", action: .interrupt, weight: 1.3),
                    KeySpec(label: "CLR", action: .clear, weight: 1.3),
                    lang,
                    KeySpec(label: "", action: .space, weight: 5),
                    KeySpec(label: "|", action: .char("|", shifted: "\\")),
                    KeySpec(label: "↑", action: .up, weight: 1.2),
                    KeySpec(label: "↓", action: .down, weight: 1.2)]
        case .field:
            return [KeySpec(label: "/", action: .char("/", shifted: ":")),
                    lang,
                    KeySpec(label: arabic ? "،" : ",", action: .char(arabic ? "،" : ",", shifted: arabic ? "؟" : "?")),
                    KeySpec(label: "", action: .space, weight: 5),
                    KeySpec(label: ".", action: .char(".", shifted: "@")),
                    KeySpec(label: "←", action: .left, weight: 1.2),
                    KeySpec(label: "→", action: .right, weight: 1.2)]
        }
    }

    private var rows: [[KeySpec]] { (arabic ? Self.arabicRows : Self.english) + [bottomRow] }

    var body: some View {
        VStack(spacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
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
            // صف صغير أسفل الكيبورد: زر الإخفاء في الزاوية
            HStack {
                Spacer()
                Button { press(KeySpec(label: "", action: .dismiss)) } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 34, height: 16)
                }
                .buttonStyle(HUDButtonStyle())
                .accessibilityLabel(tr("Hide keyboard", "إخفاء الكيبورد"))
            }
            .frame(height: 26)
        }
        // ترتيب المفاتيح ثابت من اليسار لليمين مثل كيبورد الجهاز، حتى لو كانت لغة الواجهة عربية
        .environment(\.layoutDirection, .leftToRight)
    }

    private func display(_ key: KeySpec) -> String {
        if case .char(let c, let s) = key.action {
            if c.first?.isASCII == true && c.first?.isLetter == true { return (shift != caps) ? s : c }
            return (shift || (caps && arabic)) ? s : c
        }
        // أسماء المفاتيح الخاصة بلغة الواجهة
        switch key.action {
        case .tab: return tr("TAB", "⇥")
        case .caps: return tr("CAPS", "⇪")
        case .clear: return tr("CLR", "مسح")
        case .space: return settings.arabic ? "مسافة" : ""
        case .interrupt: return "^C"
        default: return key.label
        }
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
            onKey(.text(display(key)))
            shift = false
        case .backspace: onKey(.backspace)
        case .enter: onKey(.enter)
        case .tab: onKey(.tab)
        case .shift: shift.toggle()
        case .caps: caps.toggle()
        case .space: onKey(.text(" "))
        case .up: onKey(.up)
        case .down: onKey(.down)
        case .left: onKey(.left)
        case .right: onKey(.right)
        case .interrupt: onKey(.interrupt)
        case .clear: onKey(.clear)
        case .dismiss: onKey(.dismiss)
        case .language:
            arabic.toggle()
            shift = false
            caps = false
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
            .font(Mono.font(label.count > 3 ? 11 : 13, .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 2)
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

// MARK: - كيبورد التطبيق لكل الحقول

extension UIResponder {
    private static weak var captured: UIResponder?

    /// المستجيب النشط حاليًا (الحقل الذي فيه المؤشر)، ويشمل حقول صفحات الويب.
    static var current: UIResponder? {
        captured = nil
        UIApplication.shared.sendAction(#selector(nexusCaptureResponder), to: nil, from: nil, for: nil)
        return captured
    }

    @objc private func nexusCaptureResponder() { UIResponder.captured = self }
}

/// الكيبورد الذي يُركَّب مكان كيبورد الجهاز في أي حقل نصي.
final class AppKeyboardInputView: UIInputView {
    /// يُنشأ مرة واحدة عند بدء التطبيق (prepare)، وليس بشكل كسول داخل دوال UIKit:
    /// إنشاء UIInputView يجعل UIKit يسأل الحقل النشط عن inputAccessoryView، فإذا كان ذلك
    /// داخل تهيئة static let كسولة يحدث قفل متداخل في dispatch_once ويُغلق التطبيق.
    private(set) static var instance: AppKeyboardInputView?

    static func prepare() {
        guard instance == nil, Thread.isMainThread else { return }
        instance = AppKeyboardInputView()
    }

    /// هل كيبورد التطبيق مطلوب؟ لا يلمس الكيبورد نفسه، لاستخدامه داخل inputAccessoryView.
    static var wanted: Bool { !AppSettings.shared.systemKeyboard }
    static let height: CGFloat = 252   // 5 صفوف × 34 + 5 فواصل × 4 + صف الإخفاء 26 + هامش 16

    private let host: UIHostingController<AnyView>

    private init() {
        let settings = AppSettings.shared
        host = UIHostingController(rootView: AnyView(
            KeyboardView(mode: .field, onKey: AppKeyboardInputView.send)
                .padding(.horizontal, 2).padding(.vertical, 8)
                .environmentObject(settings)
        ))
        super.init(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: Self.height), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        autoresizingMask = [.flexibleWidth]
        backgroundColor = UIColor(settings.theme.background)
        host.view.backgroundColor = .clear
        // الكيبورد بارتفاع ثابت مثبّت أعلى المنطقة الآمنة، والمساحة تحته لمؤشر الهوم
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.view.topAnchor.constraint(equalTo: topAnchor),
            host.view.heightAnchor.constraint(equalToConstant: Self.height),
            host.view.bottomAnchor.constraint(lessThanOrEqualTo: safeAreaLayoutGuide.bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: CGSize {
        let bottom = window?.safeAreaInsets.bottom
            ?? UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.safeAreaInsets.bottom
            ?? 0
        return CGSize(width: UIView.noIntrinsicMetric, height: Self.height + bottom)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        invalidateIntrinsicContentSize()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        backgroundColor = UIColor(AppSettings.shared.theme.background)
    }

    /// كيبورد الحقول، أو nil عند اختيار كيبورد الجهاز من الإعدادات.
    static var active: UIView? { wanted ? instance : nil }

    /// الحقل الذي يستقبل الكتابة.
    /// في صفحات الويب يكون المستجيب الأول WKContentView، لكنه يرفض الأوامر غير المعروفة في canPerformAction،
    /// فحيلة sendAction(to: nil) تتخطاه وتصل إلى WKWebView (الذي لا يكتب). لذلك يُحفظ WKContentView نفسه
    /// لحظة طلبه لكيبورد التطبيق، ويُستخدم مباشرة ما دام هو المستجيب الأول.
    private static func target() -> UIResponder? {
        if let web = WebKeyboard.activeContent, web.isFirstResponder { return web }
        guard let r = UIResponder.current else { return nil }
        if r is UIKeyInput { return r }
        if let web = WebKeyboard.activeContent as? UIView, web.window != nil { return web }
        return r
    }

    private static func send(_ event: KeyEvent) {
        guard let responder = target() else { return }
        let input = responder as? UIKeyInput
        switch event {
        case .text(let s): input?.insertText(s)
        case .backspace: input?.deleteBackward()
        case .enter: input?.insertText("\n")
        case .tab: input?.insertText("\t")
        case .left, .right:
            guard let ti = responder as? UITextInput, let sel = ti.selectedTextRange else { return }
            let from = event == .left ? sel.start : sel.end
            if let p = ti.position(from: from, offset: event == .left ? -1 : 1) {
                ti.selectedTextRange = ti.textRange(from: p, to: p)
            }
        case .dismiss: responder.resignFirstResponder()
        case .up, .down, .interrupt, .clear: break
        }
    }
}

extension KeyEvent: Equatable {}

// MARK: - تركيب الكيبورد في صفحات الويب

enum WebKeyboard {
    /// يستبدل كيبورد الجهاز وشريط «Done» في حقول صفحات الويب بكيبورد التطبيق.
    ///
    /// النسخة 1.1 كانت تغيّر صنف الكائن (object_setClass) إلى صنف فرعي مُنشأ وقت التشغيل.
    /// هذا يتعارض مع آلية KVO التي تغيّر صنف الكائن نفسه داخليًا، وقد يسبب إغلاق التطبيق عند لمس حقل.
    /// الآن تُستبدل دالتا inputView وinputAccessoryView مرة واحدة في صنف WKContentView الأصلي
    /// مع الاحتفاظ بالتنفيذ الأصلي، دون تغيير صنف أي كائن.
    ///
    /// حماية من الإغلاق: قبل أول عرض للكيبورد في صفحة ويب يُحفظ علم «قيد التجربة»، ويُمسح عند ظهور
    /// الكيبورد فعلًا. إذا أُغلق التطبيق قبل ذلك يبقى العلم، فيُعطَّل كيبورد التطبيق في صفحات الويب
    /// عند التشغيل التالي ويظهر كيبورد الجهاز بدلًا منه.
    private static let pendingKey = "webKeyboardPending"
    static let disabledKey = "webKeyboardDisabled"
    private static var installed = false
    private static var verified = false
    private static var originalInput: IMP?
    private static var originalAccessory: IMP?
    /// آخر WKContentView طلب كيبورد التطبيق (مرجع ضعيف).
    static weak var activeContent: UIResponder?

    /// يُستدعى مرة عند بدء التطبيق.
    static func checkPreviousCrash() {
        let d = UserDefaults.standard
        if d.bool(forKey: pendingKey) {
            d.set(false, forKey: pendingKey)
            d.set(true, forKey: disabledKey)
        }
        verified = d.bool(forKey: "webKeyboardVerified")
        NotificationCenter.default.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { _ in
            if d.bool(forKey: pendingKey) {
                d.set(false, forKey: pendingKey)
                d.set(true, forKey: "webKeyboardVerified")
                verified = true
            }
        }
    }

    static var enabled: Bool { !UserDefaults.standard.bool(forKey: disabledKey) }

    static func install(in webView: WKWebView) {
        guard Thread.isMainThread, !installed, enabled else { return }
        guard let content = webView.scrollView.subviews.first(where: { NSStringFromClass(type(of: $0)).contains("WKContent") }) else { return }
        // الصنف الأصلي، وليس صنفًا وسيطًا أنشأته KVO
        var cls: AnyClass? = type(of: content)
        while let c = cls, NSStringFromClass(c) != "WKContentView" { cls = class_getSuperclass(c) }
        guard let target = cls else { return }
        let inputSel = #selector(getter: UIResponder.inputView)
        let accessorySel = #selector(getter: UIResponder.inputAccessoryView)
        guard let inputMethod = class_getInstanceMethod(target, inputSel),
              let accessoryMethod = class_getInstanceMethod(target, accessorySel) else { return }
        installed = true
        typealias Getter = @convention(c) (AnyObject, Selector) -> UIView?
        originalInput = method_getImplementation(inputMethod)
        originalAccessory = method_getImplementation(accessoryMethod)

        let inputBlock: @convention(block) (AnyObject) -> UIView? = { obj in
            if enabled, AppKeyboardInputView.wanted {
                // العلم يُحفظ قبل أي عمل، حتى يُعطَّل المسار في التشغيل التالي لو أُغلق التطبيق
                if !verified { UserDefaults.standard.set(true, forKey: pendingKey); UserDefaults.standard.synchronize() }
                if let v = AppKeyboardInputView.active {
                    activeContent = obj as? UIResponder
                    return v
                }
            }
            guard let imp = originalInput else { return nil }
            return unsafeBitCast(imp, to: Getter.self)(obj, inputSel)
        }
        let accessoryBlock: @convention(block) (AnyObject) -> UIView? = { obj in
            if enabled, AppKeyboardInputView.wanted, AppKeyboardInputView.instance != nil { return nil }
            guard let imp = originalAccessory else { return nil }
            return unsafeBitCast(imp, to: Getter.self)(obj, accessorySel)
        }
        // class_replaceMethod يضيف الدالة للصنف نفسه إذا كانت موروثة، ولا يمس الصنف الأب
        class_replaceMethod(target, inputSel, imp_implementationWithBlock(inputBlock), method_getTypeEncoding(inputMethod))
        class_replaceMethod(target, accessorySel, imp_implementationWithBlock(accessoryBlock), method_getTypeEncoding(accessoryMethod))
    }
}

// MARK: - حقل نصي بكيبورد التطبيق

final class AppUITextField: UITextField {
    override var inputView: UIView? {
        get { AppKeyboardInputView.active ?? super.inputView }
        set { super.inputView = newValue }
    }

    override var inputAccessoryView: UIView? {
        get { AppKeyboardInputView.wanted && AppKeyboardInputView.instance != nil ? nil : super.inputAccessoryView }
        set { super.inputAccessoryView = newValue }
    }

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        builder.remove(menu: .share)
        builder.remove(menu: .lookup)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if SandboxMenu.blocked(action) { return false }
        return super.canPerformAction(action, withSender: sender)
    }
}

/// بديل TextField يستخدم كيبورد التطبيق (أو كيبورد الجهاز إذا اختير في الإعدادات).
struct AppTextField: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String = ""
    var fontSize: CGFloat = 12
    var keyboardType: UIKeyboardType = .default
    var returnKey: UIReturnKeyType = .default
    var focused: Binding<Bool>? = nil
    var secure: Bool = false
    var onSubmit: () -> Void = {}

    @EnvironmentObject private var settings: AppSettings

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> AppUITextField {
        let f = AppUITextField()
        f.delegate = context.coordinator
        f.font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        f.autocorrectionType = .no
        f.autocapitalizationType = .none
        f.spellCheckingType = .no
        f.smartQuotesType = .no
        f.keyboardAppearance = .dark
        f.keyboardType = keyboardType
        f.returnKeyType = returnKey
        f.isSecureTextEntry = secure
        if secure { f.textContentType = .password }
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return f
    }

    func updateUIView(_ f: AppUITextField, context: Context) {
        context.coordinator.parent = self
        if f.text != text { f.text = text }
        let t = settings.theme
        f.textColor = UIColor(t.accent)
        f.tintColor = UIColor(t.accent)
        f.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: UIColor(t.dim)])
        if let focused {
            let want = focused.wrappedValue
            if want && !f.isFirstResponder {
                DispatchQueue.main.async { f.becomeFirstResponder() }
            } else if !want && f.isFirstResponder {
                DispatchQueue.main.async { f.resignFirstResponder() }
            }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: AppTextField
        init(_ parent: AppTextField) { self.parent = parent }

        @objc func changed(_ f: UITextField) { parent.text = f.text ?? "" }

        func textFieldDidBeginEditing(_ f: UITextField) {
            if let b = parent.focused, !b.wrappedValue { DispatchQueue.main.async { b.wrappedValue = true } }
        }

        func textFieldDidEndEditing(_ f: UITextField) {
            if let b = parent.focused, b.wrappedValue { DispatchQueue.main.async { b.wrappedValue = false } }
        }

        func textFieldShouldReturn(_ f: UITextField) -> Bool {
            parent.text = f.text ?? ""
            parent.onSubmit()
            return false
        }
    }
}
