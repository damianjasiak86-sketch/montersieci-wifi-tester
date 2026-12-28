import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'score.dart';

/// Etap 2: urządzenia w sieci lokalnej i rozpoznawanie sprzętu.
///
/// Zasady uczciwości: telefon widzi tylko urządzenia, które odpowiadają
/// z jego podsieci. Brak odpowiedzi nie dowodzi, że urządzenia nie ma
/// (uśpione, firewall, inna podsieć/VLAN). MAC innych urządzeń systemy
/// mobilne zwykle ukrywają, więc go nie pokazujemy. Bez logowania do
/// urządzeń klienta i bez wysyłki czegokolwiek do chmury.

enum DeviceType {
  router('Router / punkt dostępowy'),
  camera('Kamera'),
  recorder('Rejestrator'),
  printer('Drukarka'),
  tv('TV / odtwarzacz'),
  nas('NAS / serwer plików'),
  computer('Komputer / serwer'),
  phone('Telefon / tablet'),
  iot('IoT / smart home'),
  webPanel('Urządzenie z panelem WWW'),
  unknown('Nieznane urządzenie');

  const DeviceType(this.label);
  final String label;
}

class NetworkDevice {
  NetworkDevice({required this.ip});

  final String ip;
  String? hostname;
  String? friendlyName;
  String? manufacturer;
  String? modelName;
  String? upnpDeviceType;
  String? panelTitle;
  String? panelServer;
  final Set<int> openPorts = {};
  final Set<String> services = {};
  bool responds = false;
  bool isGateway = false;
  bool isSelf = false;
  double? tcpPingMs;
  String? customName;
  String? note;

  String get displayName {
    if (customName != null && customName!.trim().isNotEmpty) {
      return customName!.trim();
    }
    if (friendlyName != null && friendlyName!.trim().isNotEmpty) {
      return friendlyName!.trim();
    }
    if (hostname != null && hostname!.trim().isNotEmpty) {
      return hostname!.trim();
    }
    if (isGateway) return 'Brama / router';
    if (isSelf) return 'Ten telefon';
    return 'Urządzenie $ip';
  }

  /// Klucz zapisu nazwy własnej i notatki: IP + hostname.
  String get storageKey => '$ip|${hostname ?? ''}';

  DeviceClassification get classification => classifyDevice(
    isGateway: isGateway,
    openPorts: openPorts,
    services: services,
    hostname: hostname,
    friendlyName: friendlyName,
    upnpDeviceType: upnpDeviceType,
    manufacturer: manufacturer,
    modelName: modelName,
  );

  List<String> get serviceLabels {
    final labels = <String>{};
    for (final s in services) {
      labels.add(serviceLabel(s));
    }
    for (final p in openPorts) {
      labels.add('${portLabel(p)} ($p)');
    }
    final list = labels.toList()..sort();
    return list;
  }
}

class DeviceClassification {
  const DeviceClassification(this.type, this.basis);
  final DeviceType type;

  /// Podstawa rozpoznania, np. „wnioskowane: otwarty port RTSP 554”.
  final String basis;
}

String portLabel(int port) => switch (port) {
  22 => 'SSH',
  53 => 'DNS',
  80 => 'WWW',
  139 => 'NetBIOS/SMB',
  443 => 'WWW (HTTPS)',
  445 => 'SMB',
  554 => 'RTSP',
  631 => 'IPP (druk)',
  1883 => 'MQTT',
  5000 => 'Panel NAS / UPnP',
  5001 => 'Panel NAS (HTTPS)',
  7000 => 'AirPlay',
  8000 => 'Panel / rejestrator',
  8080 => 'WWW (8080)',
  8123 => 'Home Assistant',
  9100 => 'Druk sieciowy',
  32400 => 'Plex',
  37777 => 'Rejestrator (Dahua)',
  62078 => 'iPhone/iPad (sync)',
  _ => 'Port $port',
};

String serviceLabel(String service) => switch (service) {
  '_http._tcp' => 'WWW (mDNS)',
  '_airplay._tcp' => 'AirPlay',
  '_googlecast._tcp' => 'Chromecast',
  '_ipp._tcp' => 'Druk IPP/AirPrint',
  '_printer._tcp' => 'Drukarka (mDNS)',
  '_smb._tcp' => 'SMB (mDNS)',
  '_rtsp._tcp' => 'RTSP (mDNS)',
  '_ssh._tcp' => 'SSH (mDNS)',
  '_hap._tcp' => 'HomeKit',
  _ => service,
};

/// Rozpoznanie typu urządzenia z otwartych portów, usług i nazw.
/// Zawsze wnioskowane, z podaną podstawą — nie udaje pomiaru.
DeviceClassification classifyDevice({
  required bool isGateway,
  required Set<int> openPorts,
  required Set<String> services,
  String? hostname,
  String? friendlyName,
  String? upnpDeviceType,
  String? manufacturer,
  String? modelName,
}) {
  final name =
      '${hostname ?? ''} ${friendlyName ?? ''} ${manufacturer ?? ''} '
              '${modelName ?? ''}'
          .toLowerCase();
  bool hasPort(int p) => openPorts.contains(p);
  bool hasService(String s) => services.contains(s);

  if (isGateway ||
      (upnpDeviceType?.contains('InternetGatewayDevice') ?? false)) {
    return const DeviceClassification(
      DeviceType.router,
      'wnioskowane: to brama sieci / UPnP InternetGatewayDevice',
    );
  }
  if (hasPort(554) || hasService('_rtsp._tcp')) {
    return const DeviceClassification(
      DeviceType.camera,
      'wnioskowane: otwarty port RTSP 554 (strumień wideo)',
    );
  }
  if (hasPort(37777) || (hasPort(8000) && (hasPort(554) || hasPort(80)))) {
    return DeviceClassification(
      DeviceType.recorder,
      'wnioskowane: port rejestratora ${hasPort(37777) ? 37777 : 8000}',
    );
  }
  if (hasPort(9100) ||
      hasPort(631) ||
      hasService('_ipp._tcp') ||
      hasService('_printer._tcp')) {
    return const DeviceClassification(
      DeviceType.printer,
      'wnioskowane: usługa druku sieciowego (9100/IPP/AirPrint)',
    );
  }
  if (hasService('_googlecast._tcp') ||
      hasService('_airplay._tcp') ||
      hasPort(7000)) {
    return const DeviceClassification(
      DeviceType.tv,
      'wnioskowane: Chromecast/AirPlay',
    );
  }
  if (hasPort(32400)) {
    return const DeviceClassification(
      DeviceType.nas,
      'wnioskowane: serwer multimediów Plex (32400)',
    );
  }
  if ((hasPort(445) || hasService('_smb._tcp')) &&
      (hasPort(5000) || hasPort(5001))) {
    return const DeviceClassification(
      DeviceType.nas,
      'wnioskowane: SMB + panel NAS (5000/5001)',
    );
  }
  if (hasPort(62078)) {
    return const DeviceClassification(
      DeviceType.phone,
      'wnioskowane: port synchronizacji iPhone/iPad (62078)',
    );
  }
  if (hasPort(1883) || hasPort(8123) || hasService('_hap._tcp')) {
    return const DeviceClassification(
      DeviceType.iot,
      'wnioskowane: MQTT/Home Assistant/HomeKit',
    );
  }
  if (name.contains('kamera') ||
      name.contains('camera') ||
      name.contains('ipcam')) {
    return const DeviceClassification(
      DeviceType.camera,
      'wnioskowane: nazwa urządzenia wskazuje kamerę',
    );
  }
  if (name.contains('printer') ||
      name.contains('drukarka') ||
      name.contains('epson') ||
      name.contains('canon') ||
      name.contains('brother')) {
    return const DeviceClassification(
      DeviceType.printer,
      'wnioskowane: nazwa urządzenia wskazuje drukarkę',
    );
  }
  if (name.contains('nas') ||
      name.contains('synology') ||
      name.contains('qnap')) {
    return const DeviceClassification(
      DeviceType.nas,
      'wnioskowane: nazwa urządzenia wskazuje NAS',
    );
  }
  if (name.contains('iphone') ||
      name.contains('ipad') ||
      name.contains('android') ||
      name.contains('galaxy') ||
      name.contains('redmi') ||
      name.contains('huawei')) {
    return const DeviceClassification(
      DeviceType.phone,
      'wnioskowane: nazwa urządzenia wskazuje telefon/tablet',
    );
  }
  if (name.contains('tv') ||
      name.contains('chromecast') ||
      name.contains('bravia')) {
    return const DeviceClassification(
      DeviceType.tv,
      'wnioskowane: nazwa urządzenia wskazuje TV/odtwarzacz',
    );
  }
  if (hasPort(445) || hasPort(139) || hasPort(22) || hasService('_smb._tcp')) {
    return const DeviceClassification(
      DeviceType.computer,
      'wnioskowane: SMB/SSH (udostępnianie plików lub zdalny dostęp)',
    );
  }
  if (hasPort(53)) {
    return const DeviceClassification(
      DeviceType.computer,
      'wnioskowane: serwer DNS (53)',
    );
  }
  if (hasPort(80) ||
      hasPort(443) ||
      hasPort(8080) ||
      hasService('_http._tcp')) {
    return const DeviceClassification(
      DeviceType.webPanel,
      'wnioskowane: odpowiada panel WWW, typ niepewny',
    );
  }
  return const DeviceClassification(
    DeviceType.unknown,
    'brak podstaw do rozpoznania typu',
  );
}

/// Podsieć do skanu: z IP telefonu i prefiksu, ograniczona do /24.
/// Przy większej sieci skanujemy /24 wokół telefonu.
class ScanSubnet {
  const ScanSubnet({
    required this.base,
    required this.hosts,
    required this.limitedTo24,
    required this.description,
  });

  /// Trzy pierwsze oktety, np. „192.168.1”.
  final String base;
  final List<String> hosts;
  final bool limitedTo24;
  final String description;
}

ScanSubnet? scanSubnetFor(String? ipAddress, int? prefixLength) {
  if (ipAddress == null) return null;
  final parts = ipAddress.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((p) => p == null || p < 0 || p > 255)) {
    return null;
  }
  final prefix = prefixLength ?? 24;
  final base = '${parts[0]}.${parts[1]}.${parts[2]}';
  final hosts = [for (var i = 1; i <= 254; i++) '$base.$i'];
  final limited = prefix < 24;
  return ScanSubnet(
    base: base,
    hosts: hosts,
    limitedTo24: limited,
    description: limited
        ? 'Sieć jest większa niż /24 (prefiks /$prefix), więc skanuję '
              'tylko podsieć $base.0/24 wokół telefonu.'
        : 'Skanuję podsieć $base.0/24.',
  );
}

int ipSortKey(String ip) {
  final p = ip.split('.').map((e) => int.tryParse(e) ?? 0).toList();
  if (p.length != 4) return 0;
  return (p[0] << 24) | (p[1] << 16) | (p[2] << 8) | p[3];
}

/// Sortowanie listy: brama/router najpierw, potem ten telefon, potem po IP.
void sortDevices(List<NetworkDevice> devices) {
  devices.sort((a, b) {
    if (a.isGateway != b.isGateway) return a.isGateway ? -1 : 1;
    if (a.isSelf != b.isSelf) return a.isSelf ? -1 : 1;
    return ipSortKey(a.ip).compareTo(ipSortKey(b.ip));
  });
}

// ---------------------------------------------------------------- SSDP/UPnP

class SsdpResponse {
  const SsdpResponse({required this.fromIp, required this.headers});
  final String fromIp;
  final Map<String, String> headers;
  String? get location => headers['location'];
  String? get server => headers['server'];
  String? get usn => headers['usn'];
  String? get st => headers['st'];
}

/// Parsowanie odpowiedzi SSDP (nagłówki HTTP-podobne).
SsdpResponse? parseSsdpResponse(String text, String fromIp) {
  final lines = text.split(RegExp(r'\r?\n'));
  if (lines.isEmpty || !lines.first.contains('200')) {
    // NOTIFY też bywa przydatny, ale przyjmujemy tylko odpowiedzi 200.
    if (!text.toUpperCase().contains('LOCATION:')) return null;
  }
  final headers = <String, String>{};
  for (final line in lines.skip(1)) {
    final idx = line.indexOf(':');
    if (idx <= 0) continue;
    final key = line.substring(0, idx).trim().toLowerCase();
    final value = line.substring(idx + 1).trim();
    if (value.isNotEmpty) headers[key] = value;
  }
  if (headers.isEmpty) return null;
  return SsdpResponse(fromIp: fromIp, headers: headers);
}

class UpnpDescription {
  const UpnpDescription({
    this.friendlyName,
    this.manufacturer,
    this.modelName,
    this.modelNumber,
    this.deviceType,
  });
  final String? friendlyName;
  final String? manufacturer;
  final String? modelName;
  final String? modelNumber;
  final String? deviceType;
}

/// Minimalne parsowanie opisu UPnP XML bez zależności: pierwsze wystąpienia
/// pól urządzenia głównego + typ urządzenia (szukamy też zagnieżdżonych,
/// bo InternetGatewayDevice bywa w środku).
UpnpDescription parseUpnpDescription(String xml) {
  String? tag(String name) {
    final m = RegExp(
      '<$name[^>]*>([^<]+)</$name>',
      caseSensitive: false,
    ).firstMatch(xml);
    final v = m?.group(1)?.trim();
    return (v == null || v.isEmpty) ? null : _xmlUnescape(v);
  }

  String? deviceType;
  for (final m in RegExp(
    r'<deviceType[^>]*>([^<]+)</deviceType>',
    caseSensitive: false,
  ).allMatches(xml)) {
    final v = m.group(1)?.trim();
    if (v != null && v.contains('InternetGatewayDevice')) {
      deviceType = v;
      break;
    }
    deviceType ??= v;
  }
  return UpnpDescription(
    friendlyName: tag('friendlyName'),
    manufacturer: tag('manufacturer'),
    modelName: tag('modelName'),
    modelNumber: tag('modelNumber'),
    deviceType: deviceType,
  );
}

String _xmlUnescape(String s) => s
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'");

// --------------------------------------------------------------------- mDNS

const mdnsServiceTypes = [
  '_http._tcp',
  '_airplay._tcp',
  '_googlecast._tcp',
  '_ipp._tcp',
  '_printer._tcp',
  '_smb._tcp',
  '_rtsp._tcp',
  '_ssh._tcp',
  '_hap._tcp',
];

/// Buduje zapytanie DNS PTR o typ usługi mDNS, z bitem QU
/// (odpowiedź unicast do naszego portu).
List<int> buildMdnsQuery(String serviceType) {
  final name = '$serviceType.local';
  final out = <int>[];
  // Nagłówek: id 0, flagi 0, qdcount 1, an/ns/ar 0.
  out.addAll([0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
  for (final label in name.split('.')) {
    out.add(label.length);
    out.addAll(ascii.encode(label));
  }
  out.add(0);
  // QTYPE PTR=12, QCLASS IN=1 z bitem QU (0x8001).
  out.addAll([0, 12, 0x80, 0x01]);
  return out;
}

class MdnsRecord {
  const MdnsRecord({required this.name, required this.type, this.target});
  final String name;
  final int type;
  final String? target;
}

/// Parsowanie odpowiedzi DNS/mDNS: rekordy PTR/SRV/A z sekcji odpowiedzi
/// i dodatkowej. Zwraca listę rekordów z nazwami (z dekompresją).
List<MdnsRecord> parseMdnsResponse(List<int> data) {
  if (data.length < 12) return const [];
  int u16(int off) => (data[off] << 8) | data[off + 1];
  final qd = u16(4);
  final an = u16(6);
  final ns = u16(8);
  final ar = u16(10);
  var offset = 12;

  String? readName(int start, {bool followOnly = false}) {
    final labels = <String>[];
    var pos = start;
    var jumps = 0;
    while (pos < data.length) {
      final len = data[pos];
      if (len == 0) {
        pos++;
        break;
      }
      if (len & 0xC0 == 0xC0) {
        if (pos + 1 >= data.length) return null;
        final pointer = ((len & 0x3F) << 8) | data[pos + 1];
        if (++jumps > 10) return null;
        final rest = readName(pointer, followOnly: true);
        if (rest == null) return null;
        if (rest.isNotEmpty) labels.add(rest);
        pos += 2;
        break;
      }
      if (pos + 1 + len > data.length) return null;
      labels.add(
        utf8.decode(data.sublist(pos + 1, pos + 1 + len), allowMalformed: true),
      );
      pos += 1 + len;
    }
    if (!followOnly) offset = pos;
    return labels.join('.');
  }

  try {
    for (var i = 0; i < qd; i++) {
      if (readName(offset) == null) return const [];
      offset += 4; // qtype + qclass
    }
    final records = <MdnsRecord>[];
    final total = an + ns + ar;
    for (var i = 0; i < total; i++) {
      final name = readName(offset);
      if (name == null || offset + 10 > data.length) break;
      final type = u16(offset);
      final rdLength = u16(offset + 8);
      final rdataStart = offset + 10;
      if (rdataStart + rdLength > data.length) break;
      String? target;
      if (type == 12) {
        // PTR
        target = readName(rdataStart, followOnly: true);
      } else if (type == 33 && rdLength > 6) {
        // SRV: priorytet, waga, port, cel
        target = readName(rdataStart + 6, followOnly: true);
      } else if (type == 1 && rdLength == 4) {
        target = data.sublist(rdataStart, rdataStart + 4).join('.');
      }
      records.add(MdnsRecord(name: name, type: type, target: target));
      offset = rdataStart + rdLength;
    }
    return records;
  } catch (_) {
    return const [];
  }
}

// -------------------------------------------------------------------- skaner

const scanPorts = [
  80, 443, 8080, 554, 8000, 37777, 22, 53, 445, 139, //
  9100, 631, 62078, 7000, 32400, 5000, 5001, 1883, 8123,
];

class ScanProgress {
  const ScanProgress({
    required this.checked,
    required this.total,
    required this.found,
  });
  final int checked;
  final int total;
  final int found;
}

class ScanResult {
  const ScanResult({
    required this.devices,
    required this.subnetDescription,
    required this.checkedHosts,
  });
  final List<NetworkDevice> devices;
  final String subnetDescription;
  final int checkedHosts;

  /// Składnik oceny „Osiągalność urządzeń”: odsetek znalezionych,
  /// które odpowiadają. Null, gdy nic nie znaleziono.
  int? get reachabilityScore {
    if (devices.isEmpty) return null;
    final responding = devices.where((d) => d.responds).length;
    return (responding * 100 / devices.length).round();
  }
}

/// Lokalny zapis nazwy własnej i notatki urządzenia (SharedPreferences
/// na Androidzie, UserDefaults na iOS) przez istniejący kanał natywny.
/// Dane zostają na telefonie, nic nie idzie do chmury.
class LocalStore {
  static const _channel = MethodChannel('pl.montersieci/network');

  static Future<String?> get(String key) async {
    try {
      return await _channel.invokeMethod<String>('getString', {'key': key});
    } catch (_) {
      return null;
    }
  }

  static Future<void> set(String key, String value) async {
    try {
      await _channel.invokeMethod<void>('setString', {
        'key': key,
        'value': value,
      });
    } catch (_) {}
  }

  static Future<void> setMulticastLock(bool acquire) async {
    try {
      await _channel.invokeMethod<void>('setMulticastLock', {
        'acquire': acquire,
      });
    } catch (_) {}
  }
}

class DeviceScanner {
  bool _cancelled = false;
  void cancel() => _cancelled = true;

  Future<ScanResult> scan({
    required String? phoneIp,
    required int? prefixLength,
    required String? gatewayIp,
    void Function(ScanProgress)? onProgress,
  }) async {
    _cancelled = false;
    final subnet = scanSubnetFor(phoneIp, prefixLength);
    if (subnet == null) {
      return const ScanResult(
        devices: [],
        subnetDescription:
            'Nie znam adresu IP telefonu, więc nie wiem, jaką podsieć '
            'skanować. Połącz telefon z WiFi klienta i odśwież ekran Start.',
        checkedHosts: 0,
      );
    }
    final byIp = <String, NetworkDevice>{};
    NetworkDevice deviceFor(String ip) =>
        byIp.putIfAbsent(ip, () => NetworkDevice(ip: ip));
    if (gatewayIp != null) deviceFor(gatewayIp).isGateway = true;
    if (phoneIp != null) {
      final self = deviceFor(phoneIp);
      self.isSelf = true;
      self.responds = true;
    }

    await LocalStore.setMulticastLock(true);
    try {
      // SSDP i mDNS równolegle ze skanem TCP.
      final ssdpFuture = _ssdpDiscover(deviceFor);
      final mdnsFuture = _mdnsDiscover(deviceFor);

      var checked = 0;
      const batchSize = 16;
      final hosts = subnet.hosts;
      for (var start = 0; start < hosts.length; start += batchSize) {
        if (_cancelled) break;
        final batch = hosts.skip(start).take(batchSize).toList();
        await Future.wait([for (final ip in batch) _probeHost(ip, deviceFor)]);
        checked += batch.length;
        onProgress?.call(
          ScanProgress(
            checked: checked,
            total: hosts.length,
            found: byIp.values.where(_isFound).length,
          ),
        );
      }
      await Future.wait([ssdpFuture, mdnsFuture]);
    } finally {
      await LocalStore.setMulticastLock(false);
    }

    // Odwrotny DNS dla znalezionych bez nazwy.
    final found = byIp.values.where(_isFound).toList();
    await Future.wait([
      for (final d in found)
        if (d.hostname == null) _reverseDns(d),
    ]);

    // Wczytanie nazw własnych i notatek montera.
    for (final d in found) {
      final raw = await LocalStore.get('device:${d.storageKey}');
      if (raw != null) {
        try {
          final map = jsonDecode(raw) as Map<String, dynamic>;
          d.customName = map['name'] as String?;
          d.note = map['note'] as String?;
        } catch (_) {}
      }
    }

    sortDevices(found);
    return ScanResult(
      devices: found,
      subnetDescription: subnet.description,
      checkedHosts: subnet.hosts.length,
    );
  }

  bool _isFound(NetworkDevice d) =>
      d.isGateway ||
      d.isSelf ||
      d.responds ||
      d.openPorts.isNotEmpty ||
      d.services.isNotEmpty ||
      d.friendlyName != null ||
      d.hostname != null;

  Future<void> _probeHost(
    String ip,
    NetworkDevice Function(String) deviceFor,
  ) async {
    await Future.wait([
      for (final port in scanPorts) _probePort(ip, port, deviceFor),
    ]);
  }

  Future<void> _probePort(
    String ip,
    int port,
    NetworkDevice Function(String) deviceFor,
  ) async {
    final watch = Stopwatch()..start();
    try {
      final socket = await Socket.connect(
        ip,
        port,
        timeout: const Duration(milliseconds: 350),
      );
      watch.stop();
      final d = deviceFor(ip);
      d.openPorts.add(port);
      d.responds = true;
      final ms = watch.elapsedMicroseconds / 1000.0;
      if (d.tcpPingMs == null || ms < d.tcpPingMs!) d.tcpPingMs = ms;
      socket.destroy();
    } on SocketException catch (e) {
      // Odmowa połączenia (RST) też dowodzi, że urządzenie odpowiada.
      final code = e.osError?.errorCode;
      if (code == 111 || code == 61 || code == 10061) {
        deviceFor(ip).responds = true;
      }
    } catch (_) {}
  }

  Future<void> _reverseDns(NetworkDevice d) async {
    try {
      final addr = await InternetAddress(d.ip)
          .reverse()
          .timeout(const Duration(milliseconds: 600));
      final host = addr.host;
      if (host.isNotEmpty && host != d.ip) {
        d.hostname = host.endsWith('.')
            ? host.substring(0, host.length - 1)
            : host;
      }
    } catch (_) {}
  }

  Future<void> _ssdpDiscover(NetworkDevice Function(String) deviceFor) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final responses = <String, SsdpResponse>{};
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        final text = utf8.decode(datagram.data, allowMalformed: true);
        final parsed = parseSsdpResponse(text, datagram.address.address);
        if (parsed != null) {
          responses['${parsed.fromIp}|${parsed.location}'] = parsed;
        }
      });
      for (final target in [
        'ssdp:all',
        'urn:schemas-upnp-org:device:InternetGatewayDevice:1',
        'urn:schemas-upnp-org:device:InternetGatewayDevice:2',
      ]) {
        final message =
            'M-SEARCH * HTTP/1.1\r\n'
            'HOST: 239.255.255.250:1900\r\n'
            'MAN: "ssdp:discover"\r\n'
            'MX: 2\r\n'
            'ST: $target\r\n'
            '\r\n';
        socket.send(
          utf8.encode(message),
          InternetAddress('239.255.255.250'),
          1900,
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 2800));
      await sub.cancel();

      // Opisy UPnP XML dla unikalnych lokalizacji (bez logowania).
      final locations = <String, String>{}; // location -> ip
      for (final r in responses.values) {
        final d = deviceFor(r.fromIp);
        d.responds = true;
        if (r.st != null && r.st!.contains('InternetGatewayDevice')) {
          d.upnpDeviceType = r.st;
        }
        if (r.location != null) locations[r.location!] = r.fromIp;
      }
      await Future.wait([
        for (final entry in locations.entries.take(24))
          _fetchUpnpDescription(entry.key, deviceFor(entry.value)),
      ]);
    } catch (_) {
      // SSDP niedostępne (np. brak zgody na sieć lokalną): skan TCP działa dalej.
    } finally {
      socket?.close();
    }
  }

  Future<void> _fetchUpnpDescription(
    String location,
    NetworkDevice device,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2)
      ..badCertificateCallback = (cert, host, port) => true;
    try {
      final request = await client
          .getUrl(Uri.parse(location))
          .timeout(const Duration(seconds: 2));
      final response = await request.close().timeout(
        const Duration(seconds: 2),
      );
      if (response.statusCode != 200) return;
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 2));
      final desc = parseUpnpDescription(body);
      device.friendlyName ??= desc.friendlyName;
      device.manufacturer ??= desc.manufacturer;
      device.modelName ??= desc.modelNumber != null && desc.modelName != null
          ? '${desc.modelName} ${desc.modelNumber}'
          : (desc.modelName ?? desc.modelNumber);
      if (desc.deviceType != null) device.upnpDeviceType ??= desc.deviceType;
      device.responds = true;
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _mdnsDiscover(NetworkDevice Function(String) deviceFor) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        final records = parseMdnsResponse(datagram.data);
        if (records.isEmpty) return;
        final d = deviceFor(datagram.address.address);
        d.responds = true;
        for (final record in records) {
          final name = record.name.toLowerCase();
          for (final service in mdnsServiceTypes) {
            if (name == '$service.local' || name.endsWith('.$service.local')) {
              d.services.add(service);
              // Nazwa instancji usługi bywa nazwą urządzenia.
              if (record.type == 12 && record.target != null) {
                final instance = record.target!.split('.').first;
                if (instance.isNotEmpty && !instance.startsWith('_')) {
                  d.friendlyName ??= instance;
                }
              }
            }
          }
          if (record.type == 33 && record.target != null) {
            final host = record.target!;
            if (host.endsWith('.local')) {
              d.hostname ??= host.substring(0, host.length - 6);
            }
          }
        }
      });
      for (final service in mdnsServiceTypes) {
        socket.send(
          buildMdnsQuery(service),
          InternetAddress('224.0.0.251'),
          5353,
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 2800));
      await sub.cancel();
    } catch (_) {
      // mDNS niedostępne: skan TCP/SSDP działa dalej.
    } finally {
      socket?.close();
    }
  }
}

/// Pomiar „ping” do urządzenia czasem nawiązania połączenia TCP
/// na pierwszy otwarty port. Oznaczany metodą w UI.
Future<double?> tcpPing(NetworkDevice device) async {
  final ports = device.openPorts.isEmpty ? [80] : device.openPorts.toList();
  double? best;
  for (final port in ports.take(3)) {
    final watch = Stopwatch()..start();
    try {
      final socket = await Socket.connect(
        device.ip,
        port,
        timeout: const Duration(seconds: 1),
      );
      watch.stop();
      final ms = watch.elapsedMicroseconds / 1000.0;
      if (best == null || ms < best) best = ms;
      socket.destroy();
    } catch (_) {}
  }
  return best;
}

// ------------------------------------------------------- rozpoznawanie routera

class PanelInfo {
  const PanelInfo({this.title, this.server, this.realm, this.scheme});
  final String? title;
  final String? server;
  final String? realm;
  final String? scheme;

  String get allText => '${title ?? ''} ${server ?? ''} ${realm ?? ''}'.trim();
}

/// Odczyt nagłówków i tytułu panelu WWW bramy, bez logowania.
/// Certyfikat self-signed panelu lokalnego akceptujemy tylko do odczytu
/// tytułu/nagłówków; nic nie wysyłamy.
Future<PanelInfo?> fetchPanelInfo(String gatewayIp) async {
  for (final scheme in ['http', 'https']) {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2)
      ..badCertificateCallback = (cert, host, port) => true;
    try {
      final request = await client
          .getUrl(Uri.parse('$scheme://$gatewayIp/'))
          .timeout(const Duration(seconds: 2));
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 2),
      );
      final server = response.headers.value('server');
      final auth = response.headers.value('www-authenticate');
      String? realm;
      if (auth != null) {
        realm = RegExp(r'realm="([^"]+)"').firstMatch(auth)?.group(1);
      }
      String? title;
      final body = await response
          .transform(utf8.decoder)
          .take(4)
          .join()
          .timeout(const Duration(seconds: 2));
      title = RegExp(
        r'<title[^>]*>([^<]+)</title>',
        caseSensitive: false,
      ).firstMatch(body)?.group(1)?.trim();
      if (title != null) title = _xmlUnescape(title);
      if (title != null || server != null || realm != null) {
        return PanelInfo(
          title: title,
          server: server,
          realm: realm,
          scheme: scheme,
        );
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }
  return null;
}

/// Źródło danej o sprzęcie w UI.
DataSource hardwareSource({required bool manual, required bool detected}) =>
    manual
    ? DataSource.manual
    : detected
    ? DataSource.detected
    : DataSource.noMeasurement;
