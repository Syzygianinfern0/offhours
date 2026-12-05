import Foundation
import CoreWLAN
import CoreLocation

/// Decides "am I at home?" from the network. Two signals, either one is enough:
///  - Wi-Fi SSID (macOS only reveals it to apps with Location permission)
///  - MAC address of the default gateway (your router; needs no permission, also works on Ethernet)
final class HomeDetector: NSObject, CLLocationManagerDelegate {
    private let location = CLLocationManager()
    private var cache: (at: Date, ssid: String?, mac: String?)?

    override init() {
        super.init()
        location.delegate = self
    }

    func requestLocationPermission() {
        if location.authorizationStatus == .notDetermined {
            location.requestWhenInUseAuthorization()
        }
    }

    var locationAuthorized: Bool {
        let s = location.authorizationStatus
        return s == .authorizedAlways || s == .authorized
    }

    func current(force: Bool = false) -> (ssid: String?, mac: String?) {
        if !force, let c = cache, Date().timeIntervalSince(c.at) < 10 { return (c.ssid, c.mac) }
        let ssid = CWWiFiClient.shared().interface()?.ssid()
        let mac = Self.gatewayMAC()
        cache = (Date(), ssid, mac)
        return (ssid, mac)
    }

    func invalidate() { cache = nil }

    /// nil = can't tell right now (Wi-Fi still reconnecting after wake, no network at all).
    func isHome(_ networks: [HomeNetwork]) -> Bool? {
        let (ssid, mac) = current()
        if ssid == nil && mac == nil { return nil }
        return networks.contains { n in
            (n.ssid != nil && n.ssid == ssid) || (n.gatewayMAC != nil && n.gatewayMAC == mac)
        }
    }

    // MARK: gateway MAC via route + arp

    static func gatewayMAC() -> String? {
        guard let route = run("/sbin/route", ["-n", "get", "default"]),
              let gwLine = route.split(separator: "\n").first(where: { $0.contains("gateway:") }) else { return nil }
        let gw = gwLine.split(separator: ":", maxSplits: 1)[1].trimmingCharacters(in: .whitespaces)
        guard !gw.isEmpty, let arp = run("/usr/sbin/arp", ["-n", gw]) else { return nil }
        // "? (192.168.1.1) at a4:2b:b0:aa:bb:cc on en0 ifscope [ethernet]"
        let parts = arp.split(separator: " ")
        guard let i = parts.firstIndex(of: "at"), i + 1 < parts.count else { return nil }
        let mac = String(parts[i + 1])
        guard mac.contains(":"), mac != "(incomplete)" else { return nil }
        return normalize(mac)
    }

    /// arp prints "a4:2b:b0:a:b:c"; pad each octet so comparisons are stable.
    static func normalize(_ mac: String) -> String {
        mac.lowercased().split(separator: ":").map { $0.count == 1 ? "0" + $0 : String($0) }.joined(separator: ":")
    }

    private static func run(_ path: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}
