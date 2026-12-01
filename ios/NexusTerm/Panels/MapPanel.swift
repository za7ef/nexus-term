// خريطة العالم الشبكية مع نقطة الموقع التقريبي للعنوان العام، ونبضات وخطوط اتصال متحركة.
import SwiftUI

@MainActor
final class GeoLocator: ObservableObject {
    static let shared = GeoLocator()
    @Published var info: PublicIPInfo?
    @Published var loading = false
    private var lastFetch: Date?

    func refresh(force: Bool = false) {
        guard AppSettings.shared.showMapLocation else { info = nil; return }
        if !force, let last = lastFetch, Date().timeIntervalSince(last) < 600 { return }
        guard !loading else { return }
        loading = true
        lastFetch = Date()
        Task {
            let result = await NetInfo.fetchPublicInfo()
            self.info = result
            self.loading = false
        }
    }
}

struct MapPanel: View {
    @ObservedObject var geo = GeoLocator.shared
    @ObservedObject var mon = SystemMonitor.shared
    @EnvironmentObject private var settings: AppSettings

    // مدن مرجعية لخطوط الاتصال الزخرفية
    private let nodes: [(Double, Double)] = [
        (40.7, -74.0), (51.5, -0.1), (35.7, 139.7), (1.35, 103.8), (-33.9, 151.2), (25.2, 55.3), (-23.5, -46.6), (37.8, -122.4),
    ]

    var body: some View {
        let t = settings.theme
        let trailing: String = {
            if !settings.showMapLocation { return tr("LOCATION OFF", "الموقع متوقف") }
            if let i = geo.info { return "\(i.city.uppercased()), \(i.country.uppercased())" }
            return geo.loading ? tr("LOCATING…", "جارٍ التحديد…") : (mon.online ? tr("UNKNOWN", "غير معروف") : tr("OFFLINE", "غير متصل"))
        }()
        Panel(title: tr("WORLD VIEW", "خريطة العالم"), trailing: trailing) {
            TimelineView(.animation(minimumInterval: 1.0 / 20)) { timeline in
                Canvas { ctx, size in
                    let cols = WorldMapData.columns, rows = WorldMapData.rows
                    let cw = size.width / CGFloat(cols)
                    let ch = size.height / CGFloat(rows)
                    let r = min(cw, ch) * 0.32
                    var land = Path()
                    for cell in WorldMapData.landCells {
                        land.addEllipse(in: CGRect(x: (CGFloat(cell.x) + 0.5) * cw - r, y: (CGFloat(cell.y) + 0.5) * ch - r, width: r * 2, height: r * 2))
                    }
                    ctx.fill(land, with: .color(t.accent.opacity(0.35)))
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    guard let info = geo.info else { return }
                    let me = point(lat: info.latitude, lon: info.longitude, size: size)
                    // خطوط اتصال متحركة
                    for (i, n) in nodes.enumerated() {
                        let p = point(lat: n.0, lon: n.1, size: size)
                        let mid = CGPoint(x: (me.x + p.x) / 2, y: min(me.y, p.y) - abs(me.x - p.x) * 0.25)
                        var arc = Path()
                        arc.move(to: me)
                        arc.addQuadCurve(to: p, control: mid)
                        ctx.stroke(arc, with: .color(t.accent.opacity(0.18)), lineWidth: 0.7)
                        let phase = (time * 0.35 + Double(i) * 0.13).truncatingRemainder(dividingBy: 1)
                        let tp = quad(me, mid, p, CGFloat(phase))
                        ctx.fill(Path(ellipseIn: CGRect(x: tp.x - 1.5, y: tp.y - 1.5, width: 3, height: 3)), with: .color(t.accent))
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3)), with: .color(t.accent.opacity(0.6)))
                    }
                    // نبضة الموقع
                    let pulse = CGFloat((time * 0.8).truncatingRemainder(dividingBy: 1))
                    let pr = 3 + pulse * 14
                    ctx.stroke(Path(ellipseIn: CGRect(x: me.x - pr, y: me.y - pr, width: pr * 2, height: pr * 2)),
                               with: .color(t.accent.opacity(Double(1 - pulse))), lineWidth: 1)
                    ctx.fill(Path(ellipseIn: CGRect(x: me.x - 3, y: me.y - 3, width: 6, height: 6)), with: .color(t.accent))
                }
            }
            .aspectRatio(360.0 / (WorldMapData.maxLat - WorldMapData.minLat), contentMode: .fit)
            if let i = geo.info {
                InfoRow(key: tr("COORD", "الإحداثيات"), value: String(format: "%.2f, %.2f", i.latitude, i.longitude))
            }
        }
        .onAppear { geo.refresh() }
        .onChange(of: mon.connection) { _, _ in geo.refresh(force: true) }
        .onChange(of: settings.showMapLocation) { _, _ in geo.refresh(force: true) }
    }

    private func point(lat: Double, lon: Double, size: CGSize) -> CGPoint {
        let x = (lon + 180) / 360 * Double(size.width)
        let clamped = min(max(lat, WorldMapData.minLat), WorldMapData.maxLat)
        let y = (WorldMapData.maxLat - clamped) / (WorldMapData.maxLat - WorldMapData.minLat) * Double(size.height)
        return CGPoint(x: x, y: y)
    }

    private func quad(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x,
                       y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
    }
}

extension WorldMapData {
    /// خلايا اليابسة محسوبة مرة واحدة.
    static let landCells: [(x: Int, y: Int)] = {
        var out: [(x: Int, y: Int)] = []
        for (y, line) in mask.enumerated() {
            for (x, c) in line.enumerated() where c == "#" { out.append((x: x, y: y)) }
        }
        return out
    }()
}
