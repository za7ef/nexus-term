// أدوات الشبكة: عدّادات البيانات، العناوين المحلية، العنوان العام وموقعه التقريبي، وقياس زمن الاستجابة.
import Foundation
import Darwin

struct PublicIPInfo: Equatable {
    let ip: String
    let city: String
    let country: String
    let latitude: Double
    let longitude: Double
}

enum NetInfo {
    /// عدّادات البايتات المستلمة والمرسلة لكل واجهة (واي فاي وخلوي وسلكي).
    static func byteCounters() -> [String: (rx: UInt32, tx: UInt32)] {
        var result: [String: (rx: UInt32, tx: UInt32)] = [:]
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            defer { ptr = p.pointee.ifa_next }
            guard let addr = p.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
                  let raw = p.pointee.ifa_data else { continue }
            let name = String(cString: p.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            let data = raw.assumingMemoryBound(to: if_data.self).pointee
            result[name] = (rx: data.ifi_ibytes, tx: data.ifi_obytes)
        }
        return result
    }

    /// عناوين IPv4 المحلية مع اسم الواجهة.
    static func localAddresses() -> [(String, String)] {
        var list: [(String, String)] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return list }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            defer { ptr = p.pointee.ifa_next }
            guard let addr = p.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: p.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") || name.hasPrefix("utun") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                list.append((name, String(cString: host)))
            }
        }
        return list
    }

    /// العنوان العام وموقعه التقريبي من خدمة ipwho.is، ثم ipapi.co عند تعذّرها.
    static func fetchPublicInfo() async -> PublicIPInfo? {
        if let info = await fetchIPWho() { return info }
        return await fetchIPAPI()
    }

    private static func getJSON(_ urlString: String) async -> [String: Any]? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("NexusTerm", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    private static func number(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    private static func fetchIPWho() async -> PublicIPInfo? {
        guard let o = await getJSON("https://ipwho.is/"),
              (o["success"] as? Bool) ?? true,
              let ip = o["ip"] as? String,
              let lat = number(o["latitude"]), let lon = number(o["longitude"]) else { return nil }
        return PublicIPInfo(ip: ip, city: o["city"] as? String ?? "?", country: o["country"] as? String ?? "?",
                            latitude: lat, longitude: lon)
    }

    private static func fetchIPAPI() async -> PublicIPInfo? {
        guard let o = await getJSON("https://ipapi.co/json/"),
              let ip = o["ip"] as? String,
              let lat = number(o["latitude"]), let lon = number(o["longitude"]) else { return nil }
        return PublicIPInfo(ip: ip, city: o["city"] as? String ?? "?", country: o["country_name"] as? String ?? "?",
                            latitude: lat, longitude: lon)
    }

    /// العنوان العام فقط، دون الموقع.
    static func fetchPublicIP() async -> String? {
        guard let url = URL(string: "https://api.ipify.org") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// يقيس زمن الاستجابة بطلب HTTPS من نوع HEAD (لا يسمح iOS بحزم ICMP الحقيقية للتطبيقات).
    static func httpPing(host: String) async -> (ms: Double?, status: Int?, error: String?) {
        var target = host.trimmingCharacters(in: .whitespaces)
        if !target.lowercased().hasPrefix("http://") && !target.lowercased().hasPrefix("https://") {
            target = "https://" + target
        }
        guard let url = URL(string: target), url.host != nil else { return (nil, nil, "invalid host") }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 8)
        req.httpMethod = "HEAD"
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let start = Date()
        do {
            let (_, resp) = try await session.data(for: req)
            let ms = Date().timeIntervalSince(start) * 1000
            return (ms, (resp as? HTTPURLResponse)?.statusCode, nil)
        } catch {
            return (nil, nil, error.localizedDescription)
        }
    }

    /// يحلّ اسم النطاق إلى عناوين IP عبر getaddrinfo.
    static func resolve(host: String) async -> [String] {
        await Task.detached { () -> [String] in
            var hints = addrinfo()
            hints.ai_family = AF_UNSPEC
            hints.ai_socktype = SOCK_STREAM
            var res: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &res) == 0, let first = res else { return [String]() }
            defer { freeaddrinfo(res) }
            var out: [String] = []
            var ptr: UnsafeMutablePointer<addrinfo>? = first
            while let p = ptr {
                defer { ptr = p.pointee.ai_next }
                guard let addr = p.pointee.ai_addr else { continue }
                var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, p.pointee.ai_addrlen, &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let s = String(cString: buf)
                    if !out.contains(s) { out.append(s) }
                }
            }
            return out
        }.value
    }
}
