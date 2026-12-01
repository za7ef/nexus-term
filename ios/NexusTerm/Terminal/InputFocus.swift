// كيبورد واحد فقط في أي وقت: عندما يظهر كيبورد لحقل (نافذة المحادثة، المحرر، شريط العنوان، صفحة ويب)
// يختفي كيبورد الطرفية المدمج، ويعود عند إخفاء كيبورد الحقل أو عند لمس الطرفية.
import SwiftUI
import UIKit

@MainActor
final class InputFocus: ObservableObject {
    static let shared = InputFocus()
    @Published private(set) var fieldActive = false
    private var observers: [NSObjectProtocol] = []

    private init() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { InputFocus.shared.fieldActive = true }
        })
        observers.append(nc.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { InputFocus.shared.fieldActive = false }
        })
    }

    /// يُخفي كيبورد الحقل النشط حتى يعود كيبورد الطرفية.
    func releaseField() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
