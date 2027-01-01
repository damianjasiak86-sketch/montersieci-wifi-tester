import CoreLocation
import Flutter
import NetworkExtension
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate,
  UIDocumentPickerDelegate
{
  private let locationManager = CLLocationManager()
  private var pendingPickResult: FlutterResult?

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
      case "shareTextFile":
        let args = call.arguments as? [String: Any]
        result(
          self?.shareTextFile(
            name: args?["fileName"] as? String,
            content: args?["content"] as? String) ?? false)
      case "pickTextFile":
        self?.pickTextFile(result: result)
      case "getNetworkInfo":
        self?.collectNetworkInfo(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // Eksport bazy: plik tymczasowy do systemowego arkusza udostepniania.
  private func shareTextFile(name: String?, content: String?) -> Bool {
    guard let name = name, let content = content else { return false }
    let safeName = name.replacingOccurrences(
      of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(safeName)
    do {
      try content.write(to: url, atomically: true, encoding: .utf8)
    } catch {
      return false
    }
    guard let root = window?.rootViewController else { return false }
    let sheet = UIActivityViewController(
      activityItems: [url], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = root.view
    root.present(sheet, animated: true)
    return true
  }

  // Import bazy: systemowy wybor pliku, tresc wraca do Darta.
  private func pickTextFile(result: @escaping FlutterResult) {
    if pendingPickResult != nil {
      result(nil)
      return
    }
    guard let root = window?.rootViewController else {
      result(nil)
      return
    }
    pendingPickResult = result
    let picker = UIDocumentPickerViewController(
      documentTypes: ["public.json", "public.text", "public.data"],
      in: .import)
    picker.delegate = self
    root.present(picker, animated: true)
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    let result = pendingPickResult
    pendingPickResult = nil
    guard let url = urls.first,
      let data = try? Data(contentsOf: url), data.count <= 2_000_000,
      let text = String(data: data, encoding: .utf8)
    else {
      result?(nil)
      return
    }
    result?(text)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pendingPickResult?(nil)
    pendingPickResult = nil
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
