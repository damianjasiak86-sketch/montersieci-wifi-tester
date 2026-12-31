import 'dart:convert';

// Wbudowana baza specyfikacji popularnych w Polsce routerów/AP/mesh.
// Działa offline. Wartości tylko tam, gdzie są pewne; pole puste =
// „brak danych”, nie zgadujemy. Źródło: dane producentów, stan 2026-12-31.

class HardwareSpec {
  const HardwareSpec({
    required this.manufacturer,
    required this.model,
    required this.wifiGeneration,
    required this.bandsAndSpeeds,
    required this.ports,
    this.poe,
    this.power,
    required this.defaultPanel,
    required this.manufacturerUrl,
    this.aliases = const [],
    this.isFirmware = false,
  });

  final String manufacturer;
  final String model;
  final String wifiGeneration;
  final String bandsAndSpeeds;
  final String ports;
  final String? poe;
  final String? power;
  final String defaultPanel;
  final String manufacturerUrl;
  final List<String> aliases;

  /// true = wpis opisuje oprogramowanie (np. OpenWrt), nie model sprzętu.
  /// Taki wpis nigdy nie jest dopasowywany jako model routera.
  final bool isFirmware;

  String get displayName => '$manufacturer $model';

  Map<String, Object?> toJson() => {
    'manufacturer': manufacturer,
    'model': model,
    'wifiGeneration': wifiGeneration,
    'bandsAndSpeeds': bandsAndSpeeds,
    'ports': ports,
    if (poe != null) 'poe': poe,
    if (power != null) 'power': power,
    'defaultPanel': defaultPanel,
    'manufacturerUrl': manufacturerUrl,
    'aliases': aliases,
    if (isFirmware) 'isFirmware': true,
  };

  factory HardwareSpec.fromJson(Map<String, dynamic> json) {
    String req(String key) {
      final v = json[key];
      if (v is! String || v.trim().isEmpty) {
        throw FormatException('Brak wymaganego pola $key w bazie sprzętu');
      }
      return v.trim();
    }

    final aliasesRaw = json['aliases'] ?? const [];
    if (aliasesRaw is! List ||
        aliasesRaw.any((a) => a is! String || a.trim().isEmpty)) {
      throw const FormatException('Nieprawidłowe aliasy w bazie sprzętu');
    }
    final poe = json['poe'];
    final power = json['power'];
    if ((poe != null && poe is! String) ||
        (power != null && power is! String)) {
      throw const FormatException('Nieprawidłowe pola PoE/zasilania');
    }
    return HardwareSpec(
      manufacturer: req('manufacturer'),
      model: req('model'),
      wifiGeneration: req('wifiGeneration'),
      bandsAndSpeeds: req('bandsAndSpeeds'),
      ports: req('ports'),
      poe: poe as String?,
      power: power as String?,
      defaultPanel: req('defaultPanel'),
      manufacturerUrl: req('manufacturerUrl'),
      aliases: aliasesRaw.cast<String>(),
      isFirmware: json['isFirmware'] == true,
    );
  }
}

const hardwareDbDate = '2026-12-31';
const hardwareDbVersion = 20261231;

/// Aktywna baza: wbudowana albo nowsza pobrana z internetu i zapisana
/// lokalnie. Rozpoznawanie zawsze korzysta z aktywnej bazy.
List<HardwareSpec> activeHardwareDb = hardwareDb;
int activeHardwareDbVersion = hardwareDbVersion;
String activeHardwareDbDate = hardwareDbDate;
String activeHardwareDbSource = 'wbudowana';
DateTime? activeHardwareDbDownloadedAt;

String get activeHardwareDbDescription {
  final downloaded = activeHardwareDbDownloadedAt;
  final when = downloaded == null
      ? ''
      : ', pobrana ${downloaded.toIso8601String().substring(0, 10)}';
  return 'baza $activeHardwareDbSource, wersja $activeHardwareDbVersion '
      '($activeHardwareDbDate)$when, ${activeHardwareDb.length} modeli';
}

/// Paczka bazy sprzętu z pliku JSON (repozytorium projektu).
class HardwareDbBundle {
  const HardwareDbBundle({
    required this.version,
    required this.date,
    required this.models,
  });
  final int version;
  final String date;
  final List<HardwareSpec> models;

  Map<String, Object?> toJson() => {
    'version': version,
    'date': date,
    'models': models.map((m) => m.toJson()).toList(),
  };
}

/// Parsuje i waliduje bazę JSON. Uszkodzona albo podejrzanie mała baza
/// rzuca FormatException i nigdy nie zastępuje działającej bazy.
HardwareDbBundle parseHardwareDbJson(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Baza sprzętu nie jest obiektem JSON');
  }
  final version = decoded['version'];
  final date = decoded['date'];
  final modelsRaw = decoded['models'];
  if (version is! int || version <= 0) {
    throw const FormatException('Brak wersji bazy sprzętu');
  }
  if (date is! String || DateTime.tryParse(date) == null) {
    throw const FormatException('Brak daty bazy sprzętu');
  }
  if (modelsRaw is! List || modelsRaw.length < 20 || modelsRaw.length > 5000) {
    throw const FormatException('Podejrzana liczba modeli w bazie sprzętu');
  }
  final models = <HardwareSpec>[];
  final seen = <String>{};
  for (final item in modelsRaw) {
    if (item is! Map<String, dynamic>) {
      throw const FormatException('Model w bazie nie jest obiektem JSON');
    }
    final spec = HardwareSpec.fromJson(item);
    final key = '${spec.manufacturer}|${spec.model}'.toLowerCase();
    if (!seen.add(key)) {
      throw FormatException('Zduplikowany model w bazie: ${spec.displayName}');
    }
    models.add(spec);
  }
  return HardwareDbBundle(version: version, date: date, models: models);
}

/// Czy pobrana baza jest nowsza od aktywnej.
bool isNewerHardwareDb(HardwareDbBundle bundle) =>
    bundle.version > activeHardwareDbVersion;

/// Włącza zwalidowaną bazę jako aktywną.
void activateHardwareDb(
  HardwareDbBundle bundle, {
  required String source,
  DateTime? downloadedAt,
}) {
  activeHardwareDb = bundle.models;
  activeHardwareDbVersion = bundle.version;
  activeHardwareDbDate = bundle.date;
  activeHardwareDbSource = source;
  activeHardwareDbDownloadedAt = downloadedAt;
}

const List<HardwareSpec> hardwareDb = [
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer AX55',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer C6',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer BE550',
    wifiGeneration: 'WiFi 7',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2880 Mb/s + 6 GHz do 5760 Mb/s (BE9300)',
    ports: '4× LAN 2,5 Gb/s, 1× WAN 2,5 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Deco X50',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), mesh',
    ports: '3× 1 Gb/s (WAN/LAN automatycznie) na węzeł',
    poe: 'brak (wersja Deco X50-PoE ma PoE)',
    defaultPanel: 'aplikacja Deco, zwykle 192.168.68.1',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Deco X50', 'X50'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Deco M4',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), mesh',
    ports: '2× 1 Gb/s (WAN/LAN automatycznie) na węzeł',
    poe: 'brak',
    power: '12 V/1,2 A',
    defaultPanel: 'aplikacja Deco, zwykle 192.168.68.1',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Deco M4', 'Deco M4R', 'M4R', 'M4R 1.0'],
  ),

  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Deco M5',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 400 Mb/s + 5 GHz do 867 Mb/s (AC1300), mesh',
    ports: '2× 1 Gb/s (WAN/LAN automatycznie) na węzeł',
    poe: 'brak',
    power: '12 V/1,2 A',
    defaultPanel: 'aplikacja Deco, zwykle 192.168.68.1',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Deco M5', 'Deco M5R', 'M5R'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Deco E4',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), mesh',
    ports: '2× 100 Mb/s (WAN/LAN automatycznie) na węzeł',
    poe: 'brak',
    defaultPanel: 'aplikacja Deco, zwykle 192.168.68.1',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Deco E4', 'Deco E4R', 'E4R'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Deco S4',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), mesh',
    ports: '2× 1 Gb/s (WAN/LAN automatycznie) na węzeł',
    poe: 'brak',
    defaultPanel: 'aplikacja Deco, zwykle 192.168.68.1',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Deco S4', 'Deco S4R', 'S4R'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX58U',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX58U', 'AX58U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX86U',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 861 Mb/s + 5 GHz do 4804 Mb/s (AX5700)',
    ports: '4× LAN 1 Gb/s, 1× 2,5 Gb/s (WAN/LAN), 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX86U', 'AX86U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'ZenWiFi XD4',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800), AiMesh',
    ports: '1× LAN 1 Gb/s, 1× WAN 1 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['ZenWiFi XD4', 'XD4'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC51U',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 433 Mb/s (AC750)',
    ports: '4× LAN 100 Mb/s, 1× WAN 100 Mb/s, USB 2.0',
    poe: 'brak',
    power: '12 V/1 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC51U', 'AC51U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC53',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 433 Mb/s (AC750)',
    ports: '2× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    power: '12 V/1 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC53', 'AC53'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC57U',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 2.0',
    poe: 'brak',
    power: '12 V/1,5 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC57U', 'AC57U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC65P',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.1',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC65P', 'AC65P'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC66U B1',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.0, USB 2.0',
    poe: 'brak',
    power: '19 V/1,75 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC66U B1', 'AC66U B1', 'RT-AC66U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC85P',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 1733 Mb/s (AC2400)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.1',
    poe: 'brak',
    power: '12 V/2,5 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC85P', 'AC85P'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC86U',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 750 Mb/s + 5 GHz do 2167 Mb/s (AC2900)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.0, USB 2.0',
    poe: 'brak',
    power: '19 V/1,75 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC86U', 'AC86U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC88U',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 1000 Mb/s + 5 GHz do 2167 Mb/s (AC3100)',
    ports: '8× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.0, USB 2.0',
    poe: 'brak',
    power: '19 V/2,37 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC88U', 'AC88U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC1200',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN, 1× WAN (100 Mb/s; wersja GU: 1 Gb/s i USB 2.0)',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC1200', 'RT-AC1200GU', 'RT-AC1200 V2'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC1500UHP',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 867 Mb/s (AC1500)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 2.0',
    poe: 'brak',
    power: '12 V/1,5 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC1500UHP', 'AC1500UHP'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX53U',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB',
    poe: 'brak',
    power: '12 V/1,5 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX53U', 'AX53U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX55',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX55', 'AX55'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX56U',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.0',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX56U', 'AX56U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX57',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX57', 'AX57'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX82U',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.0',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX82U', 'AX82U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX88U',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 1148 Mb/s + 5 GHz do 4804 Mb/s (AX6000)',
    ports: '8× LAN 1 Gb/s, 1× WAN 1 Gb/s, 2× USB 3.0',
    poe: 'brak',
    power: '19 V/2,37 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX88U', 'AX88U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX92U',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 400 Mb/s + 5 GHz do 867 Mb/s + 5 GHz do 4804 Mb/s (AX6100, trójpasmowy)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.0, USB 2.0',
    poe: 'brak',
    power: '19 V/1,75 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX92U', 'AX92U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AXE7800',
    wifiGeneration: 'WiFi 6E',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s + 6 GHz do 2402 Mb/s (AXE7800)',
    ports: '1× 2,5 Gb/s WAN/LAN, 1× 1 Gb/s WAN/LAN, 3× LAN 1 Gb/s, USB 3.2',
    poe: 'brak',
    power: '12 V/3 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AXE7800', 'AXE7800'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-BE58U',
    wifiGeneration: 'WiFi 7',
    bandsAndSpeeds: '2,4 GHz do 688 Mb/s + 5 GHz do 2882 Mb/s (BE3600)',
    ports: '1× 2,5 Gb/s WAN/LAN, 1× 1 Gb/s WAN/LAN, 3× LAN 1 Gb/s, USB 3.2',
    poe: 'brak',
    power: '12 V/2 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-BE58U', 'BE58U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-BE86U',
    wifiGeneration: 'WiFi 7',
    bandsAndSpeeds: '2,4 GHz do 1032 Mb/s + 5 GHz do 5764 Mb/s (BE6800)',
    ports: '1× 10 Gb/s WAN/LAN, 1× 2,5 Gb/s WAN/LAN, 3× LAN 2,5 Gb/s, USB 3.2, USB 2.0',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-BE86U', 'BE86U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'TUF-AX3000',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.1',
    poe: 'brak',
    power: '19 V/1,75 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['TUF-AX3000', 'TUF Gaming AX3000'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'TUF-AX5400',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.2',
    poe: 'brak',
    power: '12 V/2,5 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['TUF-AX5400', 'TUF Gaming AX5400'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'TUF-AX6000',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 1148 Mb/s + 5 GHz do 4804 Mb/s (AX6000)',
    ports: '1× WAN 2,5 Gb/s, 1× LAN 2,5 Gb/s, 4× LAN 1 Gb/s, USB 3.2',
    poe: 'brak',
    power: '12 V/2,5 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['TUF-AX6000', 'TUF Gaming AX6000'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'ROG Rapture GT-AX6000',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 1148 Mb/s + 5 GHz do 4804 Mb/s (AX6000)',
    ports: '2× 2,5 Gb/s (WAN/LAN), 4× LAN 1 Gb/s, USB 3.2, USB 2.0',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['GT-AX6000', 'ROG Rapture GT-AX6000'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'ZenWiFi XD5',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), AiMesh',
    ports: '1× WAN/LAN 1 Gb/s, 1× LAN 1 Gb/s na węzeł',
    poe: 'brak',
    power: '12 V/1,5 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['ZenWiFi XD5', 'XD5'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'ZenWiFi XD6',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400), AiMesh',
    ports: 'XD6: 1× WAN 1 Gb/s, 3× LAN 1 Gb/s; XD6S: 1× WAN, 1× LAN na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['ZenWiFi XD6', 'XD6', 'XD6S'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'ZenWiFi XT8',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s + 5 GHz do 4804 Mb/s (AX6600), AiMesh',
    ports: '1× WAN 2,5 Gb/s, 3× LAN 1 Gb/s, USB 3.0 na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['ZenWiFi XT8', 'XT8', 'ZenWiFi AX'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'ZenWiFi XT9',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s + 5 GHz do 4804 Mb/s (AX7800), AiMesh',
    ports: '1× WAN 2,5 Gb/s, 3× LAN 1 Gb/s, USB 3.0 na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['ZenWiFi XT9', 'XT9'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'ZenWiFi ET8',
    wifiGeneration: 'WiFi 6E',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s + 6 GHz do 4804 Mb/s (AXE6600), AiMesh',
    ports: '1× WAN 2,5 Gb/s, 3× LAN 1 Gb/s, USB 3.0 na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['ZenWiFi ET8', 'ET8'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'ExpertWiFi EBR63',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.2, USB 2.0',
    poe: 'brak',
    power: '12 V/2 A',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['ExpertWiFi EBR63', 'EBR63'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'ExpertWiFi EBA63',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: 'PoE 802.3af (zasilanie przez Ethernet)',
    power: '12 V/1,5 A albo PoE 802.3af',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['ExpertWiFi EBA63', 'EBA63'],
  ),
  HardwareSpec(
    manufacturer: 'FRITZ!',
    model: 'FRITZ!Box 7590 AX',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 2400 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, DSL',
    poe: 'brak',
    defaultPanel: '192.168.178.1 albo fritz.box',
    manufacturerUrl: 'https://pl.avm.de/',
    aliases: ['7590 AX', 'FRITZ!Box 7590'],
  ),
  HardwareSpec(
    manufacturer: 'FRITZ!',
    model: 'FRITZ!Box 7530 AX',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 1200 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s (LAN1 może być WAN), DSL',
    poe: 'brak',
    defaultPanel: '192.168.178.1 albo fritz.box',
    manufacturerUrl: 'https://pl.avm.de/',
    aliases: ['7530 AX', 'FRITZ!Box 7530'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'Orbi RBK752',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 600 + 5 GHz do 1200 + 5 GHz do 2400 Mb/s (AX4200), mesh',
    ports: 'router: 3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo orbilogin.com',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['Orbi RBK752', 'RBR750', 'RBK752'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'Nighthawk RAX50',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 4800 Mb/s (AX5400)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['RAX50', 'Nighthawk RAX50'],
  ),
  HardwareSpec(
    manufacturer: 'Xiaomi',
    model: 'Router AX3000',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.31.1 albo miwifi.com',
    manufacturerUrl: 'https://www.mi.com/pl/',
    aliases: ['Xiaomi AX3000', 'RA80', 'Mi Router AX3000'],
  ),
  HardwareSpec(
    manufacturer: 'Xiaomi',
    model: 'Mi Router 4A Gigabit',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '2× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.31.1 albo miwifi.com',
    manufacturerUrl: 'https://www.mi.com/pl/',
    aliases: ['Mi Router 4A', 'R4A'],
  ),
  HardwareSpec(
    manufacturer: 'Huawei',
    model: 'AX3',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× 1 Gb/s (WAN/LAN automatycznie)',
    poe: 'brak',
    defaultPanel: '192.168.3.1',
    manufacturerUrl: 'https://consumer.huawei.com/pl/',
    aliases: ['Huawei AX3', 'WS7100'],
  ),
  HardwareSpec(
    manufacturer: 'Mercusys',
    model: 'MR70X',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '2× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo mwlogin.net',
    manufacturerUrl: 'https://www.mercusys.com/pl/',
    aliases: ['MR70X'],
  ),
  HardwareSpec(
    manufacturer: 'Tenda',
    model: 'RX9 Pro',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tendawifi.com',
    manufacturerUrl: 'https://www.tendacn.com/pl/',
    aliases: ['RX9 Pro', 'RX9'],
  ),
  HardwareSpec(
    manufacturer: 'Ubiquiti',
    model: 'UniFi U6 Pro',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 573 Mb/s + 5 GHz do 4800 Mb/s, punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: 'PoE 802.3af (zasilanie przez Ethernet)',
    defaultPanel: 'kontroler UniFi (AP nie ma własnego panelu WWW)',
    manufacturerUrl: 'https://ui.com/pl/',
    aliases: ['U6 Pro', 'U6-Pro'],
  ),
  HardwareSpec(
    manufacturer: 'Ubiquiti',
    model: 'UniFi Dream Machine',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 1733 Mb/s (AC1733)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 (UniFi OS)',
    manufacturerUrl: 'https://ui.com/pl/',
    aliases: ['Dream Machine', 'UDM'],
  ),
  HardwareSpec(
    manufacturer: 'MikroTik',
    model: 'hAP ax2',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '5× 1 Gb/s (ether1 zwykle WAN)',
    poe: 'PoE-in pasywne 18-28 V (ether1)',
    defaultPanel: '192.168.88.1 (WebFig/WinBox)',
    manufacturerUrl: 'https://mikrotik.com/',
    aliases: ['hAP ax2', 'C52iG'],
  ),
  HardwareSpec(
    manufacturer: 'MikroTik',
    model: 'hAP ac2',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '5× 1 Gb/s (ether1 zwykle WAN)',
    poe: 'PoE-in pasywne 18-28 V (ether1)',
    defaultPanel: '192.168.88.1 (WebFig/WinBox)',
    manufacturerUrl: 'https://mikrotik.com/',
    aliases: ['hAP ac2', 'RBD52G'],
  ),
  HardwareSpec(
    manufacturer: 'D-Link',
    model: 'DIR-853',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 400 Mb/s + 5 GHz do 867 Mb/s (AC1300)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1',
    manufacturerUrl: 'https://www.dlink.com/pl/pl/',
    aliases: ['DIR-853'],
  ),
  // Bramy/firewalle (często maszyna wirtualna albo osobny sprzęt):
  // rozpoznawane na poziomie producent/system, bez zgadywania modelu.
  HardwareSpec(
    manufacturer: 'Sophos',
    model: 'XG Firewall (SFOS)',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — firewall, punkty dostępowe osobno',
    ports: 'zależne od sprzętu albo maszyny wirtualnej',
    poe: 'brak danych',
    defaultPanel: 'https://adres-bramy:4444',
    manufacturerUrl: 'https://www.sophos.com/',
    aliases: ['Sophos XG', 'Sophos Firewall', 'SFOS', 'Sophos'],
  ),
  HardwareSpec(
    manufacturer: 'OPNsense',
    model: 'OPNsense (firewall)',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — firewall, punkty dostępowe osobno',
    ports: 'zależne od sprzętu albo maszyny wirtualnej',
    poe: 'brak danych',
    defaultPanel: 'https://192.168.1.1',
    manufacturerUrl: 'https://opnsense.org/',
    aliases: ['OPNsense'],
  ),
  HardwareSpec(
    manufacturer: 'Netgate',
    model: 'pfSense (firewall)',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — firewall, punkty dostępowe osobno',
    ports: 'zależne od sprzętu albo maszyny wirtualnej',
    poe: 'brak danych',
    defaultPanel: 'https://192.168.1.1',
    manufacturerUrl: 'https://www.pfsense.org/',
    aliases: ['pfSense'],
  ),
  HardwareSpec(
    manufacturer: 'MikroTik',
    model: 'RouterOS (brama)',
    wifiGeneration: 'zależna od modelu (brama/firewall)',
    bandsAndSpeeds: 'zależne od modelu urządzenia',
    ports: 'zależne od modelu urządzenia',
    poe: 'brak danych',
    defaultPanel: '192.168.88.1 (WebFig/WinBox)',
    manufacturerUrl: 'https://mikrotik.com/',
    aliases: ['RouterOS', 'ROSSSH'],
  ),
  HardwareSpec(
    manufacturer: 'Ubiquiti',
    model: 'UniFi Gateway',
    wifiGeneration: 'brak (brama, WiFi z punktów dostępowych)',
    bandsAndSpeeds: 'nie dotyczy — brama, punkty dostępowe osobno',
    ports: 'zależne od modelu (USG/UXG/UCG)',
    poe: 'brak danych',
    defaultPanel: 'UniFi OS / kontroler UniFi',
    manufacturerUrl: 'https://ui.com/pl/',
    aliases: ['UniFi Gateway', 'USG', 'UXG', 'Cloud Gateway'],
  ),
  // Popularny sprzęt często używany z OpenWrt (specyfikacja sprzętu;
  // oprogramowanie może być OpenWrt zamiast oryginalnego producenta).
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer C7',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, 2× USB',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net (OpenWrt: 192.168.1.1)',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer C7', 'C7 v2', 'C7 v5'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer A7',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, 2× USB',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net (OpenWrt: 192.168.1.1)',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer A7'],
  ),
  HardwareSpec(
    manufacturer: 'GL.iNet',
    model: 'GL-MT300N-V2 (Mango)',
    wifiGeneration: 'WiFi 4',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s',
    ports: '1× LAN 100 Mb/s, 1× WAN 100 Mb/s, USB',
    poe: 'brak (zasilanie USB-C/micro USB zależnie od wersji)',
    defaultPanel: '192.168.8.1 (OpenWrt/LuCI: 192.168.1.1)',
    manufacturerUrl: 'https://www.gl-inet.com/',
    aliases: ['GL-MT300N-V2', 'MT300N-V2', 'Mango'],
  ),
  HardwareSpec(
    manufacturer: 'GL.iNet',
    model: 'GL-AR750S (Slate)',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 433 Mb/s (AC750)',
    ports: '2× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB, microSD',
    poe: 'brak (zasilanie USB-C)',
    defaultPanel: '192.168.8.1 (OpenWrt/LuCI: 192.168.1.1)',
    manufacturerUrl: 'https://www.gl-inet.com/',
    aliases: ['GL-AR750S', 'AR750S', 'Slate'],
  ),
  HardwareSpec(
    manufacturer: 'Linksys',
    model: 'WRT3200ACM',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 2600 Mb/s (AC3200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.0, eSATA',
    poe: 'brak',
    defaultPanel: '192.168.1.1 (OpenWrt: 192.168.1.1)',
    manufacturerUrl: 'https://www.linksys.com/pl/',
    aliases: ['WRT3200ACM', 'WRT3200'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'Nighthawk R7800',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 800 Mb/s + 5 GHz do 1733 Mb/s (AC2600)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, 2× USB 3.0, eSATA',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net (OpenWrt: 192.168.1.1)',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['R7800', 'Nighthawk R7800'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC68U',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 1300 Mb/s (AC1900)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.0, USB 2.0',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC68U', 'AC68U'],
  ),
  // Oprogramowanie, nie model: OpenWrt zastępuje firmware producenta,
  // więc panel LuCI sam z siebie nie podaje modelu sprzętu.
  HardwareSpec(
    manufacturer: 'OpenWrt',
    model: 'OpenWrt (LuCI)',
    wifiGeneration: 'zależna od sprzętu',
    bandsAndSpeeds: 'zależne od sprzętu, na którym działa OpenWrt',
    ports: 'zależne od sprzętu',
    poe: 'brak danych',
    defaultPanel: '192.168.1.1, panel LuCI /cgi-bin/luci',
    manufacturerUrl: 'https://openwrt.org/',
    aliases: ['OpenWrt', 'LuCI'],
    isFirmware: true,
  ),
];

String _normalize(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Składanie znaków mylonych przez OCR: O→0, I/l→1, S→5, Z→2, B→8.
/// Stosowane po obu stronach porównania (tekst i nazwa modelu), więc
/// „Archer AX55” odczytane jako „Archer AXSS” nadal się dopasuje,
/// a zwykłe nazwy bez tych znaków nie zmieniają znaczenia.
String _foldOcr(String normalized) => normalized
    .replaceAll('o', '0')
    .replaceAll('i', '1')
    .replaceAll('l', '1')
    .replaceAll('s', '5')
    .replaceAll('z', '2')
    .replaceAll('b', '8');

String _normalizeOcr(String s) => _foldOcr(_normalize(s));

/// Warianty nazwy modelu do dopasowania: bez nawiasów, bez prefiksu
/// producenta i bez sufiksu wersji sprzętowej (v2, Ver. 5, rev B).
List<String> _modelVariants(HardwareSpec spec) {
  final bareModel = spec.model.replaceAll(RegExp(r'\([^)]*\)'), '').trim();
  final noVersion = bareModel
      .replaceAll(
        RegExp(
          r'\b(v|ver\.?|rev\.?|version)\s*[0-9a-z]+$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  return {
    spec.model,
    bareModel,
    noVersion,
    spec.displayName,
    '${spec.manufacturer} $bareModel',
    '${spec.manufacturer} $noVersion',
    ...spec.aliases,
  }.where((v) => v.trim().isNotEmpty).toList();
}

/// Dopasowanie modelu z tekstu (UPnP, tytuł panelu, hostname) do bazy.
/// Zwraca wpis tylko przy wyraźnym dopasowaniu nazwy modelu/aliasu.
HardwareSpec? matchHardware(String? text) {
  if (text == null || text.trim().isEmpty) return null;
  final haystack = _normalizeOcr(text);
  final tokens = text
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((t) => t.isNotEmpty)
      .map(_foldOcr)
      .toSet();
  HardwareSpec? best;
  var bestLength = 0;
  for (final spec in activeHardwareDb) {
    if (spec.isFirmware) continue;
    // Warianty zapisu z OpenWrt board_name/modelu: bez nawiasów
    // (np. „GL-AR750S (Slate)” -> „gl-ar750s”), z przecinkami/podkreśleniami
    // producenta (np. „tplink,archer-c7-v5”) i sufiksami wersji sprzętowej.
    // Porównanie po złożeniu znaków mylonych przez OCR (0/O, 1/I/l, 5/S).
    for (final candidate in _modelVariants(spec)) {
      final needle = _normalizeOcr(candidate);
      // Krótkie kody węzłów Deco z UPnP (M4R, E4R, S4R) mają tylko
      // 3 znaki: dopasowujemy je wyłącznie jako osobny token tekstu,
      // żeby „M4R 1.0” trafiło w Deco M4, a przypadkowy ciąg znaków nie.
      final matched = needle.length >= 4
          ? haystack.contains(needle)
          : needle.length == 3 && tokens.contains(needle);
      if (matched && needle.length > bestLength) {
        best = spec;
        bestLength = needle.length;
      }
    }
  }
  return best;
}

/// Rozpoznanie producenta z tekstu, gdy modelu nie ma w bazie.
String? matchManufacturer(String? text) {
  if (text == null) return null;
  final t = text.toLowerCase();
  const brands = {
    'tp-link': 'TP-Link',
    'tplink': 'TP-Link',
    'deco': 'TP-Link Deco',
    'asus': 'ASUS',
    'fritz': 'FRITZ! (AVM)',
    'avm': 'FRITZ! (AVM)',
    'netgear': 'Netgear',
    'orbi': 'Netgear Orbi',
    'xiaomi': 'Xiaomi',
    'miwifi': 'Xiaomi',
    'huawei': 'Huawei',
    'mercusys': 'Mercusys',
    'tenda': 'Tenda',
    'ubiquiti': 'Ubiquiti UniFi',
    'unifi': 'Ubiquiti UniFi',
    'mikrotik': 'MikroTik',
    'routeros': 'MikroTik',
    'd-link': 'D-Link',
    'linksys': 'Linksys',
    'gl-inet': 'GL.iNet',
    'glinet': 'GL.iNet',
    'funbox': 'Orange FunBox',
    'zyxel': 'Zyxel',
    'cudy': 'Cudy',
    'keenetic': 'Keenetic',
    'synology': 'Synology',
    'sophos': 'Sophos',
    'sfos': 'Sophos',
    'opnsense': 'OPNsense',
    'pfsense': 'Netgate pfSense',
    'rosssh': 'MikroTik',
    'archer': 'TP-Link',
    'tplinkwifi': 'TP-Link',
    'asuswrt': 'ASUS',
    'routerlogin': 'Netgear',
    'fritzbox': 'FRITZ! (AVM)',
    'tendawifi': 'Tenda',
    'mwlogin': 'Mercusys',
  };
  for (final entry in brands.entries) {
    if (t.contains(entry.key)) return entry.value;
  }
  return null;
}

/// System mesh zarządzany wyłącznie aplikacją producenta, bez panelu WWW
/// do logowania (np. TP-Link Deco). Dla takich systemów wiersz
/// „Oprogramowanie” nie pokazuje gołego „nie wykryto”, tylko wyjaśnia,
/// że logowanie i konfiguracja odbywają się w aplikacji producenta
/// na koncie właściciela. MonterSieci nie loguje się do tego konta.
class AppManagedSystem {
  const AppManagedSystem({required this.systemName, required this.appName});

  /// Nazwa systemu, np. „Deco”.
  final String systemName;

  /// Nazwa aplikacji producenta, np. „TP-Link Deco”.
  final String appName;

  String get value => 'zarządzane aplikacją $systemName';

  String get explanation =>
      '$systemName nie ma panelu WWW. Logowanie i konfiguracja '
      'odbywają się w aplikacji $appName na koncie właściciela. '
      'Model wykryto z sieci (UPnP), specyfikacja z bazy offline. '
      'Aplikacja MonterSieci nie loguje się do konta $systemName klienta.';
}

/// Rozpoznaje systemy mesh faktycznie zarządzane tylko aplikacją
/// producenta. Systemy z panelem WWW (ASUS AiMesh, Netgear Orbi)
/// celowo tu nie trafiają — dla nich logowanie do panelu zostaje.
AppManagedSystem? appManagedSystem({
  HardwareSpec? spec,
  String? manufacturer,
  String? model,
}) {
  final text =
      '${spec?.displayName ?? ''} ${manufacturer ?? ''} '
      '${model ?? ''}';
  final lower = text.toLowerCase();
  final tokens = lower
      .split(RegExp(r'[^a-z0-9]+'))
      .where((t) => t.isNotEmpty)
      .toSet();
  const decoNodeCodes = {'m4r', 'm5r', 'e4r', 's4r'};
  if (tokens.contains('deco') ||
      tokens.intersection(decoNodeCodes).isNotEmpty) {
    return const AppManagedSystem(systemName: 'Deco', appName: 'TP-Link Deco');
  }
  if (lower.contains('nest wifi') || lower.contains('google wifi')) {
    return const AppManagedSystem(
      systemName: 'Google Nest Wifi',
      appName: 'Google Home',
    );
  }
  if (tokens.contains('eero')) {
    return const AppManagedSystem(systemName: 'eero', appName: 'Amazon eero');
  }
  if (lower.contains('mercusys') && tokens.contains('halo')) {
    return const AppManagedSystem(
      systemName: 'Mercusys Halo',
      appName: 'Mercusys',
    );
  }
  return null;
}

/// Wyszukiwarka modeli w bazie (poprawka ręczna montera).
List<HardwareSpec> searchHardware(String query) {
  final q = _normalize(query);
  final models = activeHardwareDb.where((s) => !s.isFirmware).toList();
  if (q.isEmpty) return models;
  return models
      .where(
        (s) =>
            _normalize(s.displayName).contains(q) ||
            s.aliases.any((a) => _normalize(a).contains(q)),
      )
      .toList();
}

/// Kandydat modelu z tekstu OCR tabliczki znamionowej.
class OcrCandidate {
  const OcrCandidate(this.spec, this.confidence, this.basis);
  final HardwareSpec spec;

  /// wysoka / średnia
  final String confidence;
  final String basis;
}

int _levenshtein(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = [i];
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur.add(
        [
          prev[j] + 1,
          cur[j - 1] + 1,
          prev[j - 1] + cost,
        ].reduce((x, y) => x < y ? x : y),
      );
    }
    prev = cur;
  }
  return prev[b.length];
}

/// Dopasowuje tekst OCR tabliczki do bazy modeli. Najpierw dokładne
/// dopasowanie nazwy/aliasu w znormalizowanym tekście, potem fuzzy:
/// tokeny modelu podobne do słów z tabliczki (błędy OCR, np. 0/O, 1/I).
/// Bez dopasowania zwraca pustą listę; modelu nie zgadujemy.
List<OcrCandidate> ocrCandidates(String text) {
  final haystack = _normalizeOcr(text);
  if (haystack.isEmpty) return const [];
  final words = text
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.length >= 2)
      .map(_foldOcr)
      .toList();
  final scored = <(int, OcrCandidate)>[];
  for (final spec in activeHardwareDb) {
    if (spec.isFirmware) continue;
    var best = 0;
    var basis = '';
    for (final candidate in _modelVariants(spec)) {
      final needle = _normalizeOcr(candidate);
      if (needle.length >= 4 && haystack.contains(needle)) {
        final score = 100 + needle.length;
        if (score > best) {
          best = score;
          basis = 'nazwa modelu odczytana z tabliczki';
        }
      }
    }
    if (best == 0) {
      // Fuzzy: znaczące tokeny modelu (po złożeniu 0/O, 1/I/l, 5/S)
      // muszą mieć bliskie słowo w tekście tabliczki. Token z cyfrą
      // (np. ax55, c7) jest rozstrzygający; same słowa typu „archer”
      // bez tokenu z cyfrą nie wystarczą, żeby nie zgadywać modelu.
      final tokens = spec.model
          .toLowerCase()
          .replaceAll(RegExp(r'\([^)]*\)'), '')
          .split(RegExp(r'[^a-z0-9]+'))
          .where((t) => t.length >= 2)
          .map(_foldOcr)
          .toList();
      bool tokenMatches(String t) => words.any(
        (w) =>
            w == t ||
            (t.length >= 3 && _levenshtein(w, t) <= 1) ||
            (t.length >= 5 && _levenshtein(w, t) <= 2),
      );
      final digitTokens = tokens
          .where((t) => RegExp(r'[0-9]').hasMatch(t))
          .toList();
      final matched = tokens.where(tokenMatches).length;
      if (tokens.isNotEmpty &&
          digitTokens.isNotEmpty &&
          digitTokens.every(tokenMatches) &&
          matched >= (tokens.length / 2).ceil()) {
        best = 50 + tokens.join().length;
        basis = 'model podobny do tekstu z tabliczki (możliwe błędy OCR)';
      }
    }
    if (best > 0) {
      scored.add((
        best,
        OcrCandidate(spec, best >= 100 ? 'wysoka' : 'średnia', basis),
      ));
    }
  }
  scored.sort((a, b) => b.$1.compareTo(a.$1));
  return scored.take(5).map((e) => e.$2).toList();
}

/// Model wyciągnięty z tekstu tabliczki/panelu, także spoza bazy offline.
/// Monter zatwierdza go jednym dotknięciem; dopiero wtedy zapisujemy.
class ExtractedModel {
  const ExtractedModel({
    this.manufacturer,
    required this.model,
    required this.basis,
  });
  final String? manufacturer;
  final String model;
  final String basis;
  String get displayName =>
      manufacturer == null ? model : '$manufacturer $model';
}

const _brandNames = <String, String>{
  'tp-link': 'TP-Link',
  'tplink': 'TP-Link',
  'asus': 'ASUS',
  'netgear': 'Netgear',
  'xiaomi': 'Xiaomi',
  'redmi': 'Xiaomi',
  'huawei': 'Huawei',
  'mercusys': 'Mercusys',
  'tenda': 'Tenda',
  'd-link': 'D-Link',
  'dlink': 'D-Link',
  'linksys': 'Linksys',
  'mikrotik': 'MikroTik',
  'ubiquiti': 'Ubiquiti',
  'unifi': 'Ubiquiti UniFi',
  'avm': 'FRITZ! (AVM)',
  'fritz!box': 'FRITZ! (AVM)',
  'fritzbox': 'FRITZ! (AVM)',
  'gl.inet': 'GL.iNet',
  'gl-inet': 'GL.iNet',
  'zyxel': 'Zyxel',
  'cudy': 'Cudy',
  'keenetic': 'Keenetic',
  'synology': 'Synology',
  'orange': 'Orange',
  'zte': 'ZTE',
  'nokia': 'Nokia',
  'technicolor': 'Technicolor',
  'sagemcom': 'Sagemcom',
  'sercomm': 'Sercomm',
  'arcadyan': 'Arcadyan',
  'compal': 'Compal',
  'arris': 'Arris',
  'cisco': 'Cisco',
  'edimax': 'Edimax',
  'totolink': 'TOTOLINK',
  'netis': 'Netis',
  'alfa': 'Alfa Network',
};

String? _brandIn(String text) {
  final t = text.toLowerCase();
  for (final entry in _brandNames.entries) {
    if (t.contains(entry.key)) return entry.value;
  }
  return matchManufacturer(text);
}

bool _looksLikeModelToken(String token) {
  final t = token.trim();
  if (t.length < 3 || t.length > 24) return false;
  if (!RegExp(r'[0-9]').hasMatch(t)) return false;
  if (!RegExp(r'[A-Za-z]').hasMatch(t)) return false;
  // Odrzuć MAC, IP, daty, napięcia i numery seryjne (długie ciągi cyfr).
  if (RegExp(r'^([0-9a-f]{2}[:-]){2,}').hasMatch(t.toLowerCase())) {
    return false;
  }
  if (RegExp(r'^\d+\.\d+').hasMatch(t)) return false;
  if (RegExp(r'\d{7,}').hasMatch(t)) return false;
  const reject = {
    '80211',
    '8023',
    'ipv4',
    'ipv6',
    'wpa2',
    'wpa3',
    '2.4ghz',
    '5ghz',
  };
  return !reject.contains(t.toLowerCase());
}

/// Wyciąga nazwę modelu z dłuższego tekstu (tabliczka OCR, tytuł panelu,
/// strona statusu), także gdy modelu nie ma w bazie offline. Kolejność:
/// etykieta „Model: …”, potem marka + token z cyfrą, potem sam token
/// wyglądający jak model przy etykiecie routera. Bez pewnej wskazówki
/// zwraca null — modelu nie zgadujemy.
ExtractedModel? extractModelFromText(String? text) {
  if (text == null || text.trim().isEmpty) return null;
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();

  // 1) Etykieta modelu: „Model: Archer AX55”, „Model No. RT-AX58U”,
  //    „Nazwa modelu: …”, „Product Name: …”, „Typ: …”.
  final label = RegExp(
    r'(?:model(?:\s*(?:no\.?|number|name|urządzenia))?|nazwa modelu|'
    r'product(?:\s*name)?|device model|typ urządzenia|typ)\s*[:\-]?\s+'
    r'([A-Za-z0-9][A-Za-z0-9 .\-/]{2,40})',
    caseSensitive: false,
  ).firstMatch(clean);
  if (label != null) {
    var value = label.group(1)!.trim();
    // Utnij na kolejnej etykiecie tabliczki.
    value = value
        .split(
          RegExp(
            r'\b(?:s/n|serial|mac|imei|fcc|input|output|power|zasilanie|'
            r'hardware|firmware|version|wersja|ver\.|rev\.|pin|ssid|'
            r'password|hasło|default|made in)\b',
            caseSensitive: false,
          ),
        )
        .first
        .trim()
        .replaceAll(RegExp(r'[\s\-/]+$'), '');
    final tokens = value.split(RegExp(r'\s+'));
    // Zostaw sensowny początek: marka/słowa + token z cyfrą (+ wersja).
    final kept = <String>[];
    for (final token in tokens) {
      kept.add(token);
      if (_looksLikeModelToken(token)) {
        // Doklej wersję sprzętową, jeśli następuje (v5, Ver 2.0).
        final idx = tokens.indexOf(token);
        if (idx + 1 < tokens.length &&
            RegExp(
              r'^(v|ver\.?|rev\.?)\s*[0-9a-z.]*$',
              caseSensitive: false,
            ).hasMatch(tokens[idx + 1])) {
          kept.add(tokens[idx + 1]);
        }
        break;
      }
      if (kept.length >= 4) break;
    }
    final modelText = kept.join(' ').trim();
    if (modelText.isNotEmpty && kept.any(_looksLikeModelToken)) {
      final brand = _brandIn(clean) ?? _brandIn(modelText);
      // Usuń markę z początku modelu, gdy znamy producenta osobno.
      var model = modelText;
      if (brand != null) {
        for (final key in _brandNames.keys) {
          if (model.toLowerCase().startsWith(key)) {
            model = model.substring(key.length).trim();
            break;
          }
        }
      }
      if (model.isNotEmpty) {
        return ExtractedModel(
          manufacturer: brand,
          model: model,
          basis: 'model odczytany z etykiety „Model” w tekście',
        );
      }
    }
  }

  // 2) Marka + token modelu, np. „TP-Link Archer AX55”, „ASUS RT-AX58U”,
  //    „Huawei AX3”, „FRITZ!Box 7590 AX”.
  final brandPattern = RegExp(
    r'(tp-link|tplink|asus|netgear|xiaomi|redmi|huawei|mercusys|tenda|'
    r'd-link|dlink|linksys|mikrotik|ubiquiti|unifi|avm|fritz!?box|'
    r'gl[.\-]inet|zyxel|cudy|keenetic|synology|zte|nokia|technicolor|'
    r'sagemcom|sercomm|arcadyan|compal|arris|cisco|edimax|totolink|netis)'
    r'[\s\-]*([A-Za-z][A-Za-z0-9\-]{1,20}(?:\s+[A-Za-z0-9][A-Za-z0-9\-]{1,16}){0,2})',
    caseSensitive: false,
  );
  for (final m in brandPattern.allMatches(clean)) {
    final brand = _brandNames[m.group(1)!.toLowerCase()];
    final rest = m.group(2)!.trim();
    final tokens = rest.split(RegExp(r'\s+'));
    final kept = <String>[];
    for (final token in tokens) {
      if (!_looksLikeModelToken(token) &&
          !RegExp(r'^[A-Za-z]{2,}$').hasMatch(token)) {
        break;
      }
      kept.add(token);
      if (_looksLikeModelToken(token)) break;
    }
    if (kept.any(_looksLikeModelToken)) {
      return ExtractedModel(
        manufacturer: brand,
        model: kept.join(' '),
        basis: 'marka i model odczytane z tekstu',
      );
    }
  }

  // 3) Znane serie bez marki w tekście: Archer/Deco/Orbi/Nighthawk/hAP…
  final series = RegExp(
    r'\b(Archer|Deco|Orbi|Nighthawk|ZenWiFi|hAP|FRITZ!Box|FunBox|'
    r'Speedport|Livebox)\s+([A-Za-z0-9][A-Za-z0-9\-]{1,16}'
    r'(?:\s+(?:Pro|Plus|Gigabit))?)',
    caseSensitive: false,
  ).firstMatch(clean);
  if (series != null && _looksLikeModelToken(series.group(2)!)) {
    return ExtractedModel(
      manufacturer: _brandIn(clean),
      model: '${series.group(1)} ${series.group(2)}'.trim(),
      basis: 'seria i model odczytane z tekstu',
    );
  }
  return null;
}
