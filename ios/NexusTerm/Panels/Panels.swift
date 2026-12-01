// لوحات المراقبة الحية: الساعة، النظام، المعالج، الذاكرة، التخزين، البطارية، الشبكة، والخريطة.
import SwiftUI

struct ClockPanel: View {
    @ObservedObject var mon = SystemMonitor.shared
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Panel(title: "CLOCK", trailing: mon.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())) {
            HStack(alignment: .firstTextBaseline) {
                Text(mon.now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits)))
                    .font(Mono.font(30, .light))
                    .monospacedDigit()
                    .shadow(color: settings.theme.accent.opacity(0.6), radius: 6)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("UPTIME").font(Mono.font(8)).opacity(0.6)
                    Text(formatDuration(mon.uptime)).font(Mono.font(11))
                }
            }
            .foregroundStyle(settings.theme.accent)
        }
    }
}

struct InfoRow: View {
    let key: String
    let value: String
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        HStack {
            Text(key).opacity(0.6)
            Spacer(minLength: 6)
            Text(value).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(Mono.font(10))
        .foregroundStyle(settings.theme.accent)
    }
}

struct SystemPanel: View {
    @ObservedObject var mon = SystemMonitor.shared

    var body: some View {
        Panel(title: "SYSTEM", trailing: DeviceInfo.identifier) {
            VStack(spacing: 3) {
                InfoRow(key: "MODEL", value: DeviceInfo.modelName)
                InfoRow(key: "OS", value: "\(DeviceInfo.systemVersion) (\(DeviceInfo.osBuild))")
                InfoRow(key: "KERNEL", value: DeviceInfo.kernel)
                InfoRow(key: "CORES", value: "\(DeviceInfo.activeCores)/\(DeviceInfo.coreCount)")
                InfoRow(key: "THERMAL", value: mon.thermalText)
                InfoRow(key: "SCREEN", value: DeviceInfo.screen)
            }
        }
    }
}

struct CPUPanel: View {
    @ObservedObject var mon = SystemMonitor.shared
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        Panel(title: "CPU USAGE", trailing: "\(DeviceInfo.coreCount) CORES · \(Int(mon.cpuTotal * 100))%") {
            ZStack {
                LineGraph(values: mon.cpuHistory)
                    .stroke(t.accent, lineWidth: 1.2)
                    .shadow(color: t.accent.opacity(0.7), radius: 3)
            }
            .frame(height: 46)
            .background(t.faint.opacity(0.4))
            let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 2)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(mon.cores.enumerated()), id: \.offset) { i, c in
                    HStack(spacing: 4) {
                        Text(String(format: "#%d", i)).font(Mono.font(9)).frame(width: 18, alignment: .leading)
                        MeterBar(value: c.usage)
                        Text("\(Int(c.usage * 100))%").font(Mono.font(9)).frame(width: 28, alignment: .trailing)
                    }
                    .foregroundStyle(t.accent)
                }
            }
            HStack {
                Text("THREADS \(mon.threads)")
                Spacer()
                Text("APP \(formatBytes(mon.appMemory))")
            }
            .font(Mono.font(9)).foregroundStyle(t.accent.opacity(0.6))
        }
    }
}

/// الذاكرة كشبكة نقاط مثل eDEX-UI: كل نقطة جزء من الذاكرة الكلية.
struct MemoryPanel: View {
    @ObservedObject var mon = SystemMonitor.shared
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        let total = max(mon.memTotal, 1)
        Panel(title: "MEMORY", trailing: "\(formatBytes(mon.memUsed)) / \(formatBytes(mon.memTotal))") {
            Canvas { ctx, size in
                let cols = 40, rows = 8
                let cell = min(size.width / CGFloat(cols), size.height / CGFloat(rows))
                let dot = cell * 0.55
                let wired = Int(mon.memWired / total * Double(cols * rows))
                let active = Int(mon.memActive / total * Double(cols * rows))
                let comp = Int(mon.memCompressed / total * Double(cols * rows))
                for i in 0..<(cols * rows) {
                    let x = CGFloat(i % cols) * cell + (cell - dot) / 2
                    let y = CGFloat(i / cols) * cell + (cell - dot) / 2
                    let opacity: Double
                    if i < wired { opacity = 1 }
                    else if i < wired + active { opacity = 0.7 }
                    else if i < wired + active + comp { opacity = 0.4 }
                    else { opacity = 0.1 }
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: dot, height: dot)), with: .color(t.accent.opacity(opacity)))
                }
            }
            .frame(height: 58)
            HStack(spacing: 10) {
                legend("WIRED", 1, mon.memWired)
                legend("ACTIVE", 0.7, mon.memActive)
                legend("COMPR", 0.4, mon.memCompressed)
            }
        }
    }

    private func legend(_ name: String, _ o: Double, _ v: Double) -> some View {
        HStack(spacing: 3) {
            Circle().fill(settings.theme.accent.opacity(o)).frame(width: 6, height: 6)
            Text("\(name) \(formatBytes(v))").font(Mono.font(8))
        }
        .foregroundStyle(settings.theme.accent.opacity(0.8))
    }
}

struct StoragePanel: View {
    @ObservedObject var mon = SystemMonitor.shared

    var body: some View {
        let used = mon.diskTotal - mon.diskFree
        Panel(title: "STORAGE", trailing: "\(formatBytes(mon.diskFree)) FREE") {
            MeterBar(value: mon.diskTotal > 0 ? used / mon.diskTotal : 0)
            InfoRow(key: "USED", value: "\(formatBytes(used)) / \(formatBytes(mon.diskTotal))")
        }
    }
}

struct BatteryPanel: View {
    @ObservedObject var mon = SystemMonitor.shared

    var body: some View {
        Panel(title: "POWER", trailing: mon.batteryStateText) {
            MeterBar(value: max(mon.batteryLevel, 0))
            InfoRow(key: "LEVEL", value: mon.batteryText)
            InfoRow(key: "LOW POWER", value: mon.lowPower ? "ON" : "OFF")
        }
    }
}

struct NetworkPanel: View {
    @ObservedObject var mon = SystemMonitor.shared
    @ObservedObject var geo = GeoLocator.shared
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        Panel(title: "NETWORK STATUS", trailing: mon.connection) {
            InfoRow(key: "STATE", value: mon.online ? "ONLINE" : "OFFLINE")
            if let info = geo.info {
                InfoRow(key: "PUBLIC IP", value: info.ip)
            }
            ForEach(Array(mon.localIPs.enumerated()), id: \.offset) { _, item in
                InfoRow(key: item.0.uppercased(), value: item.1)
            }
            let peak = max((mon.rxHistory + mon.txHistory).max() ?? 1, 1024)
            ZStack {
                LineGraph(values: mon.rxHistory.map { $0 / peak })
                    .stroke(t.accent, lineWidth: 1.2)
                LineGraph(values: mon.txHistory.map { $0 / peak })
                    .stroke(t.accent.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
            .frame(height: 40)
            .background(t.faint.opacity(0.4))
            HStack {
                Text("↓ \(formatBytes(mon.rxRate))/s")
                Spacer()
                Text("↑ \(formatBytes(mon.txRate))/s")
            }
            .font(Mono.font(10)).foregroundStyle(t.accent)
            HStack {
                Text("TOTAL ↓ \(formatBytes(mon.rxTotal))")
                Spacer()
                Text("↑ \(formatBytes(mon.txTotal))")
            }
            .font(Mono.font(8)).foregroundStyle(t.accent.opacity(0.6))
        }
    }
}

/// شريط مختصر يظهر فوق الطرفية في الشاشات الضيقة.
struct StatusStrip: View {
    @ObservedObject var mon = SystemMonitor.shared
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        HStack(spacing: 8) {
            mini("CPU", mon.cpuTotal, "\(Int(mon.cpuTotal * 100))%")
            mini("MEM", mon.memUsed / max(mon.memTotal, 1), "\(Int(mon.memUsed / max(mon.memTotal, 1) * 100))%")
            mini("BAT", max(mon.batteryLevel, 0), mon.batteryText)
            VStack(alignment: .leading, spacing: 2) {
                Text("NET").font(Mono.font(8)).opacity(0.6)
                Text("↓\(formatBytes(mon.rxRate))").font(Mono.font(8)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(t.accent)
        .padding(6)
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.dim, lineWidth: 0.8))
    }

    private func mini(_ name: String, _ v: Double, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(name).font(Mono.font(8)).opacity(0.6)
                Spacer()
                Text(text).font(Mono.font(8))
            }
            MeterBar(value: v)
        }
        .frame(maxWidth: .infinity)
    }
}
