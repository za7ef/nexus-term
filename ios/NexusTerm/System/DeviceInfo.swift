// معلومات الجهاز: الطراز والنظام والمعالج.
import Foundation
import UIKit

enum DeviceInfo {
    /// معرّف الطراز الخام، مثل iPhone17,1.
    static var identifier: String {
        if let sim = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return sim }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { buf in
            let bytes = buf.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
    }

    private static let names: [String: String] = [
        "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,6": "iPhone SE (3rd gen)",
        "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus", "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus", "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,5": "iPhone 16e",
        "iPhone18,3": "iPhone 17", "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max", "iPhone18,4": "iPhone Air",
    ]

    /// الاسم التجاري إن كان معروفًا، وإلا المعرّف الخام.
    static var modelName: String { names[identifier] ?? identifier }

    @MainActor static var systemVersion: String { "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)" }

    static var osBuild: String {
        var size = 0
        sysctlbyname("kern.osversion", nil, &size, nil, 0)
        guard size > 0 else { return "?" }
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname("kern.osversion", &buf, &size, nil, 0)
        return String(cString: buf)
    }

    static var kernel: String {
        var info = utsname()
        uname(&info)
        let sys = withUnsafeBytes(of: &info.sysname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let rel = withUnsafeBytes(of: &info.release) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return "\(sys) \(rel)"
    }

    static var coreCount: Int { ProcessInfo.processInfo.processorCount }
    static var activeCores: Int { ProcessInfo.processInfo.activeProcessorCount }
    static var memory: Double { Double(ProcessInfo.processInfo.physicalMemory) }

    static var hostName: String { "nexus" }

    @MainActor static var screen: String {
        let s = UIScreen.main.nativeBounds.size
        return "\(Int(s.width))x\(Int(s.height)) @\(Int(UIScreen.main.nativeScale))x"
    }
}
