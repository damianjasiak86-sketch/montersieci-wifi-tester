import CoreLocation
import Flutter
import NetworkExtension
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let locationManager = CLLocationManager()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MonterSieciNetwork") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "pl.montersieci/network", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "consumeFirstRun":
        let first = !UserDefaults.standard.bool(forKey: "montersieci.firstRunDone")
        if first { UserDefaults.standard.set(true, forKey: "montersieci.firstRunDone") }
        result(first)
      case "getString":
        let args = call.arguments as? [String: Any]
        let key = args?["key"] as? String
        result(key.flatMap { UserDefaults.standard.string(forKey: "montersieci." + $0) })
      case "setString":
        let args = call.arguments as? [String: Any]
        if let key = args?["key"] as? String {
          if let value = args?["value"] as? String {
            UserDefaults.standard.set(value, forKey: "montersieci." + key)
          } else {
            UserDefaults.standard.removeObject(forKey: "montersieci." + key)
          }
        }
        result(nil)
      case "setMulticastLock":
        // iOS nie wymaga multicast lock; zgoda na siec lokalna wystarcza.
        result(nil)
      case "copyToAppStorage":
        // Zdjecie planu pomiaru (etap 3) do Documents aplikacji.
        let args = call.arguments as? [String: Any]
        let source = args?["sourcePath"] as? String
        let name = args?["name"] as? String
        result(self?.copyToAppStorage(source: source, name: name))
      case "deleteAppFile":
        let args = call.arguments as? [String: Any]
        if let path = args?["path"] as? String {
          try? FileManager.default.removeItem(atPath: path)
        }
        result(nil)
      case "getNetworkInfo":
        self?.collectNetworkInfo(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func copyToAppStorage(source: String?, name: String?) -> String? {
    guard let source = source, let name = name,
      let docs = FileManager.default.urls(
        for: .documentDirectory, in: .userDomainMask
      ).first
    else { return nil }
    let dir = docs.appendingPathComponent("plany", isDirectory: true)
    do {
      try FileManager.default.createDirectory(
        at: dir, withIntermediateDirectories: true)
      let safeName = name.replacingOccurrences(
        of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
      let dest = dir.appendingPathComponent(safeName)
      if FileManager.default.fileExists(atPath: dest.path) {
        try FileManager.default.removeItem(at: dest)
      }
      try FileManager.default.copyItem(atPath: source, toPath: dest.path)
      return dest.path
    } catch {
      return nil
    }
  }

  // iOS: SSID/BSSID z NEHotspotNetwork (wymaga zgody na lokalizacje
  // i uprawnienia Access WiFi Information), adres IP z interfejsu en0,
  // DNS z resolv.conf. RSSI, kanal, pasmo, generacja, zabezpieczenia
  // i brama nie sa udostepniane aplikacji - zostaja puste.
  private func collectNetworkInfo(result: @escaping FlutterResult) {
    if locationManager.authorizationStatus == .notDetermined {
      locationManager.requestWhenInUseAuthorization()
    }
    var out: [String: Any] = [:]
    let status = locationManager.authorizationStatus
    out["locationPermissionGranted"] =
      status == .authorizedWhenInUse || status == .authorizedAlways
    if let ip = wifiIPAddress() {
      out["ipAddress"] = ip.address
      if let prefix = ip.prefixLength { out["prefixLength"] = prefix }
    }
    let dns = dnsServers()
    if !dns.isEmpty { out["dnsServers"] = dns }
    NEHotspotNetwork.fetchCurrent { network in
      if let network = network {
        out["ssid"] = network.ssid
        out["bssid"] = network.bssid
      }
      result(out)
    }
  }

  private func wifiIPAddress() -> (address: String, prefixLength: Int?)? {
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
    defer { freeifaddrs(ifaddr) }
    var pointer: UnsafeMutablePointer<ifaddrs>? = first
    while let current = pointer {
      let interface = current.pointee
      let name = String(cString: interface.ifa_name)
      if name == "en0", let addr = interface.ifa_addr,
        addr.pointee.sa_family == UInt8(AF_INET)
      {
        var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        getnameinfo(
          addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count),
          nil, 0, NI_NUMERICHOST)
        var prefix: Int? = nil
        if let netmask = interface.ifa_netmask {
          let mask = netmask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
            UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
          }
          prefix = mask.nonzeroBitCount
        }
        return (String(cString: hostname), prefix)
      }
      pointer = interface.ifa_next
    }
    return nil
  }

  private func dnsServers() -> [String] {
    guard let content = try? String(contentsOfFile: "/etc/resolv.conf", encoding: .utf8)
    else { return [] }
    return content.split(separator: "\n").compactMap { line in
      let parts = line.split(separator: " ")
      guard parts.count >= 2, parts[0] == "nameserver" else { return nil }
      return String(parts[1])
    }
  }
}
