// قراءة حالة الجهاز الحية: المعالج والذاكرة والتخزين والبطارية والشبكة.
// كل القراءات من واجهات iOS العامة المسموحة داخل حاوية التطبيق.
import Foundation
import Network
import UIKit
import Darwin

struct CoreLoad: Equatable {
    var usage: Double   // من 0 إلى 1
}

@MainActor
final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()

    // المعالج
    @Published var cores: [CoreLoad] = []
    @Published var cpuTotal: Double = 0
    @Published var cpuHistory: [Double] = Array(repeating: 0, count: 60)

    // الذاكرة
    @Published var memTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    @Published var memUsed: Double = 0
    @Published var memActive: Double = 0
    @Published var memWired: Double = 0
    @Published var memCompressed: Double = 0
    @Published var appMemory: Double = 0
    @Published var threads: Int = 0

    // التخزين
    @Published var diskTotal: Double = 0
    @Published var diskFree: Double = 0

    // البطارية والحرارة
    @Published var batteryLevel: Double = -1
    @Published var batteryState: UIDevice.BatteryState = .unknown
    @Published var lowPower: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published var thermal: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState

    // الشبكة
    @Published var connection: String = "OFFLINE"
    @Published var online: Bool = false
    @Published var expensive: Bool = false
    @Published var rxRate: Double = 0
    @Published var txRate: Double = 0
    @Published var rxTotal: Double = 0
    @Published var txTotal: Double = 0
    @Published var rxHistory: [Double] = Array(repeating: 0, count: 60)
    @Published var txHistory: [Double] = Array(repeating: 0, count: 60)
    @Published var localIPs: [(String, String)] = []

    @Published var uptime: TimeInterval = ProcessInfo.processInfo.systemUptime
    @Published var now = Date()

    private var prevTicks: [(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)] = []
    private var prevCounters: [String: (rx: UInt32, tx: UInt32)] = [:]
    private var prevNetTime: Date?
    private var timer: Timer?
    private let pathMonitor = NWPathMonitor()
    private var tick = 0

    private init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            let type: String
            if !online { type = "OFFLINE" }
            else if path.usesInterfaceType(.wifi) { type = "WIFI" }
            else if path.usesInterfaceType(.cellular) { type = "CELLULAR" }
            else if path.usesInterfaceType(.wiredEthernet) { type = "ETHERNET" }
            else { type = "OTHER" }
            let expensive = path.isExpensive
            Task { @MainActor in
                self?.online = online
                self?.connection = type
                self?.expensive = expensive
                self?.localIPs = NetInfo.localAddresses()
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "nexus.path"))
    }

    func start() {
        guard timer == nil else { return }
        refresh()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        now = Date()
        uptime = ProcessInfo.processInfo.systemUptime
        readCPU()
        readMemory()
        readNetwork()
        let dev = UIDevice.current
        batteryLevel = dev.batteryLevel >= 0 ? Double(dev.batteryLevel) : -1
        batteryState = dev.batteryState
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        thermal = ProcessInfo.processInfo.thermalState
        if tick % 10 == 0 { readDisk() }
        tick += 1
    }

    // MARK: - المعالج

    private func readCPU() {
        var numCPU: natural_t = 0
        var info: processor_info_array_t?
        var count: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPU, &info, &count)
        guard result == KERN_SUCCESS, let info else { return }
        defer {
            let size = vm_size_t(Int(count) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), size)
        }

        var ticks: [(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)] = []
        for i in 0..<Int(numCPU) {
            let base = Int(CPU_STATE_MAX) * i
            ticks.append((
                user: UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])),
                system: UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])),
                idle: UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])),
                nice: UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            ))
        }

        if prevTicks.count == ticks.count {
            var loads: [CoreLoad] = []
            var busySum: Double = 0, allSum: Double = 0
            for (now, prev) in zip(ticks, prevTicks) {
                let busy = Double(Self.delta(now.user, prev.user) + Self.delta(now.system, prev.system) + Self.delta(now.nice, prev.nice))
                let all = busy + Double(Self.delta(now.idle, prev.idle))
                loads.append(CoreLoad(usage: all > 0 ? busy / all : 0))
                busySum += busy
                allSum += all
            }
            cores = loads
            cpuTotal = allSum > 0 ? busySum / allSum : 0
            cpuHistory.append(cpuTotal)
            if cpuHistory.count > 60 { cpuHistory.removeFirst(cpuHistory.count - 60) }
        } else {
            cores = ticks.map { _ in CoreLoad(usage: 0) }
        }
        prevTicks = ticks
    }

    /// فرق العدّادات مع مراعاة الالتفاف عند 32 بت.
    private static func delta(_ now: UInt64, _ prev: UInt64) -> UInt64 {
        now >= prev ? now - prev : now + (UInt64(UInt32.max) - prev) + 1
    }

    // MARK: - الذاكرة

    private func readMemory() {
        var stats = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size)
            }
        }
        if result == KERN_SUCCESS {
            var pageSize: vm_size_t = 0
            host_page_size(mach_host_self(), &pageSize)
            let ps = Double(pageSize)
            memActive = Double(stats.active_count) * ps
            memWired = Double(stats.wire_count) * ps
            memCompressed = Double(stats.compressor_page_count) * ps
            memUsed = min(memActive + memWired + memCompressed, memTotal)
        }

        var vmInfo = task_vm_info_data_t()
        var vmCount = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vmInfo) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &vmCount)
            }
        }
        if kr == KERN_SUCCESS { appMemory = Double(vmInfo.phys_footprint) }

        var threadList: thread_act_array_t?
        var threadCount: mach_msg_type_number_t = 0
        if task_threads(mach_task_self_, &threadList, &threadCount) == KERN_SUCCESS, let threadList {
            threads = Int(threadCount)
            for i in 0..<Int(threadCount) { mach_port_deallocate(mach_task_self_, threadList[i]) }
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: threadList)),
                          vm_size_t(Int(threadCount) * MemoryLayout<thread_t>.stride))
        }
    }

    // MARK: - التخزين

    private func readDisk() {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        if let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
            diskTotal = Double(v.volumeTotalCapacity ?? 0)
            diskFree = Double(v.volumeAvailableCapacityForImportantUsage ?? 0)
        }
    }

    // MARK: - الشبكة

    private func readNetwork() {
        let counters = NetInfo.byteCounters()
        let t = Date()
        if let prev = prevNetTime {
            let dt = max(t.timeIntervalSince(prev), 0.1)
            var drx: Double = 0, dtx: Double = 0
            for (name, c) in counters {
                guard let p = prevCounters[name] else { continue }
                // عدّادات الواجهات 32 بت، فتُحسب الفروق بالطرح مع الالتفاف
                drx += Double(c.rx &- p.rx)
                dtx += Double(c.tx &- p.tx)
            }
            rxRate = drx / dt
            txRate = dtx / dt
            rxTotal += drx
            txTotal += dtx
        }
        prevCounters = counters
        prevNetTime = t
        rxHistory.append(rxRate)
        txHistory.append(txRate)
        if rxHistory.count > 60 { rxHistory.removeFirst(rxHistory.count - 60) }
        if txHistory.count > 60 { txHistory.removeFirst(txHistory.count - 60) }
    }

    // MARK: - نصوص جاهزة

    var batteryText: String {
        guard batteryLevel >= 0 else { return tr("N/A", "غير متاح") }
        return "\(Int((batteryLevel * 100).rounded()))%"
    }

    var batteryStateText: String {
        switch batteryState {
        case .charging: return tr("CHARGING", "يشحن")
        case .full: return tr("FULL", "مكتمل")
        case .unplugged: return tr("ON BATTERY", "على البطارية")
        default: return tr("UNKNOWN", "غير معروف")
        }
    }

    /// اسم نوع الاتصال بلغة الواجهة (القيمة المخزنة رمز إنجليزي ثابت).
    static func connectionLabel(_ code: String) -> String {
        switch code {
        case "OFFLINE": return tr("OFFLINE", "غير متصل")
        case "WIFI": return "Wi-Fi"
        case "CELLULAR": return tr("CELLULAR", "بيانات الجوال")
        case "ETHERNET": return "Ethernet"
        default: return tr("OTHER", "أخرى")
        }
    }

    var thermalText: String {
        switch thermal {
        case .nominal: return tr("NOMINAL", "طبيعية")
        case .fair: return tr("FAIR", "مقبولة")
        case .serious: return tr("SERIOUS", "مرتفعة")
        case .critical: return tr("CRITICAL", "حرجة")
        @unknown default: return tr("UNKNOWN", "غير معروفة")
        }
    }
}
