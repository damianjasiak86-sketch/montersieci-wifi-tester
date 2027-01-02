import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';

import 'hardware_db.dart';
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

  /// Ping ICMP z natywnego sweepu (Android), jeśli urządzenie odpowiedziało.
  double? icmpPingMs;

  /// Adres MAC z tabeli ARP, tylko gdy system go udostępni.
  String? macAddress;

  /// Nazwa z NetBIOS (Windows/SMB), jeśli odpowiedziała.
  String? netbiosName;

  /// Podstawy wykrycia obecności, np. „ping ICMP”, „wpis ARP po skanie”,
  /// „SSDP/UPnP”, „mDNS”, „NetBIOS”, „WS-Discovery”, „porty TCP”.
  final Set<String> detectionBasis = {};
  String? customName;
  String? note;

  bool get respondsToPing => icmpPingMs != null;
  bool get inArpTable => detectionBasis.contains('wpis ARP po skanie');

  /// Czytelna podstawa wykrycia do UI.
  String get detectionLabel => detectionBasis.isEmpty
      ? 'wykryte w sieci'
      : 'wykryte: ${detectionBasis.join(' · ')}';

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
    respondsToPing: respondsToPing,
    inArpTable: inArpTable,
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
  21 => 'FTP',
  22 => 'SSH',
  23 => 'Telnet',
  53 => 'DNS',
  80 => 'WWW',
  135 => 'Windows RPC',
  139 => 'NetBIOS/SMB',
  443 => 'WWW (HTTPS)',
  445 => 'SMB',
  554 => 'RTSP',
  631 => 'IPP (druk)',
  1883 => 'MQTT',
  3389 => 'Pulpit zdalny (RDP)',
  5000 => 'Panel NAS / UPnP',
  5001 => 'Panel NAS (HTTPS)',
  5060 => 'SIP (telefonia VoIP)',
  5900 => 'VNC',
  7000 => 'AirPlay',
  8000 => 'Panel / rejestrator',
  8009 => 'Chromecast',
  8080 => 'WWW (8080)',
  8123 => 'Home Assistant',
  8443 => 'WWW (HTTPS 8443)',
  9000 => 'Panel WWW (9000)',
  9100 => 'Druk sieciowy',
  10000 => 'Panel WWW (10000)',
  32400 => 'Plex',
  37777 => 'Rejestrator (Dahua)',
  49152 => 'UPnP',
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
  '_companion-link._tcp' => 'iPhone/iPad (mDNS)',
  '_sleep-proxy._udp' => 'iPhone/iPad/Mac (sleep proxy)',
  '_device-info._tcp' => 'Apple (mDNS)',
  '_raop._tcp' => 'AirPlay audio',
  '_spotify-connect._tcp' => 'Spotify Connect',
  '_androidtvremote2._tcp' => 'Android TV',
  '_amzn-wplay._tcp' => 'Fire TV',
  '_workstation._tcp' => 'Komputer (mDNS)',
  '_scanner._tcp' => 'Skaner (mDNS)',
  '_uscan._tcp' => 'Skaner (mDNS)',
  '_pdl-datastream._tcp' => 'Druk sieciowy (mDNS)',
  '_mqtt._tcp' => 'MQTT (mDNS)',
  '_matter._tcp' => 'Matter (mDNS)',
  '_rfb._tcp' => 'VNC (mDNS)',
  '_sftp-ssh._tcp' => 'SFTP/SSH (mDNS)',
  '_onvif' => 'Kamera ONVIF (WS-Discovery)',
  '_wsd' => 'WS-Discovery',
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
  bool respondsToPing = false,
  bool inArpTable = false,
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
  if (hasPort(554) || hasService('_rtsp._tcp') || hasService('_onvif')) {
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
      hasPort(515) ||
      hasService('_ipp._tcp') ||
      hasService('_printer._tcp') ||
      hasService('_pdl-datastream._tcp') ||
      hasService('_scanner._tcp') ||
      hasService('_uscan._tcp')) {
    return const DeviceClassification(
      DeviceType.printer,
      'wnioskowane: usługa druku sieciowego (9100/IPP/AirPrint)',
    );
  }
  if (hasService('_googlecast._tcp') ||
      hasService('_airplay._tcp') ||
      hasService('_androidtvremote2._tcp') ||
      hasService('_amzn-wplay._tcp') ||
      hasPort(7000) ||
      hasPort(8009) ||
      hasPort(8001) ||
      hasPort(3000)) {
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
  if (hasPort(62078) ||
      hasService('_companion-link._tcp') ||
      hasService('_sleep-proxy._udp')) {
    return const DeviceClassification(
      DeviceType.phone,
      'wnioskowane: port synchronizacji iPhone/iPad (62078)',
    );
  }
  if (hasPort(1883) ||
      hasPort(8123) ||
      hasService('_hap._tcp') ||
      hasService('_mqtt._tcp') ||
      hasService('_matter._tcp')) {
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
  if (hasPort(5060)) {
    return const DeviceClassification(
      DeviceType.phone,
      'wnioskowane: SIP 5060 (telefon VoIP / bramka telefoniczna)',
    );
  }
  if (hasPort(445) ||
      hasPort(139) ||
      hasPort(135) ||
      hasPort(3389) ||
      hasPort(5900) ||
      hasPort(22) ||
      hasService('_smb._tcp')) {
    return const DeviceClassification(
      DeviceType.computer,
      'wnioskowane: SMB/SSH/RDP/VNC (komputer, serwer lub zdalny dostęp)',
    );
  }
  if (hasPort(21)) {
    return const DeviceClassification(
      DeviceType.computer,
      'wnioskowane: FTP 21 (serwer plików, NAS albo rejestrator)',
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
      hasPort(8443) ||
      hasPort(9000) ||
      hasPort(10000) ||
      hasService('_http._tcp')) {
    return const DeviceClassification(
      DeviceType.webPanel,
      'wnioskowane: odpowiada panel WWW, typ niepewny',
    );
  }
  if (respondsToPing || inArpTable) {
    return DeviceClassification(
      DeviceType.unknown,
      respondsToPing
          ? 'odpowiada na ping, obecne w sieci, typ nieznany '
                '(brak otwartych usług)'
          : 'obecne w sieci (wpis ARP po skanie), typ nieznany '
                '(brak otwartych usług)',
    );
  }
  return const DeviceClassification(
    DeviceType.unknown,
    'brak podstaw do rozpoznania typu',
  );
}

/// Podsieć do skanu: z IP telefonu i prefiksu DHCP. Skanujemy całą
/// podsieć, ale maksymalnie /22 (1022 adresy), żeby czas skanu był
/// rozsądny. Przy sieci większej niż /22 skanujemy /22 wokół telefonu
/// i piszemy to wprost w UI. Mniejsze podsieci (np. /25) skanujemy
/// dokładnie w ich zakresie.
class ScanSubnet {
  const ScanSubnet({
    required this.base,
    required this.hosts,
    required this.limitedTo24,
    required this.description,
    required this.networkAddress,
    required this.prefix,
    required this.limited,
  });

  /// Trzy pierwsze oktety adresu sieci, np. „192.168.1” (zgodność wsteczna).
  final String base;
  final List<String> hosts;

  /// Dawna flaga ograniczenia do /24; teraz ograniczenie jest do /22.
  final bool limitedTo24;
  final String description;

  /// Adres sieci skanowanego zakresu, np. „192.168.52.0”.
  final String networkAddress;

  /// Prefiks skanowanego zakresu, np. 24.
  final int prefix;

  /// Czy zakres jest mniejszy niż prawdziwa podsieć telefonu.
  final bool limited;

  String get rangeLabel => '$networkAddress/$prefix';
}

int _ipToInt(List<int> parts) =>
    (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3];

String _intToIp(int value) =>
    '${(value >> 24) & 0xff}.${(value >> 16) & 0xff}.'
    '${(value >> 8) & 0xff}.${value & 0xff}';

ScanSubnet? scanSubnetFor(String? ipAddress, int? prefixLength) {
  if (ipAddress == null) return null;
  final parts = ipAddress.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((p) => p == null || p < 0 || p > 255)) {
    return null;
  }
  final octets = parts.cast<int>();
  var prefix = prefixLength ?? 24;
  if (prefix < 0 || prefix > 32) prefix = 24;
  // Maksymalny zakres skanu to /22; mniejsze podsieci skanujemy w całości.
  final scanPrefix = prefix < 22 ? 22 : (prefix > 30 ? 30 : prefix);
  final limited = prefix < 22;
  final mask = scanPrefix == 0
      ? 0
      : (0xffffffff << (32 - scanPrefix)) & 0xffffffff;
  final network = _ipToInt(octets) & mask;
  final hostCount = (1 << (32 - scanPrefix)) - 2;
  final hosts = [for (var i = 1; i <= hostCount; i++) _intToIp(network + i)];
  final networkAddress = _intToIp(network);
  final range = '$networkAddress/$scanPrefix';
  return ScanSubnet(
    base: networkAddress.split('.').take(3).join('.'),
    hosts: hosts,
    limitedTo24: limited,
    description: limited
        ? 'Skanuję $range wokół telefonu (${hosts.length} adresów). '
              'Prawdziwa sieć jest większa (prefiks /$prefix), więc '
              'urządzenia poza tym zakresem się nie pokażą.'
        : 'Skanuję $range (${hosts.length} adresów).',
    networkAddress: networkAddress,
    prefix: scanPrefix,
    limited: limited,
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
  '_device-info._tcp',
  '_raop._tcp',
  '_spotify-connect._tcp',
  '_androidtvremote2._tcp',
  '_amzn-wplay._tcp',
  '_workstation._tcp',
  '_afpovertcp._tcp',
  '_nfs._tcp',
  '_companion-link._tcp',
  '_sleep-proxy._udp',
  '_scanner._tcp',
  '_uscan._tcp',
  '_pdl-datastream._tcp',
  '_mqtt._tcp',
  '_matter._tcp',
  '_rfb._tcp',
  '_sftp-ssh._tcp',
  '_ftp._tcp',
  '_daap._tcp',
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

// ------------------------------------------------- ARP / NetBIOS / WS-Discovery

class ArpEntry {
  const ArpEntry({required this.ip, this.mac, required this.complete});
  final String ip;
  final String? mac;

  /// Flaga ATF_COM (0x2): wpis kompletny, urządzenie odpowiedziało na ARP.
  final bool complete;
}

/// Parsowanie /proc/net/arp (Linux/Android). Wpisy niekompletne
/// (flagi 0, MAC zerowy) odrzucamy — to adresy, które nie odpowiedziały.
List<ArpEntry> parseArpTable(String text) {
  final entries = <ArpEntry>[];
  for (final line in text.split('\n').skip(1)) {
    final fields = line.trim().split(RegExp(r'\s+'));
    if (fields.length < 4) continue;
    final ip = fields[0];
    if (!RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(ip)) continue;
    final flags =
        int.tryParse(fields[2].replaceFirst('0x', ''), radix: 16) ?? 0;
    final mac = fields[3].toLowerCase();
    final complete = flags & 0x2 != 0;
    if (!complete || mac == '00:00:00:00:00:00') continue;
    entries.add(
      ArpEntry(ip: ip, mac: mac.length == 17 ? mac : null, complete: true),
    );
  }
  return entries;
}

/// Zapytanie NetBIOS Name Service NBSTAT (UDP 137) o nazwy urządzenia.
/// Windows odpowiada nazwą komputera nawet bez otwartych portów TCP.
List<int> buildNetbiosQuery() {
  // Nazwa „*” zakodowana w formacie NetBIOS (półbajty + 'A').
  const encoded = 'CKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
  return [
    0x4d, 0x53, // id transakcji „MS”
    0x00, 0x00, // flagi: zapytanie
    0x00, 0x01, // qdcount
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, // an/ns/ar
    0x20, ...ascii.encode(encoded), 0x00,
    0x00, 0x21, // QTYPE NBSTAT
    0x00, 0x01, // QCLASS IN
  ];
}

/// Parsowanie odpowiedzi NBSTAT: lista nazw (komputer, grupa robocza…).
/// Zwraca nazwę stacji roboczej (typ 0x00, unikalna), jeśli jest.
String? parseNetbiosResponse(List<int> data) {
  try {
    if (data.length < 12) return null;
    int u16(int off) => (data[off] << 8) | data[off + 1];
    if (u16(6) < 1) return null; // brak odpowiedzi
    var offset = 12;
    // Pomiń pytania.
    for (var i = 0; i < u16(4); i++) {
      while (offset < data.length && data[offset] != 0) {
        offset += data[offset] + 1;
      }
      offset += 1 + 4;
    }
    // Rekord odpowiedzi: nazwa (34 bajty z kompresją albo pełna),
    // typ, klasa, TTL, długość danych.
    if (offset < data.length && data[offset] & 0xC0 == 0xC0) {
      offset += 2;
    } else {
      while (offset < data.length && data[offset] != 0) {
        offset += data[offset] + 1;
      }
      offset += 1;
    }
    if (offset + 10 > data.length) return null;
    final rdLength = u16(offset + 8);
    var pos = offset + 10;
    if (pos + rdLength > data.length || rdLength < 1) return null;
    final count = data[pos];
    pos += 1;
    String? workstation;
    String? firstUnique;
    for (var i = 0; i < count && pos + 18 <= data.length; i++) {
      final rawName = ascii.decode(
        data.sublist(pos, pos + 15),
        allowInvalid: true,
      );
      final name = rawName.trim();
      final type = data[pos + 15];
      final flags = u16(pos + 16);
      final isGroup = flags & 0x8000 != 0;
      if (name.isNotEmpty && !name.startsWith('\x01')) {
        if (type == 0x00 && !isGroup) workstation ??= name;
        if (!isGroup) firstUnique ??= name;
      }
      pos += 18;
    }
    return workstation ?? firstUnique;
  } catch (_) {
    return null;
  }
}

/// Zapytanie LLMNR (UDP 5355) o nazwę — Windows odpowiada na zapytanie
/// o własną nazwę komputera. Używamy go po poznaniu nazwy z NetBIOS/
/// odwrotnego DNS jako dodatkowego potwierdzenia obecności.
List<int> buildLlmnrQuery(String name) {
  final out = <int>[0x4c, 0x4c, 0x00, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0];
  for (final label in name.split('.')) {
    if (label.isEmpty) continue;
    out.add(label.length);
    out.addAll(ascii.encode(label));
  }
  out.add(0);
  out.addAll([0, 1, 0, 1]); // A / IN
  return out;
}

class WsdResponse {
  const WsdResponse({this.types, this.xaddrs, this.scopes});
  final String? types;
  final String? xaddrs;
  final String? scopes;
  bool get isCamera =>
      (types ?? '').contains('NetworkVideoTransmitter') ||
      (scopes ?? '').toLowerCase().contains('onvif');
}

/// Parsowanie odpowiedzi WS-Discovery (SOAP ProbeMatches):
/// kamery ONVIF, drukarki i urządzenia Windows WSD.
WsdResponse? parseWsdResponse(String xml) {
  String? tag(String local) {
    final m = RegExp(
      '<[^>]*:?$local[^>]*>([^<]+)</[^>]*:?$local>',
      caseSensitive: false,
    ).firstMatch(xml);
    final v = m?.group(1)?.trim();
    return (v == null || v.isEmpty) ? null : _xmlUnescape(v);
  }

  final types = tag('Types');
  final xaddrs = tag('XAddrs');
  final scopes = tag('Scopes');
  if (types == null && xaddrs == null && scopes == null) return null;
  return WsdResponse(types: types, xaddrs: xaddrs, scopes: scopes);
}

// -------------------------------------------------------------------- skaner

const scanPorts = [
  80, 443, 8080, 554, 8000, 37777, 22, 53, 445, 139, //
  9100, 631, 62078, 7000, 32400, 5000, 5001, 1883, 8123, //
  21, 23, 135, 3389, 5900, 5060, 8009, 8443, 9000, 10000, 49152,
  548, 1723, 2049, 5061, 7001, 8008, 8291, 8612, 8728, 8883, 9090,
  // TV/konsola, drukarka, rejestrator, Windows i telefon: porty, na
  // których te urządzenia odpowiadają, gdy ping i rozgłoszenia milczą.
  515, 2869, 3000, 34567, 3702, 5357, 5555, 6466, 8001, 8554, 8899,
];

/// Porty drugiej, wolniejszej próby dla adresów nadal niewidzianych:
/// najczęstsze usługi domu i firmy, z dłuższym czasem oczekiwania.
const secondPassPorts = [
  80, 443, 445, 139, 22, 53, 554, 8080, 9100, 631, 5000, 62078, //
  7000, 8009, 8000, 37777, 32400, 1883, 8123, 3389,
];

class ScanProgress {
  const ScanProgress({
    required this.checked,
    required this.total,
    required this.found,
    this.stage = 'Skanuję urządzenia',
  });
  final int checked;
  final int total;
  final int found;

  /// Nazwa bieżącego etapu skanu do UI, np. „Druga próba”.
  final String stage;
}

/// Liczniki metod skanu do kopiowalnej diagnostyki. Pusty wynik ma
/// pokazać, co faktycznie odpowiedziało, zamiast pustej listy bez słowa.
class ScanDiagnostics {
  const ScanDiagnostics({
    this.phoneIp,
    this.gatewayIp,
    this.range,
    this.pingReachable = 0,
    this.arpEntries = 0,
    this.tcpOpen = 0,
    this.tcpRefused = 0,
    this.ssdpResponses = 0,
    this.mdnsResponses = 0,
    this.netbiosResponses = 0,
    this.wsdResponses = 0,
    this.udpResponses = 0,
    this.llmnrResponses = 0,
    this.foundDevices = 0,
    this.checkedHosts = 0,
    this.durationMs = 0,
    this.secondPassHosts = 0,
    this.secondPassFound = 0,
    this.notes = const [],
    this.error,
  });
  final String? phoneIp;
  final String? gatewayIp;
  final String? range;
  final int pingReachable;
  final int arpEntries;
  final int tcpOpen;
  final int tcpRefused;
  final int ssdpResponses;
  final int mdnsResponses;
  final int netbiosResponses;
  final int wsdResponses;
  final int udpResponses;
  final int llmnrResponses;
  final int foundDevices;
  final int checkedHosts;
  final int durationMs;

  /// Adresy sprawdzone drugi raz i urządzenia znalezione dopiero wtedy.
  final int secondPassHosts;
  final int secondPassFound;

  /// Powody pominięcia/ograniczenia, np. zakres mniejszy niż podsieć.
  final List<String> notes;
  final String? error;

  String get durationLabel {
    if (durationMs <= 0) return 'nieznany';
    final seconds = durationMs / 1000;
    return '${seconds.toStringAsFixed(seconds < 10 ? 1 : 0)} s';
  }

  /// Krótka linia na ekran; szczegóły są w zwijanej diagnostyce.
  String get summary =>
      'Znaleziono urządzeń: $foundDevices '
      '(sprawdzono $checkedHosts adresów, czas skanu $durationLabel).';

  String get copyText {
    final lines = <String>[
      'Diagnostyka skanu MonterSieci',
      'IP telefonu: ${phoneIp ?? 'nieznane'}, brama: ${gatewayIp ?? 'nieznana'}',
      'Zakres skanu: ${range ?? 'nieznany'}, sprawdzone adresy: $checkedHosts',
      'Znalezione urządzenia: $foundDevices, czas skanu: $durationLabel',
      'Odpowiedziały urządzenia (unikalne adresy): ping ICMP $pingReachable, '
          'ARP $arpEntries, SSDP/UPnP $ssdpResponses, mDNS $mdnsResponses, '
          'NetBIOS $netbiosResponses, WS-Discovery $wsdResponses, '
          'UDP $udpResponses, LLMNR $llmnrResponses',
      'Porty TCP: otwarte $tcpOpen, odmowa połączenia $tcpRefused '
          '(odmowa też dowodzi obecności urządzenia)',
      'Druga wolniejsza próba: $secondPassHosts adresów, '
          'znalezione dopiero wtedy: $secondPassFound',
      for (final note in notes) 'Uwaga: $note',
      if (error != null) 'Błąd: $error',
    ];
    return lines.join('\n');
  }
}

class ScanResult {
  const ScanResult({
    required this.devices,
    required this.subnetDescription,
    required this.checkedHosts,
    this.networkFingerprint,
    this.diagnostics = const ScanDiagnostics(),
  });
  final List<NetworkDevice> devices;
  final String subnetDescription;
  final int checkedHosts;

  /// Odcisk sieci (RouterNetworkIdentity.fingerprint), w której zrobiono
  /// skan. Wynik skanu z innej sieci — np. porannego routera — nie może
  /// zasilać rozpoznania wieczornego routera o tym samym adresie bramy.
  final String? networkFingerprint;
  final ScanDiagnostics diagnostics;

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

  /// Natywny ping sweep ICMP (Android). Zwraca listę map
  /// {ip, reachable, ms}. Na iOS kanał nie obsługuje metody i zwracamy
  /// pustą listę — obecność wykrywają wtedy ARP/UDP/TCP z Darta.
  static Future<List<Map<dynamic, dynamic>>> pingSweep(
    List<String> hosts,
  ) async {
    try {
      final result = await _channel.invokeListMethod<dynamic>('pingSweep', {
        'hosts': hosts,
        'timeoutMs': 1100,
      });
      if (result == null) return const [];
      return result.whereType<Map<dynamic, dynamic>>().toList();
    } catch (_) {
      return const [];
    }
  }

  /// Tabela ARP systemu (Android, jeśli system pozwala ją odczytać).
  /// Zwraca listę map {ip, mac, flags}.
  static Future<List<Map<dynamic, dynamic>>> readArpTable() async {
    try {
      final result = await _channel.invokeListMethod<dynamic>('readArpTable');
      if (result == null) return const [];
      return result.whereType<Map<dynamic, dynamic>>().toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> setMulticastLock(bool acquire) async {
    try {
      await _channel.invokeMethod<void>('setMulticastLock', {
        'acquire': acquire,
      });
    } catch (_) {}
  }
}

/// Urządzenie wykryte choć jedną metodą zostaje na liście. Typ, hostname
/// ani brak otwartych portów nie są podstawą do odrzucenia wyniku.
bool isFoundDevice(NetworkDevice d) =>
    d.isGateway ||
    d.isSelf ||
    d.responds ||
    d.openPorts.isNotEmpty ||
    d.services.isNotEmpty ||
    d.friendlyName != null ||
    d.hostname != null ||
    d.netbiosName != null ||
    d.macAddress != null ||
    d.detectionBasis.isNotEmpty;

List<NetworkDevice> foundDevicesFrom(Map<String, NetworkDevice> byIp) =>
    byIp.values.where(isFoundDevice).toList();

/// Adresy do drugiej, wolniejszej próby: te, których żadna metoda
/// jeszcze nie wykryła. Urządzenie wykryte choć raz nie wraca do próby
/// i nie znika z listy.
List<String> unseenHosts(List<String> hosts, Map<String, NetworkDevice> byIp) =>
    hosts
        .where((ip) => !byIp.containsKey(ip) || !isFoundDevice(byIp[ip]!))
        .toList();

class DeviceScanner {
  bool _cancelled = false;
  void cancel() => _cancelled = true;

  Future<ScanResult> scan({
    required String? phoneIp,
    required int? prefixLength,
    required String? gatewayIp,
    String? networkFingerprint,
    void Function(ScanProgress)? onProgress,
  }) async {
    _cancelled = false;
    final scanWatch = Stopwatch()..start();
    final subnet = scanSubnetFor(phoneIp, prefixLength);
    if (subnet == null) {
      return ScanResult(
        devices: const [],
        subnetDescription:
            'Nie znam adresu IP telefonu, więc nie wiem, jaką podsieć '
            'skanować. Połącz telefon z WiFi klienta i odśwież ekran Start.',
        checkedHosts: 0,
        networkFingerprint: networkFingerprint,
        diagnostics: ScanDiagnostics(
          phoneIp: phoneIp,
          gatewayIp: gatewayIp,
          error: 'Brak adresu IP telefonu.',
        ),
      );
    }
    final byIp = <String, NetworkDevice>{};
    NetworkDevice deviceFor(String ip) =>
        byIp.putIfAbsent(ip, () => NetworkDevice(ip: ip));
    if (gatewayIp != null) {
      final gw = deviceFor(gatewayIp);
      gw.isGateway = true;
      gw.detectionBasis.add('brama z DHCP');
    }
    if (phoneIp != null) {
      final self = deviceFor(phoneIp);
      self.isSelf = true;
      self.responds = true;
      self.detectionBasis.add('ten telefon');
    }
    final hostSet = subnet.hosts.toSet();
    var pingReachable = 0;
    var arpEntries = 0;
    var tcpOpen = 0;
    var tcpRefused = 0;
    var ssdpResponses = 0;
    var mdnsResponses = 0;
    var netbiosResponses = 0;
    var wsdResponses = 0;
    var udpResponses = 0;
    var llmnrResponses = 0;
    var secondPassHosts = 0;
    var secondPassFound = 0;
    final pingIps = <String>{};
    final arpIps = <String>{};
    String? scanError;

    void report(int checked, [String stage = 'Skanuję urządzenia']) =>
        onProgress?.call(
          ScanProgress(
            checked: checked,
            total: subnet.hosts.length,
            found: byIp.values.where(_isFound).length,
            stage: stage,
          ),
        );

    await LocalStore.setMulticastLock(true);
    try {
      // 1) Usługi rozgłoszeniowe równolegle: SSDP/UPnP, mDNS, WS-Discovery.
      final ssdpFuture = _ssdpDiscover(deviceFor)
          .then((n) => ssdpResponses = n);
      final mdnsFuture = _mdnsDiscover(deviceFor)
          .then((n) => mdnsResponses = n);
      final wsdFuture = _wsdDiscover(deviceFor).then((n) => wsdResponses = n);

      // 2) Ping sweep ICMP (natywny na Androidzie). Komputer bez otwartych
      // portów odpowiada na ping albo przynajmniej na ARP, który ping
      // wywołuje — dlatego po sweepie czytamy tabelę ARP.
      Future<void> mergePing(List<String> hosts) async {
        final pingResults = await LocalStore.pingSweep(hosts);
        for (final entry in pingResults) {
          final ip = entry['ip'] as String?;
          if (ip == null || !hostSet.contains(ip)) continue;
          if (entry['reachable'] == true) {
            pingIps.add(ip);
            final d = deviceFor(ip);
            d.responds = true;
            d.detectionBasis.add('ping ICMP');
            final ms = entry['ms'];
            if (ms is num) d.icmpPingMs = ms.toDouble();
          }
        }
        pingReachable = pingIps.length;
      }

      Future<void> mergeArp() async {
        await _mergeArpTable(deviceFor, hostSet, arpIps);
        arpEntries = arpIps.length;
      }

      // ARP przed sweepem: urządzenia już znane systemowi po wcześniejszym
      // ruchu nie mogą zniknąć tylko dlatego, że teraz nie odpowiedzą.
      await mergeArp();
      report(0, 'Usługi w sieci i ping');
      await mergePing(subnet.hosts);
      await mergeArp();
      report(subnet.hosts.length ~/ 3, 'Usługi w sieci i ping');

      // 3) NetBIOS NBSTAT unicast do każdego adresu: nazwa komputera
      // Windows i potwierdzenie obecności niezależne od portów TCP.
      report(subnet.hosts.length ~/ 3, 'Nazwy i usługi UDP');
      netbiosResponses = await _netbiosDiscover(subnet.hosts, deviceFor);
      udpResponses = await _udpDiscover(subnet.hosts, deviceFor);
      await mergeArp();
      report(subnet.hosts.length ~/ 2, 'Nazwy i usługi UDP');

      // 4) Porty TCP do wszystkich adresów, z pulą równoległych połączeń.
      var checked = 0;
      report(subnet.hosts.length ~/ 2, 'Porty TCP');
      final tcpCounts = await _probeAllHosts(subnet.hosts, deviceFor, (done) {
        checked = done;
        if (done % 16 == 0 || done == subnet.hosts.length) {
          report(done, 'Porty TCP');
        }
      });
      tcpOpen += tcpCounts.$1;
      tcpRefused += tcpCounts.$2;
      report(checked, 'Porty TCP');

      await Future.wait([ssdpFuture, mdnsFuture, wsdFuture]);
      await mergeArp();

      // Późna runda rozgłoszeń: urządzenie uśpione na początku skanu
      // mogło obudzić się od pingu/TCP i dopiero teraz ogłosić usługi.
      // Bez tego nasłuchu taka odpowiedź ginęła.
      if (!_cancelled) {
        report(subnet.hosts.length, 'Usługi w sieci, druga runda');
        final late = await Future.wait([
          _ssdpDiscover(deviceFor),
          _mdnsDiscover(deviceFor),
          _wsdDiscover(deviceFor),
        ]);
        // Liczniki metod to unikalne adresy; późna runda dokłada tylko
        // urządzenia, których pierwsza runda nie widziała.
        ssdpResponses = _countBasis(byIp, 'SSDP/UPnP');
        mdnsResponses = _countBasis(byIp, 'mDNS');
        wsdResponses = _countBasis(byIp, 'WS-Discovery');
        assert(late.length == 3);
        await mergeArp();
      }

      // 5) Druga, wolniejsza próba tylko dla adresów nadal niewidzianych.
      // Wolne urządzenie/IoT może zgubić pierwszy ping albo odpowiedzieć
      // po dłuższym czasie; jedna próba nie wystarcza do uznania braku.
      final unseen = unseenHosts(subnet.hosts, byIp);
      secondPassHosts = unseen.length;
      if (unseen.isNotEmpty && !_cancelled) {
        report(subnet.hosts.length, 'Druga wolniejsza próba');
        final foundBefore = byIp.values.where(_isFound).length;
        await mergePing(unseen);
        await mergeArp();
        await _netbiosDiscover(unseen, deviceFor);
        await _udpDiscover(unseen, deviceFor);
        netbiosResponses = _countBasis(byIp, 'NetBIOS');
        udpResponses = _countUdpBasis(byIp);
        final retryCounts = await _probeAllHosts(
          unseen,
          deviceFor,
          (_) {},
          ports: secondPassPorts,
          timeout: const Duration(milliseconds: 950),
          workers: 96,
        );
        tcpOpen += retryCounts.$1;
        tcpRefused += retryCounts.$2;
        // Chwila na spóźnione odpowiedzi ARP/UDP po drugiej próbie.
        await Future<void>.delayed(const Duration(milliseconds: 800));
        await mergeArp();
        secondPassFound = byIp.values.where(_isFound).length - foundBefore;
        if (secondPassFound < 0) secondPassFound = 0;
      }
    } catch (e) {
      scanError = '$e';
    } finally {
      await LocalStore.setMulticastLock(false);
    }

    // Odwrotny DNS dla znalezionych bez nazwy, potem LLMNR o znane nazwy
    // i ostatni odczyt ARP. Każda metoda może dołożyć urządzenie do listy.
    var found = foundDevicesFrom(byIp);
    await Future.wait([
      for (final d in found)
        if (d.hostname == null) _reverseDns(d),
    ]);
    try {
      llmnrResponses = await _llmnrDiscover(
        found
            .map((d) => d.hostname ?? d.netbiosName)
            .whereType<String>()
            .toSet()
            .toList(),
        deviceFor,
      );
      await _mergeArpTable(deviceFor, hostSet, arpIps);
      arpEntries = arpIps.length;
    } catch (_) {}
    found = foundDevicesFrom(byIp);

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
    scanWatch.stop();
    final notes = <String>[
      if (subnet.limited)
        'Zakres skanu jest mniejszy niż prawdziwa podsieć telefonu; '
            'urządzenia poza zakresem ${subnet.rangeLabel} się nie pokażą.',
      if (found.length <= 2)
        'Znaleziono tylko bramę i telefon albo prawie nic: możliwa sieć '
            'gościnna, izolacja klientów albo inna podsieć/VLAN.',
      'Uśpione urządzenie, firewall, izolacja klientów albo inna '
          'podsieć/VLAN mogą ukryć urządzenie; brak na liście nie dowodzi, '
          'że go nie ma.',
    ];
    return ScanResult(
      devices: found,
      subnetDescription: subnet.description,
      checkedHosts: subnet.hosts.length,
      networkFingerprint: networkFingerprint,
      diagnostics: ScanDiagnostics(
        phoneIp: phoneIp,
        gatewayIp: gatewayIp,
        range: subnet.rangeLabel,
        pingReachable: pingReachable,
        arpEntries: arpEntries,
        tcpOpen: tcpOpen,
        tcpRefused: tcpRefused,
        ssdpResponses: ssdpResponses,
        mdnsResponses: mdnsResponses,
        netbiosResponses: netbiosResponses,
        wsdResponses: wsdResponses,
        udpResponses: udpResponses,
        llmnrResponses: llmnrResponses,
        foundDevices: found.length,
        checkedHosts: subnet.hosts.length,
        durationMs: scanWatch.elapsedMilliseconds,
        secondPassHosts: secondPassHosts,
        secondPassFound: secondPassFound,
        notes: notes,
        error: scanError,
      ),
    );
  }

  bool _isFound(NetworkDevice d) => isFoundDevice(d);

  /// Unikalne urządzenia wykryte daną metodą, do diagnostyki.
  int _countBasis(Map<String, NetworkDevice> byIp, String basis) =>
      byIp.values.where((d) => d.detectionBasis.contains(basis)).length;

  int _countUdpBasis(Map<String, NetworkDevice> byIp) => byIp.values
      .where((d) => d.detectionBasis.any((b) => b.startsWith('UDP ')))
      .length;

  Future<int> _mergeArpTable(
    NetworkDevice Function(String) deviceFor,
    Set<String> hostSet, [
    Set<String>? seenIps,
  ]) async {
    final entries = await LocalStore.readArpTable();
    var counted = 0;
    for (final entry in entries) {
      final ip = entry['ip'] as String?;
      if (ip == null || !hostSet.contains(ip)) continue;
      final d = deviceFor(ip);
      final mac = entry['mac'] as String?;
      if (mac != null && mac != '00:00:00:00:00:00') d.macAddress ??= mac;
      // Kompletny wpis ARP po sweepie = urządzenie odpowiedziało na ARP,
      // czyli jest obecne w sieci, nawet jeśli firewall blokuje ping/TCP.
      if (seenIps == null || seenIps.add(ip)) counted++;
      d.responds = true;
      d.detectionBasis.add('wpis ARP po skanie');
    }
    return counted;
  }

  Future<int> _netbiosDiscover(
    List<String> hosts,
    NetworkDevice Function(String) deviceFor,
  ) async {
    RawDatagramSocket? socket;
    final responders = <String>{};
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        responders.add(datagram.address.address);
        final d = deviceFor(datagram.address.address);
        d.responds = true;
        d.detectionBasis.add('NetBIOS');
        final name = parseNetbiosResponse(datagram.data);
        if (name != null) {
          d.netbiosName ??= name;
          d.hostname ??= name;
        }
      });
      final query = buildNetbiosQuery();
      for (var round = 0; round < 2; round++) {
        for (final ip in hosts) {
          if (_cancelled) break;
          socket.send(query, InternetAddress(ip), 137);
        }
        await Future<void>.delayed(const Duration(milliseconds: 1100));
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await sub.cancel();
    } catch (_) {
      // NetBIOS niedostępny: pozostałe metody działają dalej.
    } finally {
      socket?.close();
    }
    return responders.length;
  }

  /// Unicast UDP do każdego adresu: DNS (53), SSDP (1900) i mDNS (5353).
  /// Odpowiedź z dowolnego portu dowodzi obecności, także gdy TCP jest
  /// filtrowane. Zapytania są tylko odczytowe i bez logowania.
  Future<int> _udpDiscover(
    List<String> hosts,
    NetworkDevice Function(String) deviceFor,
  ) async {
    RawDatagramSocket? socket;
    final responders = <String>{};
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        final ip = datagram.address.address;
        if (!hosts.contains(ip)) return;
        responders.add(ip);
        final d = deviceFor(ip);
        d.responds = true;
        d.detectionBasis.add('UDP ${datagram.port}');
        if (datagram.port == 53) d.services.add('_dns-udp');
      });
      // Zapytanie DNS o rekord A dla "." — serwer DNS odpowiada błędem
      // albo danymi, ale sama odpowiedź potwierdza obecność.
      final dnsQuery = <int>[
        0x4d,
        0x53,
        0x01,
        0x00,
        0,
        1,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
        1,
      ];
      final ssdpQuery = utf8.encode(
        'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n'
        'MAN: "ssdp:discover"\r\nMX: 1\r\nST: ssdp:all\r\n\r\n',
      );
      final mdnsQuery = buildMdnsQuery('_http._tcp');
      // Dodatkowe sondy UDP tylko do odczytu: NTP (123), SNMP (161),
      // SIP (5060) i WS-Discovery unicast (3702). Odpowiedź z dowolnej
      // dowodzi obecności, np. telefonu VoIP, drukarki albo kamery,
      // które nie odpowiadają na DNS/SSDP/mDNS.
      final ntpQuery = <int>[0x1b, ...List<int>.filled(47, 0)];
      final snmpQuery = <int>[
        0x30, 0x26, 0x02, 0x01, 0x00, 0x04, 0x06, //
        ...'public'.codeUnits,
        0xa0, 0x19, 0x02, 0x04, 0x4d, 0x53, 0x00, 0x01, 0x02, 0x01, 0x00,
        0x02, 0x01, 0x00, 0x30, 0x0b, 0x30, 0x09, 0x06, 0x05, 0x2b, 0x06,
        0x01, 0x02, 0x01, 0x05, 0x00,
      ];
      final sipQuery = utf8.encode(
        'OPTIONS sip:probe SIP/2.0\r\nVia: SIP/2.0/UDP probe\r\n'
        'Max-Forwards: 0\r\nTo: <sip:probe>\r\nFrom: <sip:probe>\r\n'
        'Call-ID: montersieci\r\nCSeq: 1 OPTIONS\r\n'
        'Content-Length: 0\r\n\r\n',
      );
      final wsdProbe = utf8.encode(
        '<?xml version="1.0" encoding="utf-8"?>'
        '<soap:Envelope xmlns:soap="http://www.w3.org/2003/05/soap-envelope" '
        'xmlns:wsa="http://schemas.xmlsoap.org/ws/2004/08/addressing" '
        'xmlns:wsd="http://schemas.xmlsoap.org/ws/2005/04/discovery">'
        '<soap:Header>'
        '<wsa:Action>http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</wsa:Action>'
        '<wsa:MessageID>urn:uuid:montersieci-probe</wsa:MessageID>'
        '<wsa:To>urn:schemas-xmlsoap-org:ws:2005/04:discovery</wsa:To>'
        '</soap:Header><soap:Body><wsd:Probe/></soap:Body></soap:Envelope>',
      );
      for (var round = 0; round < 2; round++) {
        var sent = 0;
        for (final ip in hosts) {
          if (_cancelled) break;
          final address = InternetAddress(ip);
          socket.send(dnsQuery, address, 53);
          socket.send(ssdpQuery, address, 1900);
          socket.send(mdnsQuery, address, 5353);
          socket.send(ntpQuery, address, 123);
          socket.send(snmpQuery, address, 161);
          socket.send(sipQuery, address, 5060);
          socket.send(wsdProbe, address, 3702);
          sent++;
          if (sent % 64 == 0) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 1100));
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await sub.cancel();
    } catch (_) {
      // UDP niedostępne: pozostałe metody działają dalej.
    } finally {
      socket?.close();
    }
    return responders.length;
  }

  /// LLMNR o znane nazwy komputerów (z NetBIOS/odwrotnego DNS).
  Future<int> _llmnrDiscover(
    List<String> names,
    NetworkDevice Function(String) deviceFor,
  ) async {
    final clean = names
        .map((n) => n.split('.').first.trim())
        .where((n) => n.isNotEmpty && n.length <= 63)
        .toSet()
        .take(64)
        .toList();
    if (clean.isEmpty) return 0;
    RawDatagramSocket? socket;
    final responders = <String>{};
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        responders.add(datagram.address.address);
        final d = deviceFor(datagram.address.address);
        d.responds = true;
        d.detectionBasis.add('LLMNR');
      });
      for (var round = 0; round < 2; round++) {
        for (final name in clean) {
          socket.send(
            buildLlmnrQuery(name),
            InternetAddress('224.0.0.252'),
            5355,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
      await sub.cancel();
    } catch (_) {
    } finally {
      socket?.close();
    }
    return responders.length;
  }

  Future<int> _wsdDiscover(NetworkDevice Function(String) deviceFor) async {
    RawDatagramSocket? socket;
    final responders = <String>{};
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        final xml = utf8.decode(datagram.data, allowMalformed: true);
        final parsed = parseWsdResponse(xml);
        if (parsed == null) return;
        responders.add(datagram.address.address);
        final d = deviceFor(datagram.address.address);
        d.responds = true;
        d.detectionBasis.add('WS-Discovery');
        d.services.add(parsed.isCamera ? '_onvif' : '_wsd');
      });
      final probe =
          '<?xml version="1.0" encoding="utf-8"?>'
          '<soap:Envelope xmlns:soap="http://www.w3.org/2003/05/soap-envelope" '
          'xmlns:wsa="http://schemas.xmlsoap.org/ws/2004/08/addressing" '
          'xmlns:wsd="http://schemas.xmlsoap.org/ws/2005/04/discovery">'
          '<soap:Header>'
          '<wsa:Action>http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</wsa:Action>'
          '<wsa:MessageID>urn:uuid:montersieci-probe</wsa:MessageID>'
          '<wsa:To>urn:schemas-xmlsoap-org:ws:2005:04:discovery</wsa:To>'
          '</soap:Header><soap:Body><wsd:Probe/></soap:Body></soap:Envelope>';
      for (var round = 0; round < 2; round++) {
        socket.send(
          utf8.encode(probe),
          InternetAddress('239.255.255.250'),
          3702,
        );
        await Future<void>.delayed(const Duration(milliseconds: 1400));
      }
      await Future<void>.delayed(const Duration(milliseconds: 900));
      await sub.cancel();
    } catch (_) {
      // WS-Discovery niedostępne: pozostałe metody działają dalej.
    } finally {
      socket?.close();
    }
    return responders.length;
  }

  /// Porty TCP dla wszystkich adresów z pulą maks. 96 równoległych prób,
  /// żeby skan /22 nie zalał telefonu ani routera tysiącami socketów naraz.
  Future<(int, int)> _probeAllHosts(
    List<String> hosts,
    NetworkDevice Function(String) deviceFor,
    void Function(int checkedHosts) onChecked, {
    List<int> ports = scanPorts,
    Duration timeout = const Duration(milliseconds: 500),
    int workers = 128,
  }) async {
    // Kolejność portami, nie adresami: najpierw najczęstszy port do
    // wszystkich adresów, więc urządzenia pokazują się wcześnie i skan
    // przerwany roamowaniem mesh nie traci całego wyniku.
    final tasks = <(String, int)>[
      for (final port in ports)
        for (final ip in hosts) (ip, port),
    ];
    final remainingPerHost = <String, int>{
      for (final ip in hosts) ip: ports.length,
    };
    var checkedHosts = 0;
    var open = 0;
    var refused = 0;
    var index = 0;
    Future<void> worker() async {
      while (index < tasks.length && !_cancelled) {
        final (ip, port) = tasks[index++];
        final outcome = await _probePort(ip, port, deviceFor, timeout);
        if (outcome == 1) open++;
        if (outcome == 2) refused++;
        final left = (remainingPerHost[ip] ?? 1) - 1;
        remainingPerHost[ip] = left;
        if (left == 0) {
          checkedHosts++;
          onChecked(checkedHosts);
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < workers && i < tasks.length; i++) worker(),
    ]);
    return (open, refused);
  }

  /// 1 = port otwarty, 2 = odmowa (urządzenie odpowiada), 0 = cisza.
  Future<int> _probePort(
    String ip,
    int port,
    NetworkDevice Function(String) deviceFor, [
    Duration timeout = const Duration(milliseconds: 500),
  ]) async {
    final watch = Stopwatch()..start();
    try {
      final socket = await Socket.connect(ip, port, timeout: timeout);
      watch.stop();
      final d = deviceFor(ip);
      d.openPorts.add(port);
      d.responds = true;
      d.detectionBasis.add('porty TCP');
      final ms = watch.elapsedMicroseconds / 1000.0;
      if (d.tcpPingMs == null || ms < d.tcpPingMs!) d.tcpPingMs = ms;
      socket.destroy();
      return 1;
    } on SocketException catch (e) {
      // Odmowa połączenia (RST) też dowodzi, że urządzenie odpowiada.
      final code = e.osError?.errorCode;
      if (code == 111 || code == 61 || code == 10061) {
        final d = deviceFor(ip);
        d.responds = true;
        d.detectionBasis.add('porty TCP');
        return 2;
      }
    } catch (_) {}
    return 0;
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

  Future<int> _ssdpDiscover(NetworkDevice Function(String) deviceFor) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final responses = <String, SsdpResponse>{};
      _ssdpCount = 0;
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        final text = utf8.decode(datagram.data, allowMalformed: true);
        final parsed = parseSsdpResponse(text, datagram.address.address);
        if (parsed != null) {
          _ssdpCount++;
          responses['${parsed.fromIp}|${parsed.location}'] = parsed;
        }
      });
      for (final target in [
        'ssdp:all',
        'upnp:rootdevice',
        'urn:schemas-upnp-org:device:InternetGatewayDevice:1',
        'urn:schemas-upnp-org:device:InternetGatewayDevice:2',
        'urn:schemas-upnp-org:service:WANIPConnection:1',
        'urn:schemas-upnp-org:service:WANPPPConnection:1',
        'urn:schemas-upnp-org:device:MediaRenderer:1',
        'urn:schemas-upnp-org:device:MediaServer:1',
        'urn:schemas-upnp-org:device:Basic:1',
        'urn:dial-multiscreen-org:service:dial:1',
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
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      // Powtórka: pojedynczy pakiet UDP łatwo ginie w WiFi.
      for (final target in [
        'ssdp:all',
        'upnp:rootdevice',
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
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      await sub.cancel();

      // Opisy UPnP XML dla unikalnych lokalizacji (bez logowania).
      final locations = <String, String>{}; // location -> ip
      for (final r in responses.values) {
        final d = deviceFor(r.fromIp);
        d.responds = true;
        d.detectionBasis.add('SSDP/UPnP');
        if (r.st != null && r.st!.contains('InternetGatewayDevice')) {
          d.upnpDeviceType = r.st;
        }
        // Nagłówek SERVER bywa jedyną wskazówką producenta routera.
        if (r.server != null) d.panelServer ??= r.server;
        if (r.location != null) locations[r.location!] = r.fromIp;
      }
      _ssdpCount = responses.values.map((r) => r.fromIp).toSet().length;
      await Future.wait([
        for (final entry in locations.entries.take(24))
          _fetchUpnpDescription(entry.key, deviceFor(entry.value)),
      ]);
    } catch (_) {
      // SSDP niedostępne (np. brak zgody na sieć lokalną): skan działa dalej.
    } finally {
      socket?.close();
    }
    return _ssdpCount;
  }

  int _ssdpCount = 0;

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
      device.detectionBasis.add('SSDP/UPnP');
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  Future<int> _mdnsDiscover(NetworkDevice Function(String) deviceFor) async {
    RawDatagramSocket? socket;
    final responders = <String>{};
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        final records = parseMdnsResponse(datagram.data);
        if (records.isEmpty) return;
        responders.add(datagram.address.address);
        final d = deviceFor(datagram.address.address);
        d.responds = true;
        d.detectionBasis.add('mDNS');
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
      for (var round = 0; round < 2; round++) {
        for (final service in mdnsServiceTypes) {
          socket.send(
            buildMdnsQuery(service),
            InternetAddress('224.0.0.251'),
            5353,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      }
      await Future<void>.delayed(const Duration(milliseconds: 900));
      await sub.cancel();
    } catch (_) {
      // mDNS niedostępne: pozostałe metody działają dalej.
    } finally {
      socket?.close();
    }
    return responders.length;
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
  const PanelInfo({
    this.title,
    this.server,
    this.realm,
    this.scheme,
    this.port,
    this.certSubject,
    this.certIssuer,
    this.cookieNames,
    this.redirectLocation,
    this.bodyText,
    this.path,
    this.faviconHash,
    this.statusCode,
  });
  final String? title;
  final String? server;
  final String? realm;
  final String? scheme;
  final int? port;
  final String? certSubject;
  final String? certIssuer;
  final String? cookieNames;
  final String? redirectLocation;

  /// Początek treści strony (strona logowania), tylko do parsowania
  /// wskazówek typu LuCI/OpenWrt; nie pokazujemy go w UI wprost.
  final String? bodyText;
  final String? path;
  final String? faviconHash;
  final int? statusCode;

  String get allText => [
    title,
    server,
    realm,
    certSubject,
    certIssuer,
    cookieNames,
    redirectLocation,
    bodyText,
    path,
    faviconHash,
  ].whereType<String>().join(' ').trim();

  /// Czytelny opis do UI.
  String get displayText {
    final parts = <String>[
      ?title,
      if (server != null) 'serwer: $server',
      if (realm != null) 'realm: $realm',
      if (certSubject != null) 'certyfikat: $certSubject',
      if (faviconHash != null) 'favicon: $faviconHash',
    ];
    return parts.isEmpty ? 'brak tytułu/nagłówków' : parts.join(' · ');
  }
}

/// Odczyt nagłówków i tytułu panelu WWW bramy, bez logowania.
/// Zwykłe routery konsumenckie często przekierowują HTTP -> HTTPS,
/// mają certyfikat self-signed, panel na 8080/8443/4444 albo stronę
/// logowania bez <title>, ale z nagłówkiem Server / WWW-Authenticate.
/// Obsługujemy to wszystko; certyfikat akceptujemy tylko do odczytu
/// tytułu/nagłówków panelu lokalnego, nic nie wysyłamy.
Future<PanelInfo?> fetchPanelInfo(String gatewayIp) async {
  const attempts = <(String, int, String)>[
    ('http', 80, '/'),
    ('http', 80, '/cgi-bin/luci/'),
    ('https', 443, '/'),
    ('https', 443, '/cgi-bin/luci/'),
    ('http', 8080, '/'),
    ('https', 8443, '/'),
    ('https', 4444, '/'),
    ('http', 8000, '/'),
    ('http', 80, '/currentsetting.htm'),
    ('http', 80, '/api/device/information'),
    ('http', 80, '/cgi-bin/luci/api/xqsystem/init_info'),
    ('http', 80, '/getBasicInformation'),
  ];
  PanelInfo? best;
  for (final (scheme, port, path) in attempts) {
    final info = await _fetchPanelOnce(gatewayIp, scheme, port, path);
    if (info == null) continue;
    // Tytuł strony to najsilniejsza wskazówka — zwracamy od razu.
    if (info.title != null && info.title!.trim().isNotEmpty) return info;
    best ??= info;
    if (info.allText.isNotEmpty) best = info;
  }
  return best;
}

Future<PanelInfo?> _fetchPanelOnce(
  String gatewayIp,
  String scheme,
  int port,
  String path, {
  int redirectsLeft = 3,
}) async {
  String? certSubject;
  String? certIssuer;
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 2)
    ..badCertificateCallback = (cert, host, p) {
      certSubject = cert.subject;
      certIssuer = cert.issuer;
      return true;
    };
  try {
    final uri = Uri(scheme: scheme, host: gatewayIp, port: port, path: path);
    final request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 2));
    request.followRedirects = false;
    request.headers.set('User-Agent', 'MonterSieci-WiFi-Tester');
    final response = await request.close().timeout(const Duration(seconds: 2));
    final server = response.headers.value('server');
    final auth = response.headers.value('www-authenticate');
    String? realm;
    if (auth != null) {
      realm =
          RegExp(r'realm="?([^",]+)"?').firstMatch(auth)?.group(1)?.trim() ??
          auth;
    }
    final cookies = response.headers['set-cookie'];
    final cookieNames = cookies
        ?.map((c) => c.split('=').first.trim())
        .where((c) => c.isNotEmpty)
        .join(', ');
    final location = response.headers.value('location');
    var body = await response
        .transform(utf8.decoder)
        .take(24)
        .join()
        .timeout(const Duration(seconds: 2));
    if (body.length > 24000) body = body.substring(0, 24000);
    var title = RegExp(
      r'<title[^>]*>([^<]+)</title>',
      caseSensitive: false,
    ).firstMatch(body)?.group(1)?.trim();
    // Meta refresh / przekierowanie w treści strony logowania.
    final metaRefresh = RegExp(
      r'url=([^"\x27 >]+)',
      caseSensitive: false,
    ).firstMatch(body)?.group(1);
    if (title != null) title = _xmlUnescape(title);

    final info = PanelInfo(
      title: (title == null || title.isEmpty) ? null : title,
      server: server,
      realm: realm,
      scheme: scheme,
      port: port,
      certSubject: certSubject,
      certIssuer: certIssuer,
      cookieNames: (cookieNames == null || cookieNames.isEmpty)
          ? null
          : cookieNames,
      redirectLocation: location ?? metaRefresh,
      bodyText: body.isEmpty ? null : body,
      path: path,
      statusCode: response.statusCode,
    );

    // Przekierowanie (typowe HTTP -> HTTPS na routerze): idź za nim
    // w obrębie tego samego adresu bramy, bez logowania.
    final target = location ?? metaRefresh;
    if (redirectsLeft > 0 &&
        target != null &&
        (response.statusCode >= 300 && response.statusCode < 400 ||
            metaRefresh != null)) {
      final resolved = uri.resolve(target);
      if (resolved.host == gatewayIp) {
        final followed = await _fetchPanelOnce(
          gatewayIp,
          resolved.scheme,
          resolved.hasPort
              ? resolved.port
              : (resolved.scheme == 'https' ? 443 : 80),
          resolved.path.isEmpty ? '/' : resolved.path,
          redirectsLeft: redirectsLeft - 1,
        );
        if (followed != null && followed.allText.isNotEmpty) {
          return PanelInfo(
            title: followed.title ?? info.title,
            server: followed.server ?? info.server,
            realm: followed.realm ?? info.realm,
            scheme: followed.scheme,
            port: followed.port,
            certSubject: followed.certSubject ?? info.certSubject,
            certIssuer: followed.certIssuer ?? info.certIssuer,
            cookieNames: followed.cookieNames ?? info.cookieNames,
            redirectLocation: info.redirectLocation,
            bodyText: followed.bodyText ?? info.bodyText,
            path: followed.path ?? info.path,
            statusCode: followed.statusCode ?? info.statusCode,
          );
        }
      }
    }
    return info.allText.isEmpty ? null : info;
  } catch (_) {
    // Port zamknięty / brak panelu na tym porcie: próbujemy następny.
    if (certSubject != null || certIssuer != null) {
      return PanelInfo(
        scheme: scheme,
        port: port,
        certSubject: certSubject,
        certIssuer: certIssuer,
      );
    }
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Baner SSH bramy (pierwsza linia po połączeniu, bez logowania).
/// Np. MikroTik: „SSH-2.0-ROSSSH”, część routerów podaje model/system.
Future<String?> fetchSshBanner(String gatewayIp) async {
  Socket? socket;
  try {
    socket = await Socket.connect(
      gatewayIp,
      22,
      timeout: const Duration(seconds: 2),
    );
    final data = await socket.first.timeout(const Duration(seconds: 2));
    final line = utf8
        .decode(data, allowMalformed: true)
        .split('\n')
        .first
        .trim();
    return line.isEmpty ? null : line;
  } catch (_) {
    return null;
  } finally {
    socket?.destroy();
  }
}

class GatewayInfo {
  const GatewayInfo({this.panel, this.sshBanner});
  final PanelInfo? panel;
  final String? sshBanner;
  String get allText => '${panel?.allText ?? ''} ${sshBanner ?? ''}'.trim();
}

String faviconHashOf(List<int> bytes) {
  var hash = 0x811c9dc5;
  for (final b in bytes) {
    hash ^= b;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return 'fnv1a-${hash.toRadixString(16).padLeft(8, '0')}-${bytes.length}B';
}

Future<String?> fetchFaviconHash(String gatewayIp) async {
  for (final (scheme, port) in const [('http', 80), ('https', 443)]) {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2)
      ..badCertificateCallback = (cert, host, p) => true;
    try {
      final req = await client
          .getUrl(
            Uri(
              scheme: scheme,
              host: gatewayIp,
              port: port,
              path: '/favicon.ico',
            ),
          )
          .timeout(const Duration(seconds: 2));
      final resp = await req.close().timeout(const Duration(seconds: 2));
      if (resp.statusCode >= 400) continue;
      final bytes = <int>[];
      await for (final chunk in resp.timeout(const Duration(seconds: 2))) {
        bytes.addAll(chunk);
        if (bytes.length > 131072) break;
      }
      if (bytes.isNotEmpty) return faviconHashOf(bytes);
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }
  return null;
}

/// Pełne rozpoznanie bramy bez logowania: panel WWW + baner SSH.
Future<GatewayInfo> fetchGatewayInfo(String gatewayIp) async {
  final results = await Future.wait([
    fetchPanelInfo(gatewayIp),
    fetchSshBanner(gatewayIp),
    fetchFaviconHash(gatewayIp),
  ]);
  var panel = results[0] as PanelInfo?;
  final favicon = results[2] as String?;
  if (favicon != null) {
    panel = PanelInfo(
      title: panel?.title,
      server: panel?.server,
      realm: panel?.realm,
      scheme: panel?.scheme,
      port: panel?.port,
      certSubject: panel?.certSubject,
      certIssuer: panel?.certIssuer,
      cookieNames: panel?.cookieNames,
      redirectLocation: panel?.redirectLocation,
      bodyText: panel?.bodyText,
      path: panel?.path,
      faviconHash: favicon,
      statusCode: panel?.statusCode,
    );
  }
  return GatewayInfo(panel: panel, sshBanner: results[1] as String?);
}

// ------------------------------------------- firmware vs model (OpenWrt)

/// Rozpoznane oprogramowanie routera, osobno od modelu sprzętu.
/// Np. OpenWrt LuCI może działać na sprzęcie wielu producentów, więc
/// wykrycie LuCI nie mówi, jaki to model.
class FirmwareInfo {
  const FirmwareInfo({
    required this.name,
    this.version,
    required this.basis,
    required this.confidence,
  });
  final String name;
  final String? version;
  final String basis;

  /// wysoka / średnia / niska
  final String confidence;

  String get displayName => version == null ? name : '$name $version';
}

/// Wykrywanie oprogramowania z tekstu panelu/SSH/UPnP, bez logowania.
/// Rozpoznaje m.in. stronę logowania LuCI (/cgi-bin/luci, /luci-static/,
/// ciasteczko sysauth, stopkę „Powered by LuCI openwrt-… branch”).
FirmwareInfo? detectFirmware(String? text) {
  if (text == null || text.trim().isEmpty) return null;
  final t = text.toLowerCase();
  final isLuci =
      t.contains('luci') ||
      t.contains('/cgi-bin/luci') ||
      t.contains('luci-static') ||
      t.contains('sysauth');
  if (isLuci || t.contains('openwrt')) {
    String? version;
    final branch = RegExp(r'openwrt[- ](\d+\.\d+(?:\.\d+)?)').firstMatch(t);
    final release = RegExp(r'openwrt\s+(\d+\.\d+\.\d+)').firstMatch(t);
    version = release?.group(1) ?? branch?.group(1);
    return FirmwareInfo(
      name: 'OpenWrt LuCI',
      version: version,
      basis: isLuci
          ? 'wykryte z panelu WWW (strona logowania LuCI)'
          : 'wykryte z odpowiedzi urządzenia (OpenWrt)',
      confidence: 'wysoka',
    );
  }
  if (t.contains('routeros') || t.contains('rosssh') || t.contains('webfig')) {
    return const FirmwareInfo(
      name: 'MikroTik RouterOS',
      basis: 'wykryte z panelu WWW / banera SSH',
      confidence: 'wysoka',
    );
  }
  if (t.contains('sfos') || t.contains('sophos')) {
    return const FirmwareInfo(
      name: 'Sophos SFOS',
      basis: 'wykryte z panelu WWW',
      confidence: 'wysoka',
    );
  }
  if (t.contains('opnsense')) {
    return const FirmwareInfo(
      name: 'OPNsense',
      basis: 'wykryte z panelu WWW',
      confidence: 'wysoka',
    );
  }
  if (t.contains('pfsense')) {
    return const FirmwareInfo(
      name: 'pfSense',
      basis: 'wykryte z panelu WWW',
      confidence: 'wysoka',
    );
  }
  if (t.contains('asuswrt')) {
    return const FirmwareInfo(
      name: 'ASUSWRT',
      basis: 'wykryte z panelu WWW',
      confidence: 'średnia',
    );
  }
  if (t.contains('fritz!os') || t.contains('fritzbox')) {
    return const FirmwareInfo(
      name: 'FRITZ!OS',
      basis: 'wykryte z panelu WWW',
      confidence: 'średnia',
    );
  }
  return null;
}

/// Producent z prefiksu MAC (OUI), tylko jako wskazówka: OUI mówi
/// o producencie interfejsu, nie o modelu. Lista celowo krótka
/// i tylko z pewnymi prefiksami; brak wpisu = brak wskazówki.
String? ouiManufacturer(String? mac) {
  if (mac == null) return null;
  final hex = mac.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
  if (hex.length < 6) return null;
  const oui = <String, String>{
    '50C7BF': 'TP-Link',
    'E848B8': 'TP-Link',
    '98DAC4': 'TP-Link',
    '286C07': 'Xiaomi',
    '640980': 'Xiaomi',
    '1C872C': 'ASUS',
    '2C56DC': 'ASUS',
    'AC9E17': 'ASUS',
    '00146C': 'Netgear',
    '204E7F': 'Netgear',
    '841B5E': 'Netgear',
    '149182': 'Linksys',
    '48F8B3': 'Linksys',
    '4C5E0C': 'MikroTik',
    '64D154': 'MikroTik',
    'B869F4': 'MikroTik',
    'D401C3': 'MikroTik',
    '00156D': 'Ubiquiti',
    '0418D6': 'Ubiquiti',
    '24A43C': 'Ubiquiti',
    '788A20': 'Ubiquiti',
    'F09FC2': 'Ubiquiti',
    '00040E': 'FRITZ! (AVM)',
    '3431C4': 'FRITZ! (AVM)',
    '3810D5': 'FRITZ! (AVM)',
    '9483C4': 'GL.iNet',
  };
  return oui[hex.substring(0, 6)];
}

/// Pełne rozpoznanie routera z rozdzielonym producentem, modelem
/// i oprogramowaniem oraz osobną pewnością dla każdego z nich.
class RouterIdentification {
  const RouterIdentification({
    this.manufacturer,
    this.manufacturerConfidence,
    this.manufacturerBasis,
    this.model,
    this.modelConfidence,
    this.modelBasis,
    this.spec,
    this.firmware,
  });
  final String? manufacturer;
  final String? manufacturerConfidence;
  final String? manufacturerBasis;
  final String? model;
  final String? modelConfidence;
  final String? modelBasis;
  final HardwareSpec? spec;
  final FirmwareInfo? firmware;

  bool get isOpenWrt => firmware?.name.startsWith('OpenWrt') ?? false;
}

RouterIdentification identifyRouter({
  String? upnpManufacturer,
  String? upnpModel,
  String? friendlyName,
  String? hostname,
  PanelInfo? panel,
  String? panelServer,
  String? sshBanner,
  String? macAddress,
  String? bssid,
  String? ssid,
  String? gateway,
  Iterable<String> services = const [],
  Iterable<int> openPorts = const [],
  String? upnpDeviceType,
}) {
  final upnpText = [
    upnpManufacturer,
    upnpModel,
    friendlyName,
    hostname,
  ].whereType<String>().join(' ');
  final panelText = '${panel?.allText ?? ''} ${panelServer ?? ''}';
  final signalText =
      '${services.join(' ')} ${openPorts.join(' ')} ${upnpDeviceType ?? ''} ${ssid ?? ''} ${gateway ?? ''}';
  final allText = '$upnpText $panelText ${sshBanner ?? ''} $signalText';
  final firmware = detectFirmware(allText);

  // Model: najpierw UPnP (najpewniejsze), potem hostname/panel/SSH.
  // Wpis firmware z bazy (OpenWrt) nigdy nie jest modelem.
  var spec = matchHardware(upnpText);
  var modelBasis = spec == null ? null : 'model z opisu UPnP bramy';
  var modelConfidence = spec == null ? null : 'wysoka';
  if (spec == null) {
    spec = matchHardware('$hostname $panelText ${sshBanner ?? ''}');
    if (spec != null) {
      modelBasis = 'model z nazwy w sieci / panelu WWW / banera SSH';
      modelConfidence = 'średnia';
    }
  }
  String? model = spec?.model;
  // Kod węzła Deco z UPnP (np. „M4R 1.0”) pokazujemy przy nazwie
  // handlowej: „Deco M4 (M4R 1.0)”, z podstawą rozpoznania.
  if (spec != null &&
      upnpModel != null &&
      upnpModel.trim().isNotEmpty &&
      upnpModel.trim().toLowerCase() != spec.model.toLowerCase() &&
      spec.model.toLowerCase().startsWith('deco ')) {
    model = '${spec.model} (${upnpModel.trim()})';
    modelBasis = 'model z opisu UPnP bramy, nazwa handlowa ${spec.model}';
    modelConfidence = 'wysoka';
  }
  if (model == null &&
      upnpModel != null &&
      upnpModel.trim().isNotEmpty &&
      detectFirmware(upnpModel) == null) {
    model = upnpModel.trim();
    modelBasis = 'model z opisu UPnP bramy (spoza bazy offline)';
    modelConfidence = 'wysoka';
  }
  // Model spoza bazy offline z tytułu panelu/hostname: pokazujemy go
  // jako model (z przyciskiem specyfikacji online), nie „nie wykryto”.
  ExtractedModel? extracted;
  if (model == null) {
    extracted = extractModelFromText(
      '${panel?.title ?? ''} ${hostname ?? ''} ${friendlyName ?? ''} '
      '${ssid ?? ''} ${panel?.bodyText ?? ''}',
    );
    if (extracted != null && detectFirmware(extracted.model) == null) {
      model = extracted.model;
      modelBasis =
          'model z tytułu panelu WWW / nazwy w sieci (spoza bazy offline)';
      modelConfidence = 'średnia';
    }
  }

  String? manufacturer = spec?.manufacturer;
  String? manufacturerBasis = spec == null
      ? null
      : 'producent modelu dopasowanego do bazy';
  String? manufacturerConfidence = modelConfidence;
  if (manufacturer == null &&
      upnpManufacturer != null &&
      upnpManufacturer.trim().isNotEmpty &&
      detectFirmware(upnpManufacturer) == null) {
    manufacturer = upnpManufacturer.trim();
    manufacturerBasis = 'producent z opisu UPnP bramy';
    manufacturerConfidence = 'wysoka';
  }
  if (manufacturer == null && extracted?.manufacturer != null) {
    manufacturer = extracted!.manufacturer;
    manufacturerBasis = 'producent z tytułu panelu WWW / nazwy w sieci';
    manufacturerConfidence = 'średnia';
  }
  if (manufacturer == null) {
    manufacturer = matchManufacturer(allText);
    if (manufacturer != null) {
      manufacturerBasis = 'producent z panelu WWW / nazwy w sieci';
      manufacturerConfidence = 'średnia';
    }
  }
  if (manufacturer == null && openPorts.contains(8291)) {
    manufacturer = 'MikroTik';
    manufacturerBasis = 'wskazówka z otwartego portu WinBox 8291, nie model';
    manufacturerConfidence = 'średnia';
  }
  if (manufacturer == null) {
    manufacturer = ouiManufacturer(macAddress);
    if (manufacturer != null) {
      manufacturerBasis = 'wskazówka z adresu MAC bramy (OUI), nie model';
      manufacturerConfidence = 'niska';
    }
  }
  if (manufacturer == null) {
    manufacturer = ouiManufacturer(bssid);
    if (manufacturer != null) {
      manufacturerBasis = 'wskazówka z BSSID sieci WiFi (OUI radia), nie model';
      manufacturerConfidence = 'niska';
    }
  }

  return RouterIdentification(
    manufacturer: manufacturer,
    manufacturerConfidence: manufacturerConfidence,
    manufacturerBasis: manufacturerBasis,
    model: model,
    modelConfidence: modelConfidence,
    modelBasis: modelBasis,
    spec: spec,
    firmware: firmware,
  );
}

/// Źródło danej o sprzęcie w UI.
DataSource hardwareSource({required bool manual, required bool detected}) =>
    manual
    ? DataSource.manual
    : detected
    ? DataSource.detected
    : DataSource.noMeasurement;

// ---------------- opcjonalne logowanie do routera (tylko odczyt sprzętu)

/// Wynik odczytu sprzętu po zalogowaniu do routera. Bez hasła.
class RouterLoginResult {
  const RouterLoginResult({
    this.manufacturer,
    this.model,
    this.boardName,
    this.firmware,
    this.kernel,
    required this.basis,
    this.error,
    this.diagnostic,
  });
  final String? manufacturer;
  final String? model;
  final String? boardName;
  final String? firmware;
  final String? kernel;
  final String basis;
  final String? error;

  /// Surowy, oczyszczony odczyt z prób logowania (statusy, tytuły,
  /// wyciągnięte pola, początek treści panelu) do sekcji diagnostycznej.
  /// Nigdy nie zawiera hasła ani ciasteczek sesji.
  final String? diagnostic;
  bool get ok => error == null && (model != null || manufacturer != null);
}

const _boardManufacturers = <String, String>{
  'tplink': 'TP-Link',
  'tp-link': 'TP-Link',
  'xiaomi': 'Xiaomi',
  'redmi': 'Xiaomi',
  'asus': 'ASUS',
  'netgear': 'Netgear',
  'linksys': 'Linksys',
  'glinet': 'GL.iNet',
  'gl.inet': 'GL.iNet',
  'ubiquiti': 'Ubiquiti',
  'mikrotik': 'MikroTik',
  'dlink': 'D-Link',
  'd-link': 'D-Link',
  'huawei': 'Huawei',
  'mercusys': 'Mercusys',
  'tenda': 'Tenda',
  'avm': 'FRITZ!Box',
  'fritzbox': 'FRITZ!Box',
};

String? manufacturerFromBoard(String? boardName, String? model) {
  if (boardName != null && boardName.contains(',')) {
    final prefix = boardName.split(',').first.trim().toLowerCase();
    final mapped = _boardManufacturers[prefix];
    if (mapped != null) return mapped;
  }
  if (model != null && model.trim().isNotEmpty) {
    return matchManufacturer(model) ?? model.trim().split(' ').first;
  }
  return null;
}

/// Parsuje odpowiedź ubus `system board` (JSON-RPC).
RouterLoginResult? parseUbusBoard(Object? decoded) {
  try {
    final map = decoded is String ? jsonDecode(decoded) : decoded;
    if (map is! Map) return null;
    final result = map['result'];
    if (result is! List || result.length < 2 || result[0] != 0) return null;
    final board = result[1];
    if (board is! Map) return null;
    final model = (board['model'] as String?)?.trim();
    final boardName = (board['board_name'] as String?)?.trim();
    final release = board['release'];
    String? firmware;
    if (release is Map) {
      final dist = release['distribution'] as String?;
      final version = release['version'] as String?;
      if (dist != null) {
        firmware = version == null ? dist : '$dist $version';
      }
    }
    if (model == null && boardName == null) return null;
    return RouterLoginResult(
      manufacturer: manufacturerFromBoard(boardName, model),
      model: model,
      boardName: boardName,
      firmware: firmware,
      kernel: (board['kernel'] as String?)?.trim(),
      basis:
          'odczytane po zalogowaniu do routera (ubus system board), '
          'tylko odczyt',
    );
  } catch (_) {
    return null;
  }
}

/// Parsuje stronę statusu LuCI po zalogowaniu (tabela Model/Firmware).
RouterLoginResult? parseLuciStatus(String html) {
  String? cell(String label) {
    final m = RegExp(
      '$label</td>\\s*<td[^>]*>([^<]+)</td>',
      caseSensitive: false,
    ).firstMatch(html);
    return m?.group(1)?.trim();
  }

  final model = cell('Model') ?? cell('Hostname');
  final firmware = cell('Firmware Version') ?? cell('Wersja oprogramowania');
  if (model == null && firmware == null) return null;
  return RouterLoginResult(
    manufacturer: manufacturerFromBoard(null, model),
    model: model,
    firmware: firmware,
    basis: 'odczytane po zalogowaniu do routera (LuCI), tylko odczyt',
  );
}

/// Czyści tekst diagnostyczny: usuwa znaczniki, hasła i długie tokeny,
/// przycina do czytelnego fragmentu dla montera.
String sanitizeDiagnostic(String? text, {int maxLength = 900}) {
  if (text == null) return '';
  var t = text
      .replaceAll(
        RegExp(r'<script[\s\S]*?</script>', caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll(
        RegExp(
          r'(password|passwd|hasło|sysauth|session|token|stok)\s*[:=]\s*\S+',
          caseSensitive: false,
        ),
        r'$1: [ukryte]',
      )
      .replaceAll(RegExp(r'[A-Za-z0-9+/=_-]{40,}'), '[długi token ukryty]')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (t.length > maxLength) t = '${t.substring(0, maxLength)}…';
  return t;
}

String? _htmlTitle(String body) {
  final title = RegExp(
    r'<title[^>]*>([^<]+)</title>',
    caseSensitive: false,
  ).firstMatch(body)?.group(1)?.trim();
  return title == null || title.isEmpty ? null : _xmlUnescape(title);
}

/// Wyciąga producenta/model/firmware z treści panelu producenta:
/// tytuł, pola JSON/JS (model, productName, deviceModel…), wiersze
/// tabel „Model: …”, meta tagi. Model spoza bazy też jest zwracany.
RouterLoginResult? parsePanelPage(String body, {required String basis}) {
  if (body.trim().isEmpty) return null;
  final title = _htmlTitle(body);
  String? jsonField(List<String> keys) {
    for (final key in keys) {
      final m = RegExp(
        '"?$key"?\\s*[:=]\\s*"([^"]{2,60})"',
        caseSensitive: false,
      ).firstMatch(body);
      final v = m?.group(1)?.trim();
      if (v != null && v.isNotEmpty && !v.contains(' ' * 3)) return v;
    }
    return null;
  }

  String? looseField(List<String> keys) {
    for (final key in keys) {
      final patterns = [
        RegExp(
          '''["']?$key["']?\\s*[:=]\\s*["']?([A-Za-z0-9][A-Za-z0-9 .\\-/]{1,50})["']?''',
          caseSensitive: false,
        ),
        RegExp('<$key>([^<]{2,60})</$key>', caseSensitive: false),
      ];
      for (final pattern in patterns) {
        final v = pattern.firstMatch(body)?.group(1)?.trim();
        if (v != null && v.isNotEmpty && v.toLowerCase() != 'null') return v;
      }
    }
    return null;
  }

  var model = jsonField([
    'modelName',
    'deviceModel',
    'productName',
    'productModel',
    'hardwareModel',
    'routerModel',
    'model',
    'board_name',
    'boardName',
  ]);
  model ??= looseField([
    'productid',
    'modelName',
    'deviceModel',
    'productName',
    'productModel',
    'hardwareModel',
    'routerModel',
    'ModelName',
    'DeviceModel',
    'ProductName',
  ]);
  final manufacturerField = jsonField([
    'manufacturer',
    'vendor',
    'brand',
    'company',
  ]);
  var firmware = jsonField([
    'firmwareVersion',
    'firmware',
    'softwareVersion',
    'version',
  ]);
  // Wiersze etykiet w HTML/tekście: Model, Nazwa modelu, Firmware…
  final text = sanitizeDiagnostic(body, maxLength: 20000);
  model ??= extractModelFromText(text)?.model;
  firmware ??= RegExp(
    r'(?:firmware(?:\s*version)?|wersja oprogramowania|software version)'
    r'\s*[:\-]?\s*([0-9][0-9A-Za-z.\-]{2,30})',
    caseSensitive: false,
  ).firstMatch(text)?.group(1);
  final extracted = extractModelFromText('${title ?? ''} ${model ?? ''} $text');
  final spec = matchHardware(
    '${manufacturerField ?? ''} ${model ?? ''} ${title ?? ''} $text',
  );
  final finalModel = spec?.model ?? model ?? extracted?.model;
  final manufacturer =
      spec?.manufacturer ??
      manufacturerField ??
      extracted?.manufacturer ??
      matchManufacturer('${title ?? ''} $text');
  if (finalModel == null && manufacturer == null) return null;
  // Samo słowo firmware (np. OpenWrt) nie jest modelem sprzętu.
  final cleanModel = finalModel != null && detectFirmware(finalModel) != null
      ? null
      : finalModel;
  if (cleanModel == null && manufacturer == null) return null;
  final hardwareVersion = looseField([
    'hardwareVersion',
    'hardware_version',
    'hwVersion',
    'hw_version',
    'HardwareVersion',
  ]);
  return RouterLoginResult(
    manufacturer: manufacturer,
    model: cleanModel,
    boardName: hardwareVersion == null
        ? null
        : 'wersja sprzętowa $hardwareVersion',
    firmware: firmware ?? detectFirmware(text)?.displayName,
    basis: basis,
  );
}

/// Parsuje odpowiedź MikroTik REST (/rest/system/resource,
/// /rest/system/routerboard): board-name, version, model.
RouterLoginResult? parseMikrotikRest(String? resource, String? routerboard) {
  String? field(String? body, String key) {
    if (body == null) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) return (decoded[key] as String?)?.trim();
    } catch (_) {}
    return null;
  }

  final model = field(routerboard, 'model') ?? field(resource, 'board-name');
  final version = field(resource, 'version');
  if (model == null && version == null) return null;
  return RouterLoginResult(
    manufacturer: 'MikroTik',
    model: model,
    firmware: version == null ? 'RouterOS' : 'RouterOS $version',
    basis: 'odczytane po zalogowaniu do routera (MikroTik REST), tylko odczyt',
  );
}

HttpClient _localClient() => HttpClient()
  ..connectionTimeout = const Duration(seconds: 4)
  // Certyfikat self-signed routera w sieci lokalnej: akceptujemy tylko
  // do tego odczytu sprzętu, połączenie idzie wyłącznie do bramy.
  ..badCertificateCallback = (cert, host, port) => true;

class _PanelResponse {
  const _PanelResponse(
    this.status,
    this.body,
    this.cookies,
    this.location, {
    this.error,
    this.elapsedMs = 0,
  });
  final int status;
  final String body;
  final List<String> cookies;
  final String? location;
  final String? error;
  final int elapsedMs;
  String get diagStatus =>
      error == null ? 'status $status, $elapsedMs ms' : '$error, $elapsedMs ms';
}

/// Powód braku odpowiedzi panelu do diagnostyki, bez hasła i tokenów.
String panelErrorKind(Object error) {
  if (error is TimeoutException) return 'timeout';
  if (error is SocketException) {
    final m = error.message.toLowerCase();
    if (m.contains('reset')) return 'reset połączenia';
    if (m.contains('refused')) return 'połączenie odrzucone';
    if (m.contains('timed out') || m.contains('timeout')) return 'timeout';
    return 'błąd połączenia (${error.osError?.errorCode ?? 'socket'})';
  }
  if (error is HandshakeException) return 'błąd TLS/certyfikatu';
  if (error is HttpException) return 'błąd HTTP';
  return 'brak odpowiedzi (${error.runtimeType})';
}

Future<_PanelResponse?> _panelRequest(
  HttpClient client,
  String method,
  Uri uri, {
  String? body,
  ContentType? contentType,
  Map<String, String> headers = const {},
  String? userAgent,
  Duration timeout = const Duration(seconds: 4),
  bool returnError = false,
}) async {
  final watch = Stopwatch()..start();
  try {
    final req = await client.openUrl(method, uri).timeout(timeout);
    req.followRedirects = false;
    // Wbudowane httpd routerów często nie obsługują chunked POST ani
    // keep-alive między etapami logowania: wysyłamy Content-Length
    // i zamykamy połączenie po każdej odpowiedzi panelu.
    req.persistentConnection = false;
    req.headers.set('User-Agent', userAgent ?? 'MonterSieci-WiFi-Tester');
    headers.forEach(req.headers.set);
    if (contentType != null) req.headers.contentType = contentType;
    if (body != null) {
      final bytes = utf8.encode(body);
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final resp = await req.close().timeout(timeout);
    var text = await resp
        .transform(utf8.decoder)
        .take(32)
        .join()
        .timeout(timeout);
    if (text.length > 48000) text = text.substring(0, 48000);
    final cookies = (resp.headers['set-cookie'] ?? const <String>[])
        .map((c) => c.split(';').first.trim())
        .where((c) => c.contains('='))
        .toList();
    return _PanelResponse(
      resp.statusCode,
      text,
      cookies,
      resp.headers.value('location'),
      elapsedMs: watch.elapsedMilliseconds,
    );
  } catch (e) {
    if (!returnError) return null;
    return _PanelResponse(
      0,
      '',
      const [],
      null,
      error: panelErrorKind(e),
      elapsedMs: watch.elapsedMilliseconds,
    );
  }
}

Future<String?> _postJson(
  String scheme,
  String gateway,
  String path,
  Object payload,
) async {
  final client = _localClient();
  try {
    final resp = await _panelRequest(
      client,
      'POST',
      Uri(scheme: scheme, host: gateway, path: path),
      body: jsonEncode(payload),
      contentType: ContentType.json,
    );
    return resp?.body;
  } finally {
    client.close(force: true);
  }
}

Future<RouterLoginResult?> _loginUbus(
  String scheme,
  String gateway,
  String username,
  String password,
  List<String> diag,
) async {
  final loginBody = await _postJson(scheme, gateway, '/ubus', {
    'jsonrpc': '2.0',
    'id': 1,
    'method': 'call',
    'params': [
      '00000000000000000000000000000000',
      'session',
      'login',
      {'username': username, 'password': password},
    ],
  });
  if (loginBody == null) {
    diag.add('ubus $scheme: brak odpowiedzi');
    return null;
  }
  String? session;
  var isUbus = false;
  try {
    final decoded = jsonDecode(loginBody);
    if (decoded is Map && decoded.containsKey('result')) {
      isUbus = true;
      final result = decoded['result'];
      if (result is List && result.length > 1 && result[1] is Map) {
        session = (result[1] as Map)['ubus_rpc_session'] as String?;
      }
    }
  } catch (_) {}
  if (!isUbus) {
    // To nie jest OpenWrt (np. panel producenta): nie zgłaszamy błędu
    // logowania, tylko próbujemy kolejnych metod.
    diag.add(
      'ubus $scheme: odpowiedź nie jest ubus '
      '(${sanitizeDiagnostic(loginBody, maxLength: 160)})',
    );
    return null;
  }
  if (session == null) {
    diag.add('ubus $scheme: logowanie odrzucone przez OpenWrt');
    return const RouterLoginResult(
      basis: 'logowanie ubus',
      error: 'Logowanie odrzucone. Sprawdź login i hasło do routera.',
    );
  }
  try {
    final boardBody = await _postJson(scheme, gateway, '/ubus', {
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'call',
      'params': [session, 'system', 'board', <String, Object?>{}],
    });
    diag.add('ubus $scheme: zalogowano, odczyt system board');
    return parseUbusBoard(boardBody);
  } finally {
    await _postJson(scheme, gateway, '/ubus', {
      'jsonrpc': '2.0',
      'id': 3,
      'method': 'call',
      'params': [session, 'session', 'destroy', <String, Object?>{}],
    });
  }
}

Future<RouterLoginResult?> _loginLuci(
  String scheme,
  String gateway,
  String username,
  String password,
  List<String> diag,
) async {
  final client = _localClient();
  try {
    final resp = await _panelRequest(
      client,
      'POST',
      Uri(scheme: scheme, host: gateway, path: '/cgi-bin/luci'),
      body:
          'luci_username=${Uri.encodeQueryComponent(username)}'
          '&luci_password=${Uri.encodeQueryComponent(password)}',
      contentType: ContentType('application', 'x-www-form-urlencoded'),
    );
    if (resp == null) {
      diag.add('LuCI $scheme: brak odpowiedzi');
      return null;
    }
    final sysauth = resp.cookies
        .where((c) => c.startsWith('sysauth'))
        .firstOrNull;
    final looksLuci =
        resp.body.toLowerCase().contains('luci') ||
        resp.cookies.any((c) => c.startsWith('sysauth'));
    if (sysauth == null) {
      if (!looksLuci) {
        diag.add(
          'LuCI $scheme: to nie jest panel LuCI (status ${resp.status}, '
          'tytuł: ${_htmlTitle(resp.body) ?? 'brak'})',
        );
        return null;
      }
      diag.add('LuCI $scheme: logowanie odrzucone');
      return const RouterLoginResult(
        basis: 'logowanie LuCI',
        error: 'Logowanie odrzucone. Sprawdź login i hasło do routera.',
      );
    }
    final status = await _panelRequest(
      client,
      'GET',
      Uri(
        scheme: scheme,
        host: gateway,
        path: '/cgi-bin/luci/admin/status/overview',
      ),
      headers: {'cookie': sysauth},
    );
    try {
      await _panelRequest(
        client,
        'GET',
        Uri(scheme: scheme, host: gateway, path: '/cgi-bin/luci/admin/logout'),
        headers: {'cookie': sysauth},
      );
    } catch (_) {}
    diag.add('LuCI $scheme: zalogowano, strona statusu odczytana');
    return status == null ? null : parseLuciStatus(status.body);
  } finally {
    client.close(force: true);
  }
}

Future<RouterLoginResult?> _loginMikrotik(
  String gateway,
  String username,
  String password,
  List<String> diag,
) async {
  final client = _localClient();
  final auth = 'Basic ${base64Encode(utf8.encode('$username:$password'))}';
  try {
    for (final scheme in const ['https', 'http']) {
      final resource = await _panelRequest(
        client,
        'GET',
        Uri(scheme: scheme, host: gateway, path: '/rest/system/resource'),
        headers: {'authorization': auth},
      );
      if (resource == null || resource.status == 404) continue;
      if (resource.status == 401) {
        diag.add('MikroTik REST $scheme: logowanie odrzucone');
        continue;
      }
      final board = await _panelRequest(
        client,
        'GET',
        Uri(scheme: scheme, host: gateway, path: '/rest/system/routerboard'),
        headers: {'authorization': auth},
      );
      final result = parseMikrotikRest(resource.body, board?.body);
      if (result != null) {
        diag.add('MikroTik REST $scheme: odczytano sprzęt');
        return result;
      }
    }
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Czy strona to ekran ASUS wyboru połączenia bezpiecznego /
/// niebezpiecznego przed panelem logowania.
bool isAsusConnectionChoice(String body) {
  final lower = body.toLowerCase();
  final secure =
      lower.contains('secure connection') ||
      lower.contains('połączenie bezpieczne') ||
      lower.contains('bezpieczne połączenie') ||
      lower.contains('bezpieczne') ||
      lower.contains('https');
  final insecure =
      lower.contains('insecure connection') ||
      lower.contains('połączenie niebezpieczne') ||
      lower.contains('niebezpieczne połączenie') ||
      lower.contains('niebezpieczne') ||
      lower.contains('not secure') ||
      lower.contains('http://');
  return secure &&
      insecure &&
      (lower.contains('asus') || lower.contains('8443'));
}

/// Adres połączenia bezpiecznego (HTTPS) z ekranu wyboru ASUS.
/// Preferuje link HTTPS z treści strony, zapasowo https://brama:8443.
Uri? asusSecureConnectionUri(String body, Uri base) {
  if (!isAsusConnectionChoice(body)) return null;
  final hrefs = RegExp(
    r'''href\s*=\s*["']([^"']+)["']|location\.href\s*=\s*["']([^"']+)["']|window\.location\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  ).allMatches(body);
  for (final m in hrefs) {
    final href = m.group(1) ?? m.group(2) ?? m.group(3) ?? '';
    if (href.isEmpty) continue;
    final uri = base.resolve(href.replaceAll('&amp;', '&'));
    if (uri.scheme == 'https') return uri;
  }
  final portMatch = RegExp(r'https://[^/"\s]+:(\d+)').firstMatch(body);
  final port = int.tryParse(portMatch?.group(1) ?? '') ?? 8443;
  return Uri(scheme: 'https', host: base.host, port: port);
}

/// Adres połączenia niebezpiecznego (HTTP) z ekranu wyboru ASUS.
/// Używany tylko jako zapas, gdy HTTPS panelu nie odpowiada.
Uri? asusInsecureConnectionUri(String body, Uri base) {
  if (!isAsusConnectionChoice(body)) return null;
  final hrefs = RegExp(
    r'''href\s*=\s*["']([^"']+)["']|location\.href\s*=\s*["']([^"']+)["']|window\.location\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  ).allMatches(body);
  for (final m in hrefs) {
    final href = m.group(1) ?? m.group(2) ?? m.group(3) ?? '';
    if (href.isEmpty) continue;
    final uri = base.resolve(href.replaceAll('&amp;', '&'));
    if (uri.scheme == 'http') return uri;
  }
  return Uri(
    scheme: 'http',
    host: base.host,
    port: 80,
    path: '/Main_Login.asp',
  );
}

/// SHA-256 (hex) bez dodatkowej zależności. Nowe firmware ASUSWRT
/// loguje wyzwaniem nonce/cnonce: sha256("user:nonce:password:cnonce").
String asusSha256Hex(String input) {
  const k = <int>[
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];
  var h = <int>[
    0x6a09e667,
    0xbb67ae85,
    0x3c6ef372,
    0xa54ff53a,
    0x510e527f,
    0x9b05688c,
    0x1f83d9ab,
    0x5be0cd19,
  ];
  int rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xffffffff;
  final bytes = <int>[...utf8.encode(input), 0x80];
  while (bytes.length % 64 != 56) {
    bytes.add(0);
  }
  final bitLen = utf8.encode(input).length * 8;
  for (var i = 7; i >= 0; i--) {
    bytes.add((bitLen >> (8 * i)) & 0xff);
  }
  final w = List<int>.filled(64, 0);
  for (var chunk = 0; chunk < bytes.length; chunk += 64) {
    for (var i = 0; i < 16; i++) {
      final j = chunk + i * 4;
      w[i] =
          (bytes[j] << 24) |
          (bytes[j + 1] << 16) |
          (bytes[j + 2] << 8) |
          bytes[j + 3];
    }
    for (var i = 16; i < 64; i++) {
      final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    var a = h[0], b = h[1], c = h[2], d = h[3];
    var e = h[4], f = h[5], g = h[6], hh = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final temp1 = (hh + s1 + ch + k[i] + w[i]) & 0xffffffff;
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xffffffff;
      hh = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }
    h = [
      (h[0] + a) & 0xffffffff,
      (h[1] + b) & 0xffffffff,
      (h[2] + c) & 0xffffffff,
      (h[3] + d) & 0xffffffff,
      (h[4] + e) & 0xffffffff,
      (h[5] + f) & 0xffffffff,
      (h[6] + g) & 0xffffffff,
      (h[7] + hh) & 0xffffffff,
    ];
  }
  return h.map((v) => v.toRadixString(16).padLeft(8, '0')).join();
}

String asusRandomString(int length) {
  const chars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  final random = Random.secure();
  return List.generate(
    length,
    (_) => chars[random.nextInt(chars.length)],
  ).join();
}

/// Nonce z odpowiedzi get_Nonce.cgi (JSON albo JS), bez logowania wartości.
String? parseAsusNonce(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map && decoded['nonce'] != null) {
      final nonce = decoded['nonce'].toString().trim();
      if (nonce.isNotEmpty) return nonce;
    }
  } catch (_) {}
  final m = RegExp(
    r'''["']?nonce["']?\s*[:=]\s*["']([^"']+)["']''',
    caseSensitive: false,
  ).firstMatch(body);
  final nonce = m?.group(1)?.trim();
  return nonce == null || nonce.isEmpty ? null : nonce;
}

/// Treść POST login_v2.cgi nowego firmware ASUSWRT. Hasło występuje
/// wyłącznie jako składnik skrótu SHA-256, nigdy w diagnostyce.
String asusNonceLoginBody({
  required String username,
  required String password,
  required String nonce,
  required String cnonce,
  required String requestId,
}) {
  final digest = asusSha256Hex('$username:$nonce:$password:$cnonce');
  String enc(String v) => Uri.encodeQueryComponent(v);
  return 'group_id=&action_mode=&action_script=&action_wait=5&flag='
      '&current_page=Main_Login.asp&next_page='
      '&login_authorization=${enc(digest)}'
      '&id=${enc(requestId)}&cnonce=${enc(cnonce)}&login_captcha=';
}

/// Ciasteczko sesji ASUS: asus_token po HTTP, asus_s_token po HTTPS.
bool isAsusSessionCookie(String cookie) =>
    cookie.startsWith('asus_token=') || cookie.startsWith('asus_s_token=');

/// Przekierowanie panelu ASUS/AiMesh sprowadzone do adresu bramy.
/// Nazwy router.asus.com / www.asusrouter.com router odpowiada sam,
/// więc mapujemy je na IP bramy; inne hosty poza siecią lokalną odrzucamy.
Uri? asusLocalRedirect(Uri base, String location, String gateway) {
  final target = base.resolve(location.replaceAll('&amp;', '&'));
  const asusNames = {'router.asus.com', 'www.asusrouter.com', 'asusrouter.com'};
  if (target.host == gateway) return target;
  if (asusNames.contains(target.host.toLowerCase())) {
    return target.replace(host: gateway);
  }
  return null;
}

/// Adres etapu panelu ASUS z pełną ścieżką, np.
/// https://192.168.50.1:8443/get_Nonce.cgi. Puste query nie dokłada
/// samego „?” na końcu adresu.
Uri asusStageUri(Uri base, String path, [String? query]) => Uri(
  scheme: base.scheme,
  host: base.host,
  port: base.hasPort ? base.port : null,
  path: path.startsWith('/') ? path : '/$path',
  query: query == null || query.isEmpty ? null : query,
);

/// Adres do diagnostyki bez tokenów w zapytaniu i bez pustego „?”.
String asusSafeDiagUri(Uri uri) => Uri(
  scheme: uri.scheme,
  host: uri.host,
  port: uri.hasPort ? uri.port : null,
  path: uri.path.isEmpty ? '/' : uri.path,
).toString();

/// Treści POST login.cgi ASUSWRT w kolejności prób. Pierwsza jest pełna
/// jak formularz panelu, druga minimalna z samym login_authorization.
/// Hasło występuje wyłącznie w zwracanej treści do bramy, nigdy w diag.
List<String> asusLoginBodies(String username, String password) {
  final auth = base64Encode(utf8.encode('$username:$password'));
  return [
    'group_id=&action_mode=&action_script=&action_wait=5'
        '&current_page=Main_Login.asp&next_page=index.asp'
        '&login_authorization=${Uri.encodeQueryComponent(auth)}'
        '&login_username=${Uri.encodeQueryComponent(username)}'
        '&login_passwd=${Uri.encodeQueryComponent(base64Encode(utf8.encode(password)))}',
    'current_page=Main_Login.asp&next_page=index.asp'
        '&login_authorization=${Uri.encodeQueryComponent(auth)}',
  ];
}

/// Parsuje odpowiedź ASUSWRT appGet.cgi: productid, firmware, buildno,
/// extendno, hw_version. Wersja oprogramowania składana jest jak w panelu,
/// np. ASUSWRT 3.0.0.4.388_24762.
RouterLoginResult? parseAsusWrtAppGet(String body) {
  String? field(String key) {
    final patterns = [
      RegExp('"$key"\\s*:\\s*"([^"]+)"', caseSensitive: false),
      RegExp("'$key'\\s*:\\s*'([^']+)'", caseSensitive: false),
      RegExp('$key\\s*=\\s*"?([A-Za-z0-9._\\-]+)"?', caseSensitive: false),
    ];
    for (final p in patterns) {
      final v = p.firstMatch(body)?.group(1)?.trim();
      if (v != null && v.isNotEmpty && v.toLowerCase() != 'null') return v;
    }
    return null;
  }

  final model = field('productid') ?? field('product_id') ?? field('odmpid');
  final firmware = field('firmware') ?? field('firmver') ?? field('swpjverno');
  final buildno = field('buildno');
  final extendno = field('extendno');
  final hw = field('hw_version') ?? field('hardware_version');
  if (model == null && firmware == null && buildno == null) return null;
  String? version;
  if (firmware != null && buildno != null) {
    // Nowe firmware: 3.0.0.6.102 + 37544 -> 3.0.0.6.102_37544.
    // Starsze: 3.0.0.4 + 388_24762 -> 3.0.0.4.388_24762.
    version = buildno.contains('_') || firmware.split('.').length < 5
        ? 'ASUSWRT $firmware.$buildno'
        : 'ASUSWRT ${firmware}_$buildno';
    if (extendno != null && extendno.isNotEmpty && extendno != '0') {
      version = '${version}_$extendno';
    }
  } else if (buildno != null) {
    version = 'ASUSWRT $buildno';
  } else if (firmware != null) {
    version = 'ASUSWRT $firmware';
  }
  return RouterLoginResult(
    manufacturer: 'ASUS',
    model: model,
    boardName: hw == null ? null : 'wersja sprzętowa $hw',
    firmware: version,
    basis: 'odczytane po zalogowaniu do routera (ASUSWRT), tylko odczyt',
  );
}

Future<RouterLoginResult?> _loginAsus(
  String gateway,
  String username,
  String password,
  List<String> diag,
) async {
  final client = _localClient();
  const browserUa =
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36';
  var detectedAsus = false;
  try {
    // HTTP pokazuje ekran wyboru bezpieczne/niebezpieczne albo od razu
    // panel; HTTPS 8443/443 to połączenie bezpieczne. Kolejność HTTP
    // najpierw unika długich timeoutów, gdy HTTPS jest wyłączony.
    final bases = <Uri>[
      Uri(scheme: 'https', host: gateway, port: 8443),
      Uri(scheme: 'http', host: gateway, port: 80),
      Uri(scheme: 'https', host: gateway, port: 443),
    ];
    final loginBasesTried = <String>{};

    bool looksAsus(_PanelResponse r) {
      final b = r.body.toLowerCase();
      return b.contains('asus') ||
          b.contains('asuswrt') ||
          b.contains('main_login') ||
          b.contains('login_authorization') ||
          b.contains('get_nonce') ||
          b.contains('login_v2') ||
          r.cookies.any(isAsusSessionCookie);
    }

    for (final startBase in bases) {
      var base = startBase;
      // Panel ASUS zaczyna się od formularza /Main_Login.asp (na HTTPS
      // 8443 to adres podany przez montera); stamtąd obsługujemy ekran
      // wyboru bezpieczne/niebezpieczne i ciasteczka formularza.
      final startUri = asusStageUri(base, '/Main_Login.asp');
      var home = await _panelRequest(
        client,
        'GET',
        startUri,
        userAgent: browserUa,
        timeout: const Duration(seconds: 15),
        returnError: true,
      );
      diag.add(
        'ASUS etap panel: ${asusSafeDiagUri(startUri)} '
        '${home?.diagStatus ?? 'brak odpowiedzi'}'
        '${home == null ? '' : ', tytuł: ${_htmlTitle(home.body) ?? 'brak'}'}',
      );
      if (home == null || home.error != null || home.status >= 400) {
        // Starsze panele mogą nie mieć Main_Login.asp: zapasowo korzeń.
        final rootHome = await _panelRequest(
          client,
          'GET',
          asusStageUri(base, '/'),
          userAgent: browserUa,
          timeout: const Duration(seconds: 15),
          returnError: true,
        );
        diag.add(
          'ASUS etap panel (korzeń): ${asusSafeDiagUri(asusStageUri(base, '/'))} '
          '${rootHome?.diagStatus ?? 'brak odpowiedzi'}',
        );
        if (rootHome != null && rootHome.error == null) home = rootHome;
      }
      if (home == null || home.error != null) continue;

      // Przekierowania i ekran wyboru połączenia, maks. 4 kroki.
      for (var step = 0; step < 4; step++) {
        final choice = asusSecureConnectionUri(home!.body, base);
        if (choice != null) {
          detectedAsus = true;
          final localChoice = asusLocalRedirect(
            base,
            choice.toString(),
            gateway,
          );
          diag.add(
            'ASUS etap ekran wyboru połączenia bezpieczne/niebezpieczne: '
            '${asusSafeDiagUri(base)}, wybieram bezpieczne '
            '${localChoice == null ? 'brak adresu lokalnego' : asusSafeDiagUri(localChoice)}',
          );
          if (localChoice != null) {
            final secureHome = await _panelRequest(
              client,
              'GET',
              localChoice,
              userAgent: browserUa,
              timeout: const Duration(seconds: 15),
              returnError: true,
              headers: home.cookies.isEmpty
                  ? const {}
                  : {'cookie': home.cookies.join('; ')},
            );
            diag.add(
              'ASUS etap po wyborze HTTPS: ${asusSafeDiagUri(localChoice)} '
              'status ${secureHome?.status ?? 'brak odpowiedzi'}',
            );
            if (secureHome != null &&
                secureHome.error == null &&
                secureHome.status < 400) {
              base = Uri(
                scheme: localChoice.scheme,
                host: localChoice.host,
                port: localChoice.port,
              );
              home = secureHome;
              continue;
            }
          }
          final insecure = asusInsecureConnectionUri(home.body, base);
          final localInsecure = insecure == null
              ? null
              : asusLocalRedirect(base, insecure.toString(), gateway);
          if (localInsecure == null) break;
          diag.add(
            'ASUS etap HTTPS nie odpowiada, zapasowo połączenie '
            'niebezpieczne ${asusSafeDiagUri(localInsecure)}',
          );
          final insecureHome = await _panelRequest(
            client,
            'GET',
            localInsecure,
            userAgent: browserUa,
            timeout: const Duration(seconds: 15),
            returnError: true,
          );
          diag.add(
            'ASUS etap po wyborze HTTP: ${asusSafeDiagUri(localInsecure)} '
            'status ${insecureHome?.status ?? 'brak odpowiedzi'}',
          );
          if (insecureHome == null || insecureHome.error != null) break;
          base = Uri(
            scheme: localInsecure.scheme,
            host: localInsecure.host,
            port: localInsecure.port,
          );
          home = insecureHome;
          continue;
        }
        if (home.location != null &&
            const {301, 302, 303, 307, 308}.contains(home.status)) {
          final target = asusLocalRedirect(base, home.location!, gateway);
          if (target == null) {
            diag.add(
              'ASUS etap przekierowanie poza bramę/sieć lokalną pominięte: '
              '${home.location!.split('?').first}',
            );
            break;
          }
          diag.add(
            'ASUS etap przekierowanie panelu: ${asusSafeDiagUri(base)} -> '
            '${asusSafeDiagUri(target)}',
          );
          final next = await _panelRequest(
            client,
            'GET',
            target,
            userAgent: browserUa,
            timeout: const Duration(seconds: 15),
            returnError: true,
            headers: home.cookies.isEmpty
                ? const {}
                : {'cookie': home.cookies.join('; ')},
          );
          diag.add(
            'ASUS etap po przekierowaniu: ${asusSafeDiagUri(target)} status '
            '${next?.diagStatus ?? 'brak odpowiedzi'}',
          );
          if (next == null || next.error != null) break;
          base = Uri(
            scheme: target.scheme,
            host: target.host,
            port: target.port,
          );
          home = next;
          continue;
        }
        break;
      }
      if (home == null || home.error != null) continue;
      if (looksAsus(home)) detectedAsus = true;

      if (!looksAsus(home)) {
        final loginPageUri = asusStageUri(base, '/Main_Login.asp');
        final loginPage = await _panelRequest(
          client,
          'GET',
          loginPageUri,
          userAgent: browserUa,
          timeout: const Duration(seconds: 15),
          returnError: true,
        );
        diag.add(
          'ASUS etap Main_Login.asp: ${asusSafeDiagUri(loginPageUri)} status '
          '${loginPage?.diagStatus ?? 'brak odpowiedzi'}'
          '${loginPage == null ? '' : ', tytuł: ${_htmlTitle(loginPage.body) ?? 'brak'}'}',
        );
        if (loginPage != null && looksAsus(loginPage)) {
          detectedAsus = true;
          home = loginPage;
        } else {
          diag.add(
            'ASUS etap panel: ${asusSafeDiagUri(base)} to nie jest panel ASUS '
            '(status ${home.status}, tytuł: ${_htmlTitle(home.body) ?? 'brak'})',
          );
          continue;
        }
      }
      if (!loginBasesTried.add(base.toString())) {
        diag.add(
          'ASUS etap logowanie: ${asusSafeDiagUri(base)} już próbowano, pomijam',
        );
        continue;
      }

      // Nowe firmware: wyzwanie nonce/cnonce. Samo zapytanie o nonce nie
      // zawiera hasła i potwierdza panel ASUSWRT przed wysłaniem danych.
      final requestId = asusRandomString(10);
      final nonceUri = asusStageUri(base, '/get_Nonce.cgi');
      final nonceResp = await _panelRequest(
        client,
        'POST',
        nonceUri,
        body: jsonEncode({'id': requestId}),
        contentType: ContentType.json,
        userAgent: browserUa,
        timeout: const Duration(seconds: 15),
        returnError: true,
        headers: {
          'referer': base.resolve('/').toString(),
          'origin': base.toString(),
          if (home.cookies.isNotEmpty) 'cookie': home.cookies.join('; '),
        },
      );
      final nonce = nonceResp == null ? null : parseAsusNonce(nonceResp.body);
      diag.add(
        'ASUS etap get_Nonce.cgi: ${asusSafeDiagUri(nonceUri)} '
        '${nonceResp?.diagStatus ?? 'brak odpowiedzi'}, nonce: '
        '${nonce == null ? 'brak' : 'otrzymano'}',
      );
      if (nonce != null) detectedAsus = true;

      // Jedna próba hasła na bazę: login_v2 przy nonce, inaczej legacy
      // login.cgi. Wielokrotne próby mogłyby zablokować konto routera.
      final bool useNonce = nonce != null;
      final loginPath = useNonce ? '/login_v2.cgi' : '/login.cgi';
      final loginBody = useNonce
          ? asusNonceLoginBody(
              username: username,
              password: password,
              nonce: nonce,
              cnonce: asusRandomString(32),
              requestId: requestId,
            )
          : asusLoginBodies(username, password).first;
      final loginUri = asusStageUri(base, loginPath);
      final login = await _panelRequest(
        client,
        'POST',
        loginUri,
        body: loginBody,
        contentType: ContentType('application', 'x-www-form-urlencoded'),
        userAgent: browserUa,
        timeout: const Duration(seconds: 15),
        returnError: true,
        headers: {
          'referer': base.resolve('/Main_Login.asp').toString(),
          'origin': base.toString(),
          if (home.cookies.isNotEmpty) 'cookie': home.cookies.join('; '),
        },
      );
      final cookies = <String>{
        ...home.cookies,
        if (login != null) ...login.cookies,
      }.toList();
      final hasToken = cookies.any(isAsusSessionCookie);
      diag.add(
        'ASUS etap $loginPath: ${asusSafeDiagUri(loginUri)} '
        '${login?.diagStatus ?? 'brak odpowiedzi'}, ciasteczko sesji: '
        '${hasToken ? 'tak' : 'nie'}, przekierowanie: '
        '${login?.location?.split('?').first ?? 'brak'}',
      );
      if (login == null || login.error != null) {
        diag.add(
          'ASUS etap $loginPath: brak odpowiedzi (${login?.error ?? 'brak'}), próbuję kolejną drogę panelu',
        );
        continue;
      }
      final lower = login.body.toLowerCase();
      final backToLogin =
          lower.contains('main_login.asp') &&
          (lower.contains('location') || lower.contains('href'));
      final explicitReject =
          !hasToken &&
          (login.status == 401 ||
              lower.contains('incorrect') ||
              lower.contains('invalid username') ||
              lower.contains('invalid password') ||
              lower.contains('błędne') ||
              lower.contains('nieprawidłowe') ||
              (useNonce && backToLogin));
      final cookieHeader = cookies.join('; ');
      RouterLoginResult? parsed = parseAsusWrtAppGet(login.body);

      if (hasToken || !explicitReject) {
        final hooks = <String>[
          'nvram_get(productid);nvram_get(odmpid);nvram_get(firmver);'
              'nvram_get(firmware);nvram_get(buildno);nvram_get(extendno);'
              'nvram_get(hw_version)',
          'nvram_get(productid);nvram_get(firmver);nvram_get(buildno)',
        ];
        for (final hookText in hooks) {
          if (parsed?.model != null && parsed?.firmware != null) break;
          final hook = Uri.encodeQueryComponent(hookText);
          final appGetUri = asusStageUri(base, '/appGet.cgi', 'hook=$hook');
          final status = await _panelRequest(
            client,
            'GET',
            appGetUri,
            userAgent: browserUa,
            timeout: const Duration(seconds: 15),
            returnError: true,
            headers: {
              if (cookieHeader.isNotEmpty) 'cookie': cookieHeader,
              'referer': base.resolve('/index.asp').toString(),
            },
          );
          final fromAppGet =
              status == null || status.error != null || status.status >= 400
              ? null
              : parseAsusWrtAppGet(status.body) ??
                    parsePanelPage(
                      status.body,
                      basis: 'odczytane po zalogowaniu do routera (ASUSWRT), tylko odczyt',
                    );
          diag.add(
            'ASUS etap appGet.cgi: ${asusSafeDiagUri(appGetUri)} '
            '${status?.diagStatus ?? 'brak odpowiedzi'}, model '
            '${fromAppGet?.model ?? 'brak'}, oprogramowanie '
            '${fromAppGet?.firmware ?? 'brak'}',
          );
          if (fromAppGet?.model != null || fromAppGet?.firmware != null) {
            parsed = fromAppGet;
          }
        }
        if (parsed?.model == null || parsed?.firmware == null) {
          for (final path in const ['/index.asp']) {
            final page = await _panelRequest(
              client,
              'GET',
              base.resolve(path),
              userAgent: browserUa,
              timeout: const Duration(seconds: 15),
              returnError: true,
              headers: {
                if (cookieHeader.isNotEmpty) 'cookie': cookieHeader,
                'referer': base.toString(),
              },
            );
            final fromPage =
                page == null || page.error != null || page.status >= 400
                ? null
                : parseAsusWrtAppGet(page.body) ??
                      parsePanelPage(
                        page.body,
                        basis: 'odczytane po zalogowaniu do routera (ASUSWRT), tylko odczyt',
                      );
            diag.add(
              'ASUS etap strona po zalogowaniu $path: '
              '${asusSafeDiagUri(asusStageUri(base, path))} status '
              '${page?.status ?? 'brak odpowiedzi'}, model '
              '${fromPage?.model ?? 'brak'}, oprogramowanie '
              '${fromPage?.firmware ?? 'brak'}',
            );
            if (fromPage?.model != null && fromPage?.firmware != null) {
              parsed = fromPage;
              break;
            }
            if (parsed == null && fromPage != null) parsed = fromPage;
          }
        }
      }
      // Zamknij sesję; hasło, nonce i ciasteczka nie są zapisywane.
      try {
        await _panelRequest(
          client,
          'GET',
          base.resolve('/Logout.asp'),
          userAgent: browserUa,
          timeout: const Duration(seconds: 15),
          returnError: true,
          headers: {if (cookieHeader.isNotEmpty) 'cookie': cookieHeader},
        );
      } catch (_) {}
      if (parsed?.model != null || parsed?.firmware != null) return parsed;
      if (explicitReject) {
        diag.add('ASUS etap $loginPath: logowanie odrzucone przez router');
        return const RouterLoginResult(
          basis: 'logowanie ASUSWRT',
          error: 'Logowanie odrzucone przez router ASUS. Sprawdź login i hasło do routera.',
        );
      }
      diag.add(
        'ASUS etap appGet.cgi: ${asusSafeDiagUri(asusStageUri(base, '/appGet.cgi'))} zalogowanie nie dało '
        'modelu/firmware (ciasteczko sesji: ${hasToken ? 'tak' : 'nie'})',
      );
      // Próbuj kolejną drogę panelu (HTTPS 8443 / HTTP), bez innych paneli.
    }
    if (detectedAsus) {
      return const RouterLoginResult(
        basis: 'logowanie ASUSWRT',
        error:
            'Panel ASUS został wykryty, ale nie udało się odczytać '
            'wersji oprogramowania. Skopiuj diagnostykę rozpoznania '
            'i podeślij ją Mario.',
      );
    }
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Celowane, tylko-do-odczytu endpointy paneli producentów. Próbujemy je
/// przed ogólnym formularzem, żeby nie zgadywać pól logowania i nie
/// ryzykować blokady konta wieloma próbami. Hasło idzie wyłącznie do
/// bramy w sieci lokalnej i nie trafia do diagnostyki.
Future<RouterLoginResult?> _loginVendorApi(
  String gateway,
  String username,
  String password,
  List<String> diag,
) async {
  final client = _localClient();
  final basic = 'Basic ${base64Encode(utf8.encode('$username:$password'))}';
  try {
    // Endpointy GET z Basic Auth / sesją panelu: Netgear, Huawei,
    // Xiaomi, FRITZ!Box, Zyxel, Cisco RV, TP-Link/Mercusys/Tenda.
    const getPaths = [
      '/currentsetting.htm',
      '/api/device/information',
      '/api/system/deviceinfo',
      '/cgi-bin/luci/api/xqsystem/init_info',
      '/data.lua?xhr=1&page=overview',
      '/getBasicInformation',
      '/api/system/status',
      '/status.html',
      '/info.html',
      '/cgi-bin/webproc?getpage=html/index.html',
    ];
    for (final scheme in const ['http', 'https']) {
      for (final path in getPaths) {
        final resp = await _panelRequest(
          client,
          'GET',
          Uri(scheme: scheme, host: gateway, path: path),
          headers: {'authorization': basic},
        );
        if (resp == null || resp.status >= 400) continue;
        final parsed = parsePanelPage(
          resp.body,
          basis:
              'odczytane po zalogowaniu do routera (panel producenta $path), '
              'tylko odczyt',
        );
        if (parsed?.model != null) {
          diag.add('panel producenta $scheme$path: model odczytany');
          return parsed;
        }
      }
    }

    // D-Link HNAP oraz Linksys JNAP: zapytania tylko o informacje
    // o urządzeniu, bez zmian konfiguracji.
    final hnap = await _panelRequest(
      client,
      'POST',
      Uri(scheme: 'http', host: gateway, path: '/HNAP1/'),
      body:
          '<?xml version="1.0" encoding="utf-8"?>'
          '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/">'
          '<soap:Body><GetDeviceSettings xmlns="http://purenetworks.com/HNAP1/"/>'
          '</soap:Body></soap:Envelope>',
      contentType: ContentType('text', 'xml'),
      headers: {
        'authorization': basic,
        'SOAPAction': '"http://purenetworks.com/HNAP1/GetDeviceSettings"',
      },
    );
    if (hnap != null && hnap.status < 400) {
      final parsed = parsePanelPage(
        hnap.body,
        basis:
            'odczytane po zalogowaniu do routera (D-Link HNAP), tylko odczyt',
      );
      diag.add('D-Link HNAP: status ${hnap.status}');
      if (parsed?.model != null) return parsed;
    }
    final jnap = await _panelRequest(
      client,
      'POST',
      Uri(scheme: 'https', host: gateway, path: '/JNAP/'),
      body: jsonEncode(const <String, Object?>{}),
      contentType: ContentType.json,
      headers: {
        'authorization': basic,
        'X-JNAP-Action': 'http://linksys.com/jnap/core/GetDeviceInfo',
      },
    );
    if (jnap != null && jnap.status < 400) {
      final parsed = parsePanelPage(
        jnap.body,
        basis:
            'odczytane po zalogowaniu do routera (Linksys JNAP), tylko odczyt',
      );
      diag.add('Linksys JNAP: status ${jnap.status}');
      if (parsed?.model != null) return parsed;
    }
    diag.add('panele producentów: celowane endpointy nie podały modelu');
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Logowanie formularzem panelu producenta (TP-Link, ASUS, Xiaomi,
/// Netgear, D-Link, Tenda, Mercusys, FRITZ!Box i podobne): odczytujemy
/// stronę logowania, wysyłamy typowe pola loginu/hasła z ciasteczkami,
/// a potem strony statusu. Tylko odczyt, sesja nie jest zapisywana.
Future<RouterLoginResult?> _loginFormPanel(
  String gateway,
  String username,
  String password,
  List<String> diag,
) async {
  final client = _localClient();
  try {
    for (final (scheme, port) in const [
      ('http', 80),
      ('https', 443),
      ('http', 8080),
      ('https', 8443),
    ]) {
      final base = Uri(scheme: scheme, host: gateway, port: port);
      final home = await _panelRequest(client, 'GET', base);
      if (home == null) continue;
      final title = _htmlTitle(home.body);
      diag.add(
        'panel $scheme:$port status ${home.status}, '
        'tytuł: ${title ?? 'brak'}',
      );
      // Model czasem widać już na stronie logowania producenta.
      final fromHome = parsePanelPage(
        home.body,
        basis: 'odczytane ze strony logowania panelu producenta',
      );
      if (fromHome?.model != null) return fromHome;

      // Pola formularza ze strony + typowe nazwy pól producentów.
      final fieldNames = RegExp(
        r'name=["\x27]([A-Za-z0-9_\-\[\]]+)["\x27]',
        caseSensitive: false,
      ).allMatches(home.body).map((m) => m.group(1)!).toSet();
      final userFields = <String>{
        ...fieldNames.where(
          (f) => RegExp(
            r'user|login|account|name',
            caseSensitive: false,
          ).hasMatch(f),
        ),
        'username',
        'login_username',
        'user',
        'account',
        'luci_username',
      };
      final passFields = <String>{
        ...fieldNames.where(
          (f) => RegExp(r'pass|pwd', caseSensitive: false).hasMatch(f),
        ),
        'password',
        'login_passwd',
        'passwd',
        'pwd',
        'luci_password',
      };
      final formAction = RegExp(
        r'<form[^>]*action=["\x27]([^"\x27]+)["\x27]',
        caseSensitive: false,
      ).firstMatch(home.body)?.group(1);
      final loginPaths = <String>{
        if (formAction != null && !formAction.startsWith('http'))
          formAction.startsWith('/') ? formAction : '/$formAction',
        '/login.cgi',
        '/cgi-bin/luci',
        '/login',
        '/api/login',
        '/',
      };
      final cookieHeader = home.cookies.join('; ');
      for (final path in loginPaths) {
        for (final userField in userFields.take(3)) {
          for (final passField in passFields.take(3)) {
            final encodedPass = passField == 'login_passwd'
                ? base64Encode(utf8.encode(password))
                : password;
            final resp = await _panelRequest(
              client,
              'POST',
              base.resolve(path),
              body:
                  '${Uri.encodeQueryComponent(userField)}='
                  '${Uri.encodeQueryComponent(username)}&'
                  '${Uri.encodeQueryComponent(passField)}='
                  '${Uri.encodeQueryComponent(encodedPass)}',
              contentType: ContentType('application', 'x-www-form-urlencoded'),
              headers: {
                if (cookieHeader.isNotEmpty) 'cookie': cookieHeader,
                'referer': base.toString(),
              },
            );
            if (resp == null) continue;
            final cookies = {...home.cookies, ...resp.cookies}.join('; ');
            final fromLogin = parsePanelPage(
              resp.body,
              basis:
                  'odczytane po zalogowaniu do routera (panel producenta), '
                  'tylko odczyt',
            );
            if (fromLogin?.model != null &&
                resp.status != 401 &&
                !resp.body.toLowerCase().contains('incorrect password')) {
              diag.add('panel $scheme:$port$path: zalogowano, model odczytany');
              return fromLogin;
            }
            // Strony statusu po zalogowaniu (różni producenci).
            if (cookies.isNotEmpty && resp.status < 400) {
              for (final statusPath in const [
                '/',
                '/index.html',
                '/status.html',
                '/cgi-bin/luci/admin/status/overview',
                '/ajax_status.xml',
                '/appGet.cgi?hook=nvram_get(productid)',
                '/api/system/status',
                '/data.lua?xhr=1&page=overview',
              ]) {
                final status = await _panelRequest(
                  client,
                  'GET',
                  base.resolve(statusPath),
                  headers: {'cookie': cookies},
                );
                if (status == null || status.status >= 400) continue;
                final parsed = parsePanelPage(
                  status.body,
                  basis:
                      'odczytane po zalogowaniu do routera '
                      '(strona statusu producenta), tylko odczyt',
                );
                if (parsed?.model != null) {
                  diag.add(
                    'panel $scheme:$port$statusPath: model ze strony statusu',
                  );
                  return parsed;
                }
              }
            }
          }
        }
      }
      diag.add(
        'panel $scheme:$port: treść strony logowania: '
        '${sanitizeDiagnostic(home.body, maxLength: 500)}',
      );
    }
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<RouterLoginResult?> _loginBasicAuth(
  String gateway,
  String username,
  String password,
  List<String> diag,
) async {
  final client = _localClient();
  try {
    for (final scheme in const ['http', 'https']) {
      final resp = await _panelRequest(
        client,
        'GET',
        Uri(scheme: scheme, host: gateway, path: '/'),
        headers: {
          'authorization':
              'Basic ${base64Encode(utf8.encode('$username:$password'))}',
        },
      );
      if (resp == null) continue;
      diag.add(
        'Basic Auth $scheme: status ${resp.status}, '
        'tytuł: ${_htmlTitle(resp.body) ?? 'brak'}',
      );
      if (resp.status == 401) continue;
      final parsed = parsePanelPage(
        resp.body,
        basis: 'odczytane po zalogowaniu do routera (panel WWW), tylko odczyt',
      );
      if (parsed != null && parsed.model != null) return parsed;
      final ident = identifyRouter(
        panel: PanelInfo(
          title: _htmlTitle(resp.body),
          bodyText: resp.body,
          path: '/',
        ),
      );
      if (ident.model != null || ident.manufacturer != null) {
        return RouterLoginResult(
          manufacturer: ident.manufacturer,
          model: ident.model,
          firmware: ident.firmware?.displayName,
          basis:
              'odczytane po zalogowaniu do routera (panel WWW), tylko odczyt',
        );
      }
    }
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Opcjonalne logowanie do bramy wyłącznie po to, żeby poznać sprzęt.
/// Hasło żyje tylko w pamięci na czas wywołania: nie jest zapisywane,
/// logowane ani wysyłane nigdzie poza adres bramy w sieci lokalnej.
/// Wynik zawsze niesie diagnostykę prób (bez hasła) do ekranu Sprzęt.
Future<RouterLoginResult> loginToRouter({
  required String gateway,
  required String username,
  required String password,
}) async {
  final diag = <String>['brama: $gateway, login: $username'];
  RouterLoginResult withDiag(RouterLoginResult r) => RouterLoginResult(
    manufacturer: r.manufacturer,
    model: r.model,
    boardName: r.boardName,
    firmware: r.firmware,
    kernel: r.kernel,
    basis: r.basis,
    error: r.error,
    diagnostic: diag.join('\n'),
  );

  // ASUS najpierw: _loginAsus wysyła hasło dopiero, gdy panel wygląda
  // na ASUSWRT, a wcześniejsze próby innych paneli mogłyby zablokować
  // konto routera ASUS po błędnych logowaniach.
  final asusFirst = await _loginAsus(gateway, username, password, diag);
  if (asusFirst != null && asusFirst.ok) return withDiag(asusFirst);
  if (asusFirst?.error != null) return withDiag(asusFirst!);
  for (final scheme in const ['http', 'https']) {
    final ubus = await _loginUbus(scheme, gateway, username, password, diag);
    if (ubus != null && ubus.ok) return withDiag(ubus);
    if (ubus?.error != null) return withDiag(ubus!);
  }
  for (final scheme in const ['http', 'https']) {
    final luci = await _loginLuci(scheme, gateway, username, password, diag);
    if (luci != null && luci.ok) return withDiag(luci);
    if (luci?.error != null) return withDiag(luci!);
  }
  final mikrotik = await _loginMikrotik(gateway, username, password, diag);
  if (mikrotik != null && mikrotik.ok) return withDiag(mikrotik);
  final vendor = await _loginVendorApi(gateway, username, password, diag);
  if (vendor != null && vendor.ok) return withDiag(vendor);
  final form = await _loginFormPanel(gateway, username, password, diag);
  if (form != null && form.ok) return withDiag(form);
  final basic = await _loginBasicAuth(gateway, username, password, diag);
  if (basic != null && basic.ok) return withDiag(basic);
  return withDiag(
    const RouterLoginResult(
      basis: 'logowanie do routera',
      error:
          'Nie udało się odczytać modelu po zalogowaniu. Panel tego '
          'routera może wymagać innego sposobu logowania. Skopiuj tekst '
          'z sekcji „Diagnostyka rozpoznania” poniżej i podeślij go '
          'Mario, albo wpisz model z tabliczki.',
    ),
  );
}
