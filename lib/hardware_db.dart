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
    this.dimensions,
    this.antennas,
    this.weight,
    this.operatingTemperature,
    this.pdfUrl,
    this.firmware,
    this.userAdded = false,
    this.addedAt,
    this.sourceNote,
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
  final String? dimensions;
  final String? antennas;
  final String? weight;
  final String? operatingTemperature;

  /// Link do PDF producenta (datasheet/instrukcja), jeśli specyfikacja
  /// była uzupełniana z PDF. Tylko oficjalna domena producenta.
  final String? pdfUrl;

  /// Oprogramowanie/firmware podane przez producenta (wpisy montera
  /// z specyfikacji online); dla bazy wbudowanej zwykle brak.
  final String? firmware;

  /// true = wpis dodany przez montera z specyfikacji online producenta.
  /// Przechowywany lokalnie, aktualizacja bazy go nie kasuje.
  final bool userAdded;
  final String? addedAt;
  final String? sourceNote;
  final String defaultPanel;
  final String manufacturerUrl;
  final List<String> aliases;

  /// true = wpis opisuje oprogramowanie (np. OpenWrt), nie model sprzętu.
  /// Taki wpis nigdy nie jest dopasowywany jako model routera.
  final bool isFirmware;

  String get displayName => '$manufacturer $model';

  /// Porty LAN: ilość i prędkość, np. „4 × 1 Gb/s”. Wyliczane z pola
  /// ports, żeby baza offline, pobrana i lokalna miały ten sam format.
  String get lanPorts => splitPorts(ports).lan;

  /// Porty WAN: ilość i prędkość, np. „1 × 2,5 Gb/s”.
  String get wanPorts => splitPorts(ports).wan;

  Map<String, Object?> toJson() => {
    'manufacturer': manufacturer,
    'model': model,
    'wifiGeneration': wifiGeneration,
    'bandsAndSpeeds': bandsAndSpeeds,
    'ports': ports,
    'lanPorts': lanPorts,
    'wanPorts': wanPorts,
    if (poe != null) 'poe': poe,
    if (power != null) 'power': power,
    if (dimensions != null) 'dimensions': dimensions,
    if (antennas != null) 'antennas': antennas,
    if (weight != null) 'weight': weight,
    if (operatingTemperature != null)
      'operatingTemperature': operatingTemperature,
    if (pdfUrl != null) 'pdfUrl': pdfUrl,
    if (firmware != null) 'firmware': firmware,
    if (userAdded) 'userAdded': true,
    if (addedAt != null) 'addedAt': addedAt,
    if (sourceNote != null) 'sourceNote': sourceNote,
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
    final dimensions = json['dimensions'];
    final antennas = json['antennas'];
    final weight = json['weight'];
    final operatingTemperature = json['operatingTemperature'];
    final pdfUrl = json['pdfUrl'];
    final firmware = json['firmware'];
    final addedAt = json['addedAt'];
    final sourceNote = json['sourceNote'];
    if ([
      poe,
      power,
      dimensions,
      antennas,
      weight,
      operatingTemperature,
      pdfUrl,
      firmware,
      addedAt,
      sourceNote,
    ].any((v) => v != null && v is! String)) {
      throw const FormatException('Nieprawidłowe pola opcjonalne sprzętu');
    }
    return HardwareSpec(
      manufacturer: req('manufacturer'),
      model: req('model'),
      wifiGeneration: req('wifiGeneration'),
      bandsAndSpeeds: req('bandsAndSpeeds'),
      ports: req('ports'),
      poe: poe as String?,
      power: power as String?,
      dimensions: dimensions as String?,
      antennas: antennas as String?,
      weight: weight as String?,
      operatingTemperature: operatingTemperature as String?,
      pdfUrl: pdfUrl as String?,
      firmware: firmware as String?,
      userAdded: json['userAdded'] == true,
      addedAt: addedAt as String?,
      sourceNote: sourceNote as String?,
      defaultPanel: req('defaultPanel'),
      manufacturerUrl: req('manufacturerUrl'),
      aliases: aliasesRaw.cast<String>(),
      isFirmware: json['isFirmware'] == true,
    );
  }
}

/// Rozdziela opis portów na LAN i WAN z ilością i prędkością.
/// Przykłady: „4× LAN 1 Gb/s, 1× WAN 2,5 Gb/s” -> LAN „4 × 1 Gb/s”,
/// WAN „1 × 2,5 Gb/s”; „2× 1 Gb/s (WAN/LAN) na węzeł” -> obie strony
/// „2 × 1 Gb/s na węzeł (WAN/LAN automatycznie)”. Prędkości zapisane
/// jako Gigabit/10/100/1000/2.5G są normalizowane. Brak danych nie jest
/// zgadywany: strona bez informacji dostaje „nie podano”.
({String lan, String wan}) splitPorts(String raw) {
  final text = raw.trim();
  if (text.isEmpty || text == 'brak danych') {
    return (lan: 'nie podano', wan: 'nie podano');
  }
  String speedOf(String seg) {
    final l = seg.toLowerCase();
    final m = RegExp(r'(\d+(?:[.,]\d+)?)\s*(gb/s|gbps|gbe|g\b|mb/s|mbps)')
        .firstMatch(l);
    if (m != null) {
      final n = m.group(1)!.replaceAll('.', ',');
      final unit = m.group(2)!;
      if (unit.startsWith('g')) return '$n Gb/s';
      return '${n.replaceAll(',0', '')} Mb/s';
    }
    if (l.contains('10/100/1000') || l.contains('gigabit')) return '1 Gb/s';
    if (l.contains('10/100')) return '100 Mb/s';
    if (RegExp(r'\b10g\b').hasMatch(l)) return '10 Gb/s';
    if (RegExp(r'\b2[.,]5g\b').hasMatch(l)) return '2,5 Gb/s';
    return '';
  }

  int? countOf(String seg) {
    final l = seg.toLowerCase();
    var m = RegExp(r'(\d+)\s*[×x](?=[\s\d])').firstMatch(l);
    m ??= RegExp(r'(\d+)\s*(?:gigabit\s*)?(?:lan|wan|ethernet|port)')
        .firstMatch(l);
    m ??= RegExp(r'(?:lan|wan|ethernet|port\w*)\s*[:\-]?\s*(\d+)')
        .firstMatch(l);
    if (m != null) return int.tryParse(m.group(1)!);
    const words = {
      'one': 1,
      'two': 2,
      'three': 3,
      'four': 4,
      'five': 5,
      'eight': 8,
      'jeden': 1,
      'dwa': 2,
      'trzy': 3,
      'cztery': 4,
    };
    for (final e in words.entries) {
      if (RegExp('\\b${e.key}\\b').hasMatch(l)) return e.value;
    }
    return null;
  }

  final perNode = RegExp(
    r'na węzeł|per node|each node',
    caseSensitive: false,
  ).hasMatch(text);
  final lan = <String>[];
  final wan = <String>[];
  final generic = <String>[];
  // Przecinek dziesiętny (2,5 Gb/s) nie dzieli segmentów.
  final normalized = text.replaceAllMapped(
    RegExp(r'(\d),(\d)'),
    (m) => '${m.group(1)}.${m.group(2)}',
  );
  for (final part in normalized.split(RegExp(r'[,;]'))) {
    final seg = part.trim();
    if (seg.isEmpty) continue;
    final l = seg.toLowerCase();
    if (l.contains('usb') ||
        l.contains('dsl') ||
        l.contains('sfp') && !l.contains('lan') && !l.contains('wan')) {
      continue;
    }
    final count = countOf(seg);
    final speed = speedOf(seg);
    if (count == null && speed.isEmpty) continue;
    final value = [
      if (count != null) '$count ×',
      if (speed.isNotEmpty) speed else 'prędkość nie podana',
      if (perNode) 'na węzeł',
    ].join(' ');
    final isLan = l.contains('lan');
    final isWan = l.contains('wan');
    if (isLan && isWan) {
      final both = '$value (WAN/LAN automatycznie)';
      lan.add(both);
      wan.add(both);
    } else if (isLan) {
      lan.add(value);
    } else if (isWan) {
      wan.add(value);
    } else {
      generic.add(value);
    }
  }
  if (lan.isEmpty && generic.isNotEmpty) lan.addAll(generic);
  String join(List<String> v) =>
      v.isEmpty ? 'nie podano' : v.toSet().join(', ');
  return (lan: join(lan), wan: join(wan));
}

const hardwareDbDate = '2027-01-01';
const hardwareDbVersion = 20270102;

/// Aktywna baza: wbudowana albo nowsza pobrana z internetu, połączona
/// z lokalną bazą użytkownika (modele dodane przez montera ze strony
/// producenta). Wpis użytkownika zastępuje wpis o tym samym dokładnym
/// producencie i modelu. Rozpoznawanie korzysta z aktywnej bazy.
List<HardwareSpec> _baseHardwareDb = hardwareDb;
List<HardwareSpec> userHardwareDb = [];

String _hardwareKey(HardwareSpec s) => '${s.manufacturer}|${s.model}'
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9|]'), '');

List<HardwareSpec> get activeHardwareDb {
  if (userHardwareDb.isEmpty) return _baseHardwareDb;
  final userKeys = userHardwareDb.map(_hardwareKey).toSet();
  return [
    ..._baseHardwareDb.where((s) => !userKeys.contains(_hardwareKey(s))),
    ...userHardwareDb,
  ];
}

set activeHardwareDb(List<HardwareSpec> models) => _baseHardwareDb = models;

/// Włącza lokalne wpisy użytkownika (zapisane na telefonie).
void setUserHardwareDb(List<HardwareSpec> models) {
  final byKey = <String, HardwareSpec>{};
  for (final m in models) {
    if (!m.isFirmware) byKey[_hardwareKey(m)] = m;
  }
  userHardwareDb = byKey.values.toList();
}

/// Dodaje/aktualizuje wpis użytkownika; duplikat dokładnego modelu
/// jest aktualizowany, nie dublowany.
void upsertUserHardwareSpec(HardwareSpec spec) {
  final key = _hardwareKey(spec);
  userHardwareDb = [
    ...userHardwareDb.where((s) => _hardwareKey(s) != key),
    spec,
  ];
}

bool removeUserHardwareSpec(String manufacturer, String model) {
  final key = _hardwareKey(
    HardwareSpec(
      manufacturer: manufacturer,
      model: model,
      wifiGeneration: '',
      bandsAndSpeeds: '',
      ports: '',
      defaultPanel: '',
      manufacturerUrl: '',
    ),
  );
  final before = userHardwareDb.length;
  userHardwareDb = userHardwareDb.where((s) => _hardwareKey(s) != key).toList();
  return userHardwareDb.length != before;
}

bool isUserHardwareSpec(String manufacturer, String model) =>
    userHardwareDb.any(
      (s) =>
          _hardwareKey(s) ==
          _hardwareKey(
            HardwareSpec(
              manufacturer: manufacturer,
              model: model,
              wifiGeneration: '',
              bandsAndSpeeds: '',
              ports: '',
              defaultPanel: '',
              manufacturerUrl: '',
            ),
          ),
    );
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
  _baseHardwareDb = bundle.models;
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
    model: 'ZenWiFi Pro XT12',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 1148 Mb/s + 5 GHz do 4804 Mb/s + 5 GHz do 4804 Mb/s (AX11000), AiMesh',
    ports: '1× WAN 2,5 Gb/s, 1× LAN 2,5 Gb/s, 2× LAN 1 Gb/s na węzeł',
    poe: 'brak',
    power: 'AC 110–240 V (50–60 Hz), DC 19 V / 2,37 A albo 19,5 V / 2,31 A',
    dimensions: '115 × 115 × 241 mm',
    antennas: '10 wewnętrznych',
    weight: '1500 g',
    defaultPanel: '192.168.50.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/networking-iot-servers/whole-home-mesh-systems/asus-zenwifi/asus-zenwifi-pro-xt12/techspec/',
    aliases: ['ZenWiFi Pro XT12', 'XT12', 'ASUS ZenWiFi Pro XT12'],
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
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), punkt dostępowy',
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
  // Rozbudowa bazy 2026-12-31: popularne modele wszystkich
  // głównych marek, w tym Cisco i producenci firmowi.
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer AX10',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 1201 Mb/s (AX1500)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer AX10'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer AX20',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer AX20'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer AX23',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer AX23'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer AX50',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer AX50'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer AX72',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer AX72'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer AX73',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer AX73'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer AX90',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s + 5 GHz do 4804 Mb/s (AX6600)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer AX90'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer C80',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 867 Mb/s (AC1900)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer C80'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer C86',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer C86'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer A6',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer A6'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer AX12',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 1201 Mb/s (AX1500)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer AX12'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer AX53',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer AX53'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Archer AXE75',
    wifiGeneration: 'WiFi 6E',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s + 6 GHz do 2402 Mb/s (AXE5400)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Archer AXE75'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Deco X20',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800), mesh',
    ports: '2× 1 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Deco X20', 'X20R'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Deco X60',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), mesh',
    ports: '2× 1 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Deco X60', 'X60R'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Deco X90',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s + 5 GHz do 4804 Mb/s (AX6600), mesh',
    ports: '1× 2,5 Gb/s, 1× 1 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Deco X90', 'X90R'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Deco XE75',
    wifiGeneration: 'WiFi 6E',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s + 6 GHz do 2402 Mb/s (AXE5400), mesh',
    ports: '3× 1 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Deco XE75', 'XE75R'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'Deco BE65',
    wifiGeneration: 'WiFi 7',
    bandsAndSpeeds: '2,4 GHz do 688 Mb/s + 5 GHz do 4320 Mb/s + 6 GHz do 5760 Mb/s (BE11000), mesh',
    ports: '4× 2,5 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['Deco BE65', 'BE65R'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'RE305',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '1× LAN 100 Mb/s, wzmacniacz',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['RE305'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'RE450',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750)',
    ports: '1× LAN 1 Gb/s, wzmacniacz',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['RE450'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'RE650',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 800 Mb/s + 5 GHz do 1733 Mb/s (AC2600)',
    ports: '1× LAN 1 Gb/s, wzmacniacz',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['RE650'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'TL-WR841N',
    wifiGeneration: 'WiFi 4',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s',
    ports: '4× LAN 100 Mb/s, 1× WAN 100 Mb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['TL-WR841N', 'WR841N'],
  ),
  HardwareSpec(
    manufacturer: 'TP-Link',
    model: 'TL-MR6400',
    wifiGeneration: 'WiFi 4',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s, LTE',
    ports: '3× LAN 100 Mb/s, 1× LAN/WAN 100 Mb/s, SIM',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tplinkwifi.net',
    manufacturerUrl: 'https://www.tp-link.com/pl/',
    aliases: ['TL-MR6400', 'MR6400'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC1200G+',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 2.0',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC1200G+', 'AC1200G+'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AC1300G+',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 400 Mb/s + 5 GHz do 867 Mb/s (AC1300)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AC1300G+', 'AC1300G+'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX1800U',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX1800U', 'AX1800U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX3000',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, USB 3.1',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX3000'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX5400',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX5400'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'TUF-AX4200',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 3603 Mb/s (AX4200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['TUF-AX4200', 'TUF-AX4200'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-AX59U',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-AX59U', 'AX59U'],
  ),
  HardwareSpec(
    manufacturer: 'ASUS',
    model: 'RT-BE92U',
    wifiGeneration: 'WiFi 7',
    bandsAndSpeeds: '2,4 GHz do 1032 Mb/s + 5 GHz do 2882 Mb/s + 6 GHz do 5764 Mb/s (BE9700)',
    ports: '1× 10 Gb/s, 1× 2,5 Gb/s, 3× LAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo router.asus.com',
    manufacturerUrl: 'https://www.asus.com/pl/',
    aliases: ['RT-BE92U', 'BE92U'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'R6120',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['R6120', 'R6120'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'R6700',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['R6700', 'R6700'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'R7000',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 1300 Mb/s (AC1900)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['R7000', 'R7000'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'Nighthawk RAX10',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['Nighthawk RAX10', 'RAX10'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'Nighthawk RAX20',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['Nighthawk RAX20', 'RAX20'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'Nighthawk RAX40',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['Nighthawk RAX40', 'RAX40'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'Nighthawk RAX80',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 1200 Mb/s + 5 GHz do 4800 Mb/s (AX6000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['Nighthawk RAX80', 'RAX80'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'Orbi RBK353',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800), mesh',
    ports: 'router: 1× WAN 1 Gb/s, 1× LAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['Orbi RBK353', 'RBK353', 'RBR350', 'RBS350'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'Orbi RBK753',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 600 + 5 GHz do 1200 + 5 GHz do 2400 Mb/s (AX4200), mesh',
    ports: 'router: 3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['Orbi RBK753', 'RBK753', 'RBR750', 'RBS750'],
  ),
  HardwareSpec(
    manufacturer: 'Netgear',
    model: 'Orbi RBK852',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 1200 + 5 GHz do 2400 + 5 GHz do 2400 Mb/s (AX6000), mesh',
    ports: 'router: 1× WAN 2,5 Gb/s, 3× LAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo routerlogin.net',
    manufacturerUrl: 'https://www.netgear.com/pl/',
    aliases: ['Orbi RBK852', 'RBK852', 'RBR850', 'RBS850'],
  ),
  HardwareSpec(
    manufacturer: 'D-Link',
    model: 'DIR-615',
    wifiGeneration: 'WiFi 4',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s',
    ports: '4× LAN 100 Mb/s, 1× WAN 100 Mb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1',
    manufacturerUrl: 'https://www.dlink.com/pl/pl',
    aliases: ['DIR-615'],
  ),
  HardwareSpec(
    manufacturer: 'D-Link',
    model: 'DIR-842',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1',
    manufacturerUrl: 'https://www.dlink.com/pl/pl',
    aliases: ['DIR-842'],
  ),
  HardwareSpec(
    manufacturer: 'D-Link',
    model: 'DIR-878',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 1300 Mb/s (AC1900)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1',
    manufacturerUrl: 'https://www.dlink.com/pl/pl',
    aliases: ['DIR-878'],
  ),
  HardwareSpec(
    manufacturer: 'D-Link',
    model: 'DIR-882',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 800 Mb/s + 5 GHz do 1733 Mb/s (AC2600)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1',
    manufacturerUrl: 'https://www.dlink.com/pl/pl',
    aliases: ['DIR-882'],
  ),
  HardwareSpec(
    manufacturer: 'D-Link',
    model: 'DIR-X1860',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1',
    manufacturerUrl: 'https://www.dlink.com/pl/pl',
    aliases: ['DIR-X1860'],
  ),
  HardwareSpec(
    manufacturer: 'D-Link',
    model: 'DIR-X3000',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1',
    manufacturerUrl: 'https://www.dlink.com/pl/pl',
    aliases: ['DIR-X3000'],
  ),
  HardwareSpec(
    manufacturer: 'D-Link',
    model: 'DAP-1620',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '1× LAN 100 Mb/s, wzmacniacz/punkt dostępowy',
    poe: 'brak',
    defaultPanel: '192.168.0.1',
    manufacturerUrl: 'https://www.dlink.com/pl/pl',
    aliases: ['DAP-1620'],
  ),
  HardwareSpec(
    manufacturer: 'D-Link',
    model: 'DAP-2610',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '1× 1 Gb/s, punkt dostępowy',
    poe: '802.3af PoE',
    defaultPanel: '192.168.0.1',
    manufacturerUrl: 'https://www.dlink.com/pl/pl',
    aliases: ['DAP-2610'],
  ),
  HardwareSpec(
    manufacturer: 'Linksys',
    model: 'EA7300',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.linksys.com/',
    aliases: ['EA7300'],
  ),
  HardwareSpec(
    manufacturer: 'Linksys',
    model: 'EA7500',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 1300 Mb/s (AC1900)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.linksys.com/',
    aliases: ['EA7500'],
  ),
  HardwareSpec(
    manufacturer: 'Linksys',
    model: 'MR7350',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.linksys.com/',
    aliases: ['MR7350'],
  ),
  HardwareSpec(
    manufacturer: 'Linksys',
    model: 'MR9000',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 600 + 5 GHz do 1200 + 5 GHz do 2400 Mb/s (AX4200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.linksys.com/',
    aliases: ['MR9000'],
  ),
  HardwareSpec(
    manufacturer: 'Linksys',
    model: 'Velop MX4200',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 600 + 5 GHz do 1200 + 5 GHz do 2400 Mb/s (AX4200), mesh',
    ports: '2× 1 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.linksys.com/',
    aliases: ['Velop MX4200', 'MX4200', 'MX8400', 'MX12600'],
  ),
  HardwareSpec(
    manufacturer: 'Linksys',
    model: 'Velop WHW03',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 400 + 5 GHz do 867 + 5 GHz do 867 Mb/s (AC2200), mesh',
    ports: '2× 1 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.linksys.com/',
    aliases: ['Velop WHW03', 'WHW03', 'WHW0301', 'WHW0302', 'WHW0303'],
  ),
  HardwareSpec(
    manufacturer: 'Mercusys',
    model: 'MR30G',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo mwlogin.net',
    manufacturerUrl: 'https://www.mercusys.com/pl/',
    aliases: ['MR30G'],
  ),
  HardwareSpec(
    manufacturer: 'Mercusys',
    model: 'MR50G',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 1300 Mb/s (AC1900)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo mwlogin.net',
    manufacturerUrl: 'https://www.mercusys.com/pl/',
    aliases: ['MR50G'],
  ),
  HardwareSpec(
    manufacturer: 'Mercusys',
    model: 'MR80X',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo mwlogin.net',
    manufacturerUrl: 'https://www.mercusys.com/pl/',
    aliases: ['MR80X'],
  ),
  HardwareSpec(
    manufacturer: 'Mercusys',
    model: 'MR90X',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo mwlogin.net',
    manufacturerUrl: 'https://www.mercusys.com/pl/',
    aliases: ['MR90X'],
  ),
  HardwareSpec(
    manufacturer: 'Mercusys',
    model: 'Halo H30G',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), mesh',
    ports: '2× 1 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo mwlogin.net',
    manufacturerUrl: 'https://www.mercusys.com/pl/',
    aliases: ['Halo H30G', 'H30G'],
  ),
  HardwareSpec(
    manufacturer: 'Mercusys',
    model: 'Halo H50G',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 1300 Mb/s (AC1900), mesh',
    ports: '2× 1 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo mwlogin.net',
    manufacturerUrl: 'https://www.mercusys.com/pl/',
    aliases: ['Halo H50G', 'H50G'],
  ),
  HardwareSpec(
    manufacturer: 'Mercusys',
    model: 'Halo H80X',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), mesh',
    ports: '3× 1 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo mwlogin.net',
    manufacturerUrl: 'https://www.mercusys.com/pl/',
    aliases: ['Halo H80X', 'H80X'],
  ),
  HardwareSpec(
    manufacturer: 'Xiaomi',
    model: 'Mi Router 4C',
    wifiGeneration: 'WiFi 4',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s',
    ports: '2× LAN 100 Mb/s, 1× WAN 100 Mb/s',
    poe: 'brak',
    defaultPanel: '192.168.31.1',
    manufacturerUrl: 'https://www.mi.com/pl/',
    aliases: ['Mi Router 4C', 'Xiaomi Mi Router 4C'],
  ),
  HardwareSpec(
    manufacturer: 'Xiaomi',
    model: 'Mi Router 4A',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '2× LAN 100 Mb/s, 1× WAN 100 Mb/s',
    poe: 'brak',
    defaultPanel: '192.168.31.1',
    manufacturerUrl: 'https://www.mi.com/pl/',
    aliases: ['Mi Router 4A', 'Xiaomi Mi Router 4A'],
  ),
  HardwareSpec(
    manufacturer: 'Xiaomi',
    model: 'Router AX1800',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.31.1',
    manufacturerUrl: 'https://www.mi.com/pl/',
    aliases: ['Router AX1800', 'Xiaomi Router AX1800'],
  ),
  HardwareSpec(
    manufacturer: 'Xiaomi',
    model: 'Router AX3000T',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.31.1',
    manufacturerUrl: 'https://www.mi.com/pl/',
    aliases: ['Router AX3000T', 'Xiaomi Router AX3000T'],
  ),
  HardwareSpec(
    manufacturer: 'Xiaomi',
    model: 'Router AX6000',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX6000)',
    ports: '3× LAN 1 Gb/s, 1× WAN 2,5 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.31.1',
    manufacturerUrl: 'https://www.mi.com/pl/',
    aliases: ['Router AX6000', 'Xiaomi Router AX6000'],
  ),
  HardwareSpec(
    manufacturer: 'Xiaomi',
    model: 'Redmi Router AX5',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.31.1',
    manufacturerUrl: 'https://www.mi.com/pl/',
    aliases: ['Redmi Router AX5', 'Xiaomi Redmi Router AX5'],
  ),
  HardwareSpec(
    manufacturer: 'Xiaomi',
    model: 'Redmi Router AX6',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.31.1',
    manufacturerUrl: 'https://www.mi.com/pl/',
    aliases: ['Redmi Router AX6', 'Xiaomi Redmi Router AX6'],
  ),
  HardwareSpec(
    manufacturer: 'Xiaomi',
    model: 'Router BE3600',
    wifiGeneration: 'WiFi 7',
    bandsAndSpeeds: '2,4 GHz do 688 Mb/s + 5 GHz do 2882 Mb/s (BE3600)',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.31.1',
    manufacturerUrl: 'https://www.mi.com/pl/',
    aliases: ['Router BE3600', 'Xiaomi Router BE3600'],
  ),
  HardwareSpec(
    manufacturer: 'Huawei',
    model: 'AX2',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 1201 Mb/s (AX1500)',
    ports: '4× 1 Gb/s (WAN/LAN automatycznie)',
    poe: 'brak',
    defaultPanel: '192.168.3.1',
    manufacturerUrl: 'https://consumer.huawei.com/pl/',
    aliases: ['AX2', 'Huawei AX2'],
  ),
  HardwareSpec(
    manufacturer: 'Huawei',
    model: 'WS5200',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× 1 Gb/s (WAN/LAN automatycznie)',
    poe: 'brak',
    defaultPanel: '192.168.3.1',
    manufacturerUrl: 'https://consumer.huawei.com/pl/',
    aliases: ['WS5200', 'Huawei WS5200'],
  ),
  HardwareSpec(
    manufacturer: 'Huawei',
    model: 'B535-232',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s, LTE',
    ports: '3× LAN 1 Gb/s, 1× LAN/WAN 1 Gb/s, SIM',
    poe: 'brak',
    defaultPanel: '192.168.3.1',
    manufacturerUrl: 'https://consumer.huawei.com/pl/',
    aliases: ['B535-232', 'Huawei B535-232'],
  ),
  HardwareSpec(
    manufacturer: 'Huawei',
    model: 'B618s-22d',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 1300 Mb/s, LTE',
    ports: '3× LAN 1 Gb/s, 1× LAN/WAN 1 Gb/s, SIM',
    poe: 'brak',
    defaultPanel: '192.168.3.1',
    manufacturerUrl: 'https://consumer.huawei.com/pl/',
    aliases: ['B618s-22d', 'Huawei B618s-22d'],
  ),
  HardwareSpec(
    manufacturer: 'Huawei',
    model: 'BE3 Pro',
    wifiGeneration: 'WiFi 7',
    bandsAndSpeeds: '2,4 GHz do 688 Mb/s + 5 GHz do 2882 Mb/s (BE3600)',
    ports: '4× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.3.1',
    manufacturerUrl: 'https://consumer.huawei.com/pl/',
    aliases: ['BE3 Pro', 'Huawei BE3 Pro'],
  ),
  HardwareSpec(
    manufacturer: 'FRITZ!',
    model: 'FRITZ!Box 4040',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.178.1 albo fritz.box',
    manufacturerUrl: 'https://pl.avm.de/',
    aliases: ['FRITZ!Box 4040', '4040'],
  ),
  HardwareSpec(
    manufacturer: 'FRITZ!',
    model: 'FRITZ!Box 7530',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 400 Mb/s + 5 GHz do 866 Mb/s (AC1266)',
    ports: '4× LAN 1 Gb/s, DSL',
    poe: 'brak',
    defaultPanel: '192.168.178.1 albo fritz.box',
    manufacturerUrl: 'https://pl.avm.de/',
    aliases: ['FRITZ!Box 7530', '7530'],
  ),
  HardwareSpec(
    manufacturer: 'FRITZ!',
    model: 'FRITZ!Box 7590',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 800 Mb/s + 5 GHz do 1733 Mb/s (AC2533)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, DSL',
    poe: 'brak',
    defaultPanel: '192.168.178.1 albo fritz.box',
    manufacturerUrl: 'https://pl.avm.de/',
    aliases: ['FRITZ!Box 7590', '7590'],
  ),
  HardwareSpec(
    manufacturer: 'FRITZ!',
    model: 'FRITZ!Box 6660 Cable',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, kabel DOCSIS',
    poe: 'brak',
    defaultPanel: '192.168.178.1 albo fritz.box',
    manufacturerUrl: 'https://pl.avm.de/',
    aliases: ['FRITZ!Box 6660 Cable', '6660 Cable'],
  ),
  HardwareSpec(
    manufacturer: 'FRITZ!',
    model: 'FRITZ!Box 4060',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400)',
    ports: '3× LAN 1 Gb/s, 1× WAN 2,5 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.178.1 albo fritz.box',
    manufacturerUrl: 'https://pl.avm.de/',
    aliases: ['FRITZ!Box 4060', '4060'],
  ),
  HardwareSpec(
    manufacturer: 'FRITZ!',
    model: 'FRITZ!Box 7690',
    wifiGeneration: 'WiFi 7',
    bandsAndSpeeds: '2,4 GHz do 1376 Mb/s + 5 GHz do 5760 Mb/s (BE7200)',
    ports: '3× LAN 1 Gb/s, 1× LAN 2,5 Gb/s, DSL',
    poe: 'brak',
    defaultPanel: '192.168.178.1 albo fritz.box',
    manufacturerUrl: 'https://pl.avm.de/',
    aliases: ['FRITZ!Box 7690', '7690'],
  ),
  HardwareSpec(
    manufacturer: 'MikroTik',
    model: 'hAP ax3',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '5× 1 Gb/s (ether1 zwykle WAN), USB',
    poe: 'brak',
    defaultPanel: '192.168.88.1 (WinBox/WebFig)',
    manufacturerUrl: 'https://mikrotik.com/',
    aliases: ['hAP ax3', 'C53UiG'],
  ),
  HardwareSpec(
    manufacturer: 'MikroTik',
    model: 'hAP ac3',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '5× 1 Gb/s (ether1 zwykle WAN), USB',
    poe: 'brak',
    defaultPanel: '192.168.88.1 (WinBox/WebFig)',
    manufacturerUrl: 'https://mikrotik.com/',
    aliases: ['hAP ac3', 'RBD53iG'],
  ),
  HardwareSpec(
    manufacturer: 'MikroTik',
    model: 'RB4011iGS+5HacQ2HnD',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 1733 Mb/s',
    ports: '10× 1 Gb/s, 1× SFP+ 10 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.88.1 (WinBox/WebFig)',
    manufacturerUrl: 'https://mikrotik.com/',
    aliases: ['RB4011', 'RB4011iGS'],
  ),
  HardwareSpec(
    manufacturer: 'MikroTik',
    model: 'Chateau LTE12',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), LTE',
    ports: '5× 1 Gb/s, SIM',
    poe: 'brak',
    defaultPanel: '192.168.88.1 (WinBox/WebFig)',
    manufacturerUrl: 'https://mikrotik.com/',
    aliases: ['Chateau LTE12'],
  ),
  HardwareSpec(
    manufacturer: 'Ubiquiti',
    model: 'UniFi AP AC Lite',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3af PoE',
    defaultPanel: 'aplikacja UniFi / kontroler UniFi',
    manufacturerUrl: 'https://ui.com/',
    aliases: ['UniFi AP AC Lite', 'AP AC Lite'],
  ),
  HardwareSpec(
    manufacturer: 'Ubiquiti',
    model: 'UniFi AP AC Pro',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3af PoE',
    defaultPanel: 'aplikacja UniFi / kontroler UniFi',
    manufacturerUrl: 'https://ui.com/',
    aliases: ['UniFi AP AC Pro', 'AP AC Pro'],
  ),
  HardwareSpec(
    manufacturer: 'Ubiquiti',
    model: 'UniFi U6 Lite',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 300 Mb/s + 5 GHz do 1201 Mb/s (AX1500), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3af PoE',
    defaultPanel: 'aplikacja UniFi / kontroler UniFi',
    manufacturerUrl: 'https://ui.com/',
    aliases: ['UniFi U6 Lite', 'U6 Lite'],
  ),
  HardwareSpec(
    manufacturer: 'Ubiquiti',
    model: 'UniFi U6 LR',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'aplikacja UniFi / kontroler UniFi',
    manufacturerUrl: 'https://ui.com/',
    aliases: ['UniFi U6 LR', 'U6 LR'],
  ),
  HardwareSpec(
    manufacturer: 'Ubiquiti',
    model: 'UniFi U7 Pro',
    wifiGeneration: 'WiFi 7',
    bandsAndSpeeds: '2,4 GHz do 688 Mb/s + 5 GHz do 4320 Mb/s + 6 GHz do 5760 Mb/s, punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'aplikacja UniFi / kontroler UniFi',
    manufacturerUrl: 'https://ui.com/',
    aliases: ['UniFi U7 Pro', 'U7 Pro'],
  ),
  HardwareSpec(
    manufacturer: 'Ubiquiti',
    model: 'UniFi Dream Router',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: '802.3af PoE (2 porty wyjściowe)',
    defaultPanel: 'aplikacja UniFi / kontroler UniFi',
    manufacturerUrl: 'https://ui.com/',
    aliases: ['UniFi Dream Router', 'Dream Router'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco',
    model: 'RV160',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 (panel WWW/SSH, zależnie od modelu)',
    manufacturerUrl: 'https://www.cisco.com/',
    aliases: ['RV160', 'Cisco RV160'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco',
    model: 'RV260',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '8× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 (panel WWW/SSH, zależnie od modelu)',
    manufacturerUrl: 'https://www.cisco.com/',
    aliases: ['RV260', 'Cisco RV260'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco',
    model: 'RV340',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '4× LAN 1 Gb/s, 2× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 (panel WWW/SSH, zależnie od modelu)',
    manufacturerUrl: 'https://www.cisco.com/',
    aliases: ['RV340', 'Cisco RV340'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco',
    model: 'RV345',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '16× LAN 1 Gb/s, 2× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 (panel WWW/SSH, zależnie od modelu)',
    manufacturerUrl: 'https://www.cisco.com/',
    aliases: ['RV345', 'Cisco RV345'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco',
    model: 'C1111-4P',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 (panel WWW/SSH, zależnie od modelu)',
    manufacturerUrl: 'https://www.cisco.com/',
    aliases: ['C1111-4P', 'Cisco C1111-4P'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco',
    model: 'ISR 1100',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: 'zależne od wariantu, zwykle 4× LAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 (panel WWW/SSH, zależnie od modelu)',
    manufacturerUrl: 'https://www.cisco.com/',
    aliases: ['ISR 1100', 'Cisco ISR 1100'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco',
    model: 'ISR 4331',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '3× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 (panel WWW/SSH, zależnie od modelu)',
    manufacturerUrl: 'https://www.cisco.com/',
    aliases: ['ISR 4331', 'Cisco ISR 4331'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco',
    model: 'WAP150',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3af PoE',
    defaultPanel: '192.168.1.1 (panel WWW/SSH, zależnie od modelu)',
    manufacturerUrl: 'https://www.cisco.com/',
    aliases: ['WAP150'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco',
    model: 'WAP371',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.1.1 (panel WWW/SSH, zależnie od modelu)',
    manufacturerUrl: 'https://www.cisco.com/',
    aliases: ['WAP371'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco',
    model: 'Catalyst 9115AXI',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400), punkt dostępowy',
    ports: '1× 2,5 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.1.1 (panel WWW/SSH, zależnie od modelu)',
    manufacturerUrl: 'https://www.cisco.com/',
    aliases: ['C9115AXI', 'Catalyst 9115'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco',
    model: 'Catalyst 9120AXI',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400), punkt dostępowy',
    ports: '1× 2,5 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.1.1 (panel WWW/SSH, zależnie od modelu)',
    manufacturerUrl: 'https://www.cisco.com/',
    aliases: ['C9120AXI', 'Catalyst 9120'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco Meraki',
    model: 'Meraki MR33',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 400 Mb/s + 5 GHz do 867 Mb/s (AC1300), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'panel chmurowy Meraki Dashboard',
    manufacturerUrl: 'https://meraki.cisco.com/',
    aliases: ['Meraki MR33', 'MR33'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco Meraki',
    model: 'Meraki MR42',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 600 Mb/s + 5 GHz do 1733 Mb/s (AC2600), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'panel chmurowy Meraki Dashboard',
    manufacturerUrl: 'https://meraki.cisco.com/',
    aliases: ['Meraki MR42', 'MR42'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco Meraki',
    model: 'Meraki MR46',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'panel chmurowy Meraki Dashboard',
    manufacturerUrl: 'https://meraki.cisco.com/',
    aliases: ['Meraki MR46', 'MR46'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco Meraki',
    model: 'Meraki MR56',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400), punkt dostępowy',
    ports: '1× 2,5 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'panel chmurowy Meraki Dashboard',
    manufacturerUrl: 'https://meraki.cisco.com/',
    aliases: ['Meraki MR56', 'MR56'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco Meraki',
    model: 'Meraki MX64',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: 'panel chmurowy Meraki Dashboard',
    manufacturerUrl: 'https://meraki.cisco.com/',
    aliases: ['Meraki MX64', 'MX64'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco Meraki',
    model: 'Meraki MX67',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: 'panel chmurowy Meraki Dashboard',
    manufacturerUrl: 'https://meraki.cisco.com/',
    aliases: ['Meraki MX67', 'MX67'],
  ),
  HardwareSpec(
    manufacturer: 'Cisco Meraki',
    model: 'Meraki MX84',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '8× LAN 1 Gb/s, 2× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: 'panel chmurowy Meraki Dashboard',
    manufacturerUrl: 'https://meraki.cisco.com/',
    aliases: ['Meraki MX84', 'MX84'],
  ),
  HardwareSpec(
    manufacturer: 'Aruba',
    model: 'Instant On AP11',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'aplikacja Instant On / kontroler Aruba',
    manufacturerUrl: 'https://www.arubanetworks.com/',
    aliases: ['Instant On AP11', 'Aruba Instant On AP11'],
  ),
  HardwareSpec(
    manufacturer: 'Aruba',
    model: 'Instant On AP22',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'aplikacja Instant On / kontroler Aruba',
    manufacturerUrl: 'https://www.arubanetworks.com/',
    aliases: ['Instant On AP22', 'Aruba Instant On AP22'],
  ),
  HardwareSpec(
    manufacturer: 'Aruba',
    model: 'Instant On AP25',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400), punkt dostępowy',
    ports: '1× 2,5 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'aplikacja Instant On / kontroler Aruba',
    manufacturerUrl: 'https://www.arubanetworks.com/',
    aliases: ['Instant On AP25', 'Aruba Instant On AP25'],
  ),
  HardwareSpec(
    manufacturer: 'Aruba',
    model: 'AP-305',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'aplikacja Instant On / kontroler Aruba',
    manufacturerUrl: 'https://www.arubanetworks.com/',
    aliases: ['AP-305', 'Aruba AP-305'],
  ),
  HardwareSpec(
    manufacturer: 'Aruba',
    model: 'AP-515',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'aplikacja Instant On / kontroler Aruba',
    manufacturerUrl: 'https://www.arubanetworks.com/',
    aliases: ['AP-515', 'Aruba AP-515'],
  ),
  HardwareSpec(
    manufacturer: 'Aruba',
    model: 'AP-635',
    wifiGeneration: 'WiFi 6E',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s + 6 GHz do 2402 Mb/s, punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'aplikacja Instant On / kontroler Aruba',
    manufacturerUrl: 'https://www.arubanetworks.com/',
    aliases: ['AP-635', 'Aruba AP-635'],
  ),
  HardwareSpec(
    manufacturer: 'Ruckus',
    model: 'R320',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'kontroler/aplikacja Ruckus, zwykle 192.168.0.1',
    manufacturerUrl: 'https://www.ruckusnetworks.com/',
    aliases: ['R320', 'Ruckus R320'],
  ),
  HardwareSpec(
    manufacturer: 'Ruckus',
    model: 'R510',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'kontroler/aplikacja Ruckus, zwykle 192.168.0.1',
    manufacturerUrl: 'https://www.ruckusnetworks.com/',
    aliases: ['R510', 'Ruckus R510'],
  ),
  HardwareSpec(
    manufacturer: 'Ruckus',
    model: 'R610',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 800 Mb/s + 5 GHz do 1733 Mb/s (AC2600), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'kontroler/aplikacja Ruckus, zwykle 192.168.0.1',
    manufacturerUrl: 'https://www.ruckusnetworks.com/',
    aliases: ['R610', 'Ruckus R610'],
  ),
  HardwareSpec(
    manufacturer: 'Ruckus',
    model: 'R650',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'kontroler/aplikacja Ruckus, zwykle 192.168.0.1',
    manufacturerUrl: 'https://www.ruckusnetworks.com/',
    aliases: ['R650', 'Ruckus R650'],
  ),
  HardwareSpec(
    manufacturer: 'Ruckus',
    model: 'R750',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'kontroler/aplikacja Ruckus, zwykle 192.168.0.1',
    manufacturerUrl: 'https://www.ruckusnetworks.com/',
    aliases: ['R750', 'Ruckus R750'],
  ),
  HardwareSpec(
    manufacturer: 'Cambium',
    model: 'cnPilot e410',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'cnMaestro / panel WWW',
    manufacturerUrl: 'https://www.cambiumnetworks.com/',
    aliases: ['cnPilot e410'],
  ),
  HardwareSpec(
    manufacturer: 'Cambium',
    model: 'cnPilot e600',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 800 Mb/s + 5 GHz do 1733 Mb/s (AC2600), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'cnMaestro / panel WWW',
    manufacturerUrl: 'https://www.cambiumnetworks.com/',
    aliases: ['cnPilot e600'],
  ),
  HardwareSpec(
    manufacturer: 'Cambium',
    model: 'XV2-2',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'cnMaestro / panel WWW',
    manufacturerUrl: 'https://www.cambiumnetworks.com/',
    aliases: ['XV2-2'],
  ),
  HardwareSpec(
    manufacturer: 'EnGenius',
    model: 'EWS357AP',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.engeniustech.com/',
    aliases: ['EWS357AP'],
  ),
  HardwareSpec(
    manufacturer: 'EnGenius',
    model: 'EWS377AP',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.engeniustech.com/',
    aliases: ['EWS377AP'],
  ),
  HardwareSpec(
    manufacturer: 'EnGenius',
    model: 'ENS620EXT',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.engeniustech.com/',
    aliases: ['ENS620EXT'],
  ),
  HardwareSpec(
    manufacturer: 'Grandstream',
    model: 'GWN7610',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.1.1 / GWN Cloud',
    manufacturerUrl: 'https://www.grandstream.com/',
    aliases: ['GWN7610'],
  ),
  HardwareSpec(
    manufacturer: 'Grandstream',
    model: 'GWN7660',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.1.1 / GWN Cloud',
    manufacturerUrl: 'https://www.grandstream.com/',
    aliases: ['GWN7660'],
  ),
  HardwareSpec(
    manufacturer: 'Grandstream',
    model: 'GWN7664',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400), punkt dostępowy',
    ports: '1× 2,5 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.1.1 / GWN Cloud',
    manufacturerUrl: 'https://www.grandstream.com/',
    aliases: ['GWN7664'],
  ),
  HardwareSpec(
    manufacturer: 'Alta Labs',
    model: 'AP6',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'aplikacja Alta / kontroler Alta',
    manufacturerUrl: 'https://alta.inc/',
    aliases: ['Alta AP6'],
  ),
  HardwareSpec(
    manufacturer: 'Alta Labs',
    model: 'AP6 Pro',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400), punkt dostępowy',
    ports: '1× 2,5 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: 'aplikacja Alta / kontroler Alta',
    manufacturerUrl: 'https://alta.inc/',
    aliases: ['Alta AP6 Pro'],
  ),
  HardwareSpec(
    manufacturer: 'Ruijie',
    model: 'Reyee RG-EW1200',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.110.1 / aplikacja Reyee',
    manufacturerUrl: 'https://www.ruijienetworks.com/',
    aliases: ['Reyee RG-EW1200'],
  ),
  HardwareSpec(
    manufacturer: 'Ruijie',
    model: 'Reyee RG-EW3200GX PRO',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.110.1 / aplikacja Reyee',
    manufacturerUrl: 'https://www.ruijienetworks.com/',
    aliases: ['Reyee RG-EW3200GX PRO'],
  ),
  HardwareSpec(
    manufacturer: 'Ruijie',
    model: 'Reyee RG-RAP2260',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.110.1 / aplikacja Reyee',
    manufacturerUrl: 'https://www.ruijienetworks.com/',
    aliases: ['Reyee RG-RAP2260'],
  ),
  HardwareSpec(
    manufacturer: 'Ruijie',
    model: 'Ruijie RG-AP840-I',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400)',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.110.1 / aplikacja Reyee',
    manufacturerUrl: 'https://www.ruijienetworks.com/',
    aliases: ['Ruijie RG-AP840-I'],
  ),
  HardwareSpec(
    manufacturer: 'Zyxel',
    model: 'NBG6615',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.zyxel.com/pl/pl',
    aliases: ['NBG6615', 'Zyxel NBG6615'],
  ),
  HardwareSpec(
    manufacturer: 'Zyxel',
    model: 'NBG7815',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.zyxel.com/pl/pl',
    aliases: ['NBG7815', 'Zyxel NBG7815'],
  ),
  HardwareSpec(
    manufacturer: 'Zyxel',
    model: 'Multy M1',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), mesh',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.zyxel.com/pl/pl',
    aliases: ['Multy M1', 'Zyxel Multy M1'],
  ),
  HardwareSpec(
    manufacturer: 'Zyxel',
    model: 'Multy X',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 400 + 5 GHz do 867 + 5 GHz do 1733 Mb/s (AC3000), mesh',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.zyxel.com/pl/pl',
    aliases: ['Multy X', 'Zyxel Multy X'],
  ),
  HardwareSpec(
    manufacturer: 'TRENDnet',
    model: 'TEW-827DRU',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 800 Mb/s + 5 GHz do 1733 Mb/s (AC2600)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.10.1',
    manufacturerUrl: 'https://www.trendnet.com/',
    aliases: ['TEW-827DRU'],
  ),
  HardwareSpec(
    manufacturer: 'TRENDnet',
    model: 'TEW-929DRU',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds:
        '2,4 GHz do 800 + 5 GHz do 1733 + 5 GHz do 1733 Mb/s (AC4300)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.10.1',
    manufacturerUrl: 'https://www.trendnet.com/',
    aliases: ['TEW-929DRU'],
  ),
  HardwareSpec(
    manufacturer: 'Edimax',
    model: 'BR-6478AC',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.2.1',
    manufacturerUrl: 'https://www.edimax.com/',
    aliases: ['BR-6478AC'],
  ),
  HardwareSpec(
    manufacturer: 'Edimax',
    model: 'RG21S',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.2.1',
    manufacturerUrl: 'https://www.edimax.com/',
    aliases: ['RG21S'],
  ),
  HardwareSpec(
    manufacturer: 'Edimax',
    model: 'BR-6478AC V2',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.2.1',
    manufacturerUrl: 'https://www.edimax.com/',
    aliases: ['BR-6478AC V2'],
  ),
  HardwareSpec(
    manufacturer: 'Tenda',
    model: 'AC6',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '3× LAN 100 Mb/s, 1× WAN 100 Mb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tendawifi.com',
    manufacturerUrl: 'https://www.tendacn.com/pl/',
    aliases: ['AC6', 'Tenda AC6'],
  ),
  HardwareSpec(
    manufacturer: 'Tenda',
    model: 'AC10',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tendawifi.com',
    manufacturerUrl: 'https://www.tendacn.com/pl/',
    aliases: ['AC10', 'Tenda AC10'],
  ),
  HardwareSpec(
    manufacturer: 'Tenda',
    model: 'AC18',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 600 Mb/s + 5 GHz do 1300 Mb/s (AC1900)',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tendawifi.com',
    manufacturerUrl: 'https://www.tendacn.com/pl/',
    aliases: ['AC18', 'Tenda AC18'],
  ),
  HardwareSpec(
    manufacturer: 'Tenda',
    model: 'RX3',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tendawifi.com',
    manufacturerUrl: 'https://www.tendacn.com/pl/',
    aliases: ['RX3', 'Tenda RX3'],
  ),
  HardwareSpec(
    manufacturer: 'Tenda',
    model: 'RX9',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tendawifi.com',
    manufacturerUrl: 'https://www.tendacn.com/pl/',
    aliases: ['RX9', 'Tenda RX9'],
  ),
  HardwareSpec(
    manufacturer: 'Tenda',
    model: 'Nova MW3',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), mesh',
    ports: '2× 100 Mb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tendawifi.com',
    manufacturerUrl: 'https://www.tendacn.com/pl/',
    aliases: ['Nova MW3', 'Tenda Nova MW3'],
  ),
  HardwareSpec(
    manufacturer: 'Tenda',
    model: 'Nova MW6',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), mesh',
    ports: '2× 1 Gb/s na węzeł',
    poe: 'brak',
    defaultPanel: '192.168.0.1 albo tendawifi.com',
    manufacturerUrl: 'https://www.tendacn.com/pl/',
    aliases: ['Nova MW6', 'Tenda Nova MW6'],
  ),
  HardwareSpec(
    manufacturer: 'Totolink',
    model: 'A3002RU',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.totolink.net/',
    aliases: ['A3002RU'],
  ),
  HardwareSpec(
    manufacturer: 'Totolink',
    model: 'X5000R',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.totolink.net/',
    aliases: ['X5000R'],
  ),
  HardwareSpec(
    manufacturer: 'Totolink',
    model: 'A720R',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.totolink.net/',
    aliases: ['A720R'],
  ),
  HardwareSpec(
    manufacturer: 'Cudy',
    model: 'WR1300',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.10.1',
    manufacturerUrl: 'https://www.cudy.com/',
    aliases: ['WR1300', 'Cudy WR1300'],
  ),
  HardwareSpec(
    manufacturer: 'Cudy',
    model: 'WR3000',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.10.1',
    manufacturerUrl: 'https://www.cudy.com/',
    aliases: ['WR3000', 'Cudy WR3000'],
  ),
  HardwareSpec(
    manufacturer: 'Cudy',
    model: 'X6',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.10.1',
    manufacturerUrl: 'https://www.cudy.com/',
    aliases: ['X6', 'Cudy X6'],
  ),
  HardwareSpec(
    manufacturer: 'Cudy',
    model: 'LT500',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), LTE',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.10.1',
    manufacturerUrl: 'https://www.cudy.com/',
    aliases: ['LT500', 'Cudy LT500'],
  ),
  HardwareSpec(
    manufacturer: 'GL.iNet',
    model: 'GL-MT3000 (Beryl AX)',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '1× LAN 1 Gb/s, 1× WAN 2,5 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.8.1',
    manufacturerUrl: 'https://www.gl-inet.com/',
    aliases: ['GL-MT3000'],
  ),
  HardwareSpec(
    manufacturer: 'GL.iNet',
    model: 'GL-AXT1800 (Slate AX)',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '2× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.8.1',
    manufacturerUrl: 'https://www.gl-inet.com/',
    aliases: ['GL-AXT1800'],
  ),
  HardwareSpec(
    manufacturer: 'GL.iNet',
    model: 'GL-MT6000 (Flint 2)',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 4804 Mb/s (AX5400)',
    ports: '4× LAN 1 Gb/s, 2× 2,5 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.8.1',
    manufacturerUrl: 'https://www.gl-inet.com/',
    aliases: ['GL-MT6000'],
  ),
  HardwareSpec(
    manufacturer: 'GL.iNet',
    model: 'GL-AR300M',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 433 Mb/s (AC750)',
    ports: '1× LAN 100 Mb/s, 1× WAN 100 Mb/s',
    poe: 'brak',
    defaultPanel: '192.168.8.1',
    manufacturerUrl: 'https://www.gl-inet.com/',
    aliases: ['GL-AR300M'],
  ),
  HardwareSpec(
    manufacturer: 'Synology',
    model: 'RT2600ac',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 800 Mb/s + 5 GHz do 1733 Mb/s (AC2600)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.synology.com/pl-pl',
    aliases: ['RT2600ac', 'Synology RT2600ac'],
  ),
  HardwareSpec(
    manufacturer: 'Synology',
    model: 'RT6600ax',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 600 + 5 GHz do 1200 + 5 GHz do 4800 Mb/s (AX6600)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.synology.com/pl-pl',
    aliases: ['RT6600ax', 'Synology RT6600ax'],
  ),
  HardwareSpec(
    manufacturer: 'Synology',
    model: 'WRX560',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.synology.com/pl-pl',
    aliases: ['WRX560', 'Synology WRX560'],
  ),
  HardwareSpec(
    manufacturer: 'QNAP',
    model: 'QHora-301W',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 1148 Mb/s + 5 GHz do 2402 Mb/s (AX3600)',
    ports: '4× LAN 1 Gb/s, 2× 10 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.100.1',
    manufacturerUrl: 'https://www.qnap.com/pl-pl',
    aliases: ['QHora-301W'],
  ),
  HardwareSpec(
    manufacturer: 'QNAP',
    model: 'QHora-321',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '6× 2,5 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.100.1',
    manufacturerUrl: 'https://www.qnap.com/pl-pl',
    aliases: ['QHora-321'],
  ),
  HardwareSpec(
    manufacturer: 'Keenetic',
    model: 'Keenetic Viva',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo my.keenetic.net',
    manufacturerUrl: 'https://keenetic.com/pl/',
    aliases: ['Keenetic Viva'],
  ),
  HardwareSpec(
    manufacturer: 'Keenetic',
    model: 'Keenetic Giga',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo my.keenetic.net',
    manufacturerUrl: 'https://keenetic.com/pl/',
    aliases: ['Keenetic Giga'],
  ),
  HardwareSpec(
    manufacturer: 'Keenetic',
    model: 'Keenetic Ultra',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 450 Mb/s + 5 GHz do 1300 Mb/s (AC1750)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo my.keenetic.net',
    manufacturerUrl: 'https://keenetic.com/pl/',
    aliases: ['Keenetic Ultra'],
  ),
  HardwareSpec(
    manufacturer: 'Keenetic',
    model: 'Keenetic Hopper',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800)',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1 albo my.keenetic.net',
    manufacturerUrl: 'https://keenetic.com/pl/',
    aliases: ['Keenetic Hopper'],
  ),
  HardwareSpec(
    manufacturer: 'Fortinet',
    model: 'FortiGate 40F',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '5× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.99 (FortiGate)',
    manufacturerUrl: 'https://www.fortinet.com/',
    aliases: ['FortiGate 40F'],
  ),
  HardwareSpec(
    manufacturer: 'Fortinet',
    model: 'FortiGate 60F',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '10× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.99 (FortiGate)',
    manufacturerUrl: 'https://www.fortinet.com/',
    aliases: ['FortiGate 60F'],
  ),
  HardwareSpec(
    manufacturer: 'Fortinet',
    model: 'FortiGate 80F',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '8× 1 Gb/s, 2× SFP',
    poe: 'brak',
    defaultPanel: '192.168.1.99 (FortiGate)',
    manufacturerUrl: 'https://www.fortinet.com/',
    aliases: ['FortiGate 80F'],
  ),
  HardwareSpec(
    manufacturer: 'SonicWall',
    model: 'TZ270',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '8× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.168.168',
    manufacturerUrl: 'https://www.sonicwall.com/',
    aliases: ['TZ270'],
  ),
  HardwareSpec(
    manufacturer: 'SonicWall',
    model: 'TZ370',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '8× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.168.168',
    manufacturerUrl: 'https://www.sonicwall.com/',
    aliases: ['TZ370'],
  ),
  HardwareSpec(
    manufacturer: 'WatchGuard',
    model: 'Firebox T40',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '5× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '10.0.1.1',
    manufacturerUrl: 'https://www.watchguard.com/',
    aliases: ['Firebox T40'],
  ),
  HardwareSpec(
    manufacturer: 'WatchGuard',
    model: 'Firebox T80',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '6× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '10.0.1.1',
    manufacturerUrl: 'https://www.watchguard.com/',
    aliases: ['Firebox T80'],
  ),
  HardwareSpec(
    manufacturer: 'Check Point',
    model: '1550',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '5× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.checkpoint.com/',
    aliases: ['1550'],
  ),
  HardwareSpec(
    manufacturer: 'Check Point',
    model: '1590',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '18× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.checkpoint.com/',
    aliases: ['1590'],
  ),
  HardwareSpec(
    manufacturer: 'Peplink',
    model: 'Balance 20X',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.peplink.com/',
    aliases: ['Balance 20X'],
  ),
  HardwareSpec(
    manufacturer: 'Sophos',
    model: 'XGS 87',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '4× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.2.100:4444 (XGS, zależnie od konfiguracji)',
    manufacturerUrl: 'https://www.sophos.com/',
    aliases: ['XGS 87'],
  ),
  HardwareSpec(
    manufacturer: 'Sophos',
    model: 'XGS 107',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '8× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.2.100:4444 (XGS, zależnie od konfiguracji)',
    manufacturerUrl: 'https://www.sophos.com/',
    aliases: ['XGS 107'],
  ),
  HardwareSpec(
    manufacturer: 'Sophos',
    model: 'XGS 116',
    wifiGeneration: 'brak (brama/firewall, WiFi osobno)',
    bandsAndSpeeds: 'nie dotyczy — brama/firewall, punkty dostępowe osobno',
    ports: '8× 1 Gb/s',
    poe: 'brak',
    defaultPanel: '192.168.2.100:4444 (XGS, zależnie od konfiguracji)',
    manufacturerUrl: 'https://www.sophos.com/',
    aliases: ['XGS 116'],
  ),
  HardwareSpec(
    manufacturer: 'Fortinet',
    model: 'FortiAP 231F',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s (AX1800), punkt dostępowy',
    ports: '1× 1 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.1.99 (FortiGate)',
    manufacturerUrl: 'https://www.fortinet.com/',
    aliases: ['FortiAP 231F', 'FAP-231F'],
  ),
  HardwareSpec(
    manufacturer: 'Fortinet',
    model: 'FortiAP 431F',
    wifiGeneration: 'WiFi 6',
    bandsAndSpeeds:
        '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s (AX3000), punkt dostępowy',
    ports: '1× 2,5 Gb/s',
    poe: '802.3at PoE',
    defaultPanel: '192.168.1.99 (FortiGate)',
    manufacturerUrl: 'https://www.fortinet.com/',
    aliases: ['FortiAP 431F', 'FAP-431F'],
  ),
  HardwareSpec(
    manufacturer: 'Teltonika',
    model: 'RUT240',
    wifiGeneration: 'WiFi 4',
    bandsAndSpeeds: '2,4 GHz do 150 Mb/s, LTE',
    ports: '1× LAN 100 Mb/s, 1× WAN 100 Mb/s, SIM',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://teltonika-networks.com/',
    aliases: ['RUT240', 'Teltonika RUT240'],
  ),
  HardwareSpec(
    manufacturer: 'Teltonika',
    model: 'RUTX11',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), LTE',
    ports: '3× LAN 1 Gb/s, 1× WAN 1 Gb/s, 2× SIM',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://teltonika-networks.com/',
    aliases: ['RUTX11', 'Teltonika RUTX11'],
  ),
  HardwareSpec(
    manufacturer: 'Teltonika',
    model: 'RUTX50',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), 5G',
    ports: '4× LAN 1 Gb/s, 1× WAN 1 Gb/s, 2× SIM',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://teltonika-networks.com/',
    aliases: ['RUTX50', 'Teltonika RUTX50'],
  ),
  HardwareSpec(
    manufacturer: 'Teltonika',
    model: 'RUT951',
    wifiGeneration: 'WiFi 4',
    bandsAndSpeeds: '2,4 GHz do 150 Mb/s, LTE',
    ports: '3× LAN 100 Mb/s, 1× WAN 100 Mb/s, 2× SIM',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://teltonika-networks.com/',
    aliases: ['RUT951', 'Teltonika RUT951'],
  ),
  HardwareSpec(
    manufacturer: 'Peplink',
    model: 'MAX BR1 Mini LTE',
    wifiGeneration: 'WiFi 5',
    bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s (AC1200), LTE',
    ports: '1× LAN 1 Gb/s, 2× SIM',
    poe: 'brak',
    defaultPanel: '192.168.1.1',
    manufacturerUrl: 'https://www.peplink.com/',
    aliases: ['MAX BR1 Mini'],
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
    'cisco': 'Cisco',
    'meraki': 'Cisco Meraki',
    'aruba': 'Aruba',
    'ruckus': 'Ruckus',
    'cambium': 'Cambium',
    'engenius': 'EnGenius',
    'trendnet': 'TRENDnet',
    'edimax': 'Edimax',
    'totolink': 'Totolink',
    'qnap': 'QNAP',
    'fortinet': 'Fortinet',
    'fortigate': 'Fortinet',
    'sonicwall': 'SonicWall',
    'watchguard': 'WatchGuard',
    'peplink': 'Peplink',
    'teltonika': 'Teltonika',
    'grandstream': 'Grandstream',
    'ruijie': 'Ruijie',
    'reyee': 'Ruijie Reyee',
    'archer': 'TP-Link',
    'tplinkwifi': 'TP-Link',
    'asuswrt': 'ASUS',
    'routerlogin': 'Netgear',
    'fritzbox': 'FRITZ! (AVM)',
    'tendawifi': 'Tenda',
    'mwlogin': 'Mercusys',
    'livebox': 'Orange Livebox',
    'connect box': 'UPC/Virgin Media Connect Box',
    'speedport': 'Telekom Speedport',
    'zxhn': 'ZTE',
    'sagemcom': 'Sagemcom',
    'technicolor': 'Technicolor',
    'arcadyan': 'Arcadyan',
    'sercomm': 'Sercomm',
    'compal': 'Compal',
    'arris': 'Arris',
    'nokia': 'Nokia',
    'zte': 'ZTE',
    'play': 'Play',
    'vectra': 'Vectra',
    'netia': 'Netia',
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

/// Dokładne dopasowanie wpisanego modelu do bazy: znormalizowane
/// zapytanie musi być równe modelowi, nazwie z producentem albo aliasowi.
/// Podobny model różniący się jedną cyfrą/literą (AX58U vs AX53U,
/// Deco M4 vs M5) nigdy nie jest dokładnym dopasowaniem.
HardwareSpec? exactHardwareMatch(String query) {
  final q = _normalize(query);
  if (q.isEmpty) return null;
  // Wersja sprzętowa na końcu („Archer C7 v5”) nie zmienia modelu,
  // ale inna cyfra modelu (AX58U vs AX53U) zawsze go zmienia.
  final withoutVersion = _normalize(
    query.replaceAll(
      RegExp(
        r'\b(v|ver\.?|rev\.?|version)\s*[0-9a-z.]+$',
        caseSensitive: false,
      ),
      '',
    ),
  );
  final queries = {q, withoutVersion};
  for (final spec in activeHardwareDb) {
    if (spec.isFirmware) continue;
    for (final variant in _modelVariants(spec)) {
      if (queries.contains(_normalize(variant))) return spec;
    }
    // Sam model bez producenta, np. „RT-AX58U” albo „Deco M4”.
    if (queries.contains(_normalize(spec.model))) return spec;
  }
  return null;
}

/// Czy wpisany model jest dokładnie tym wpisem bazy.
bool isExactHardwareMatch(String query, HardwareSpec spec) =>
    exactHardwareMatch(query)?.displayName == spec.displayName;

/// Wyszukiwarka modeli w bazie (poprawka ręczna montera).
/// Ranking: dokładny model, potem prefiks modelu/nazwy, potem częściowe.
List<HardwareSpec> searchHardware(String query) {
  final q = _normalize(query);
  final models = activeHardwareDb.where((s) => !s.isFirmware).toList();
  if (q.isEmpty) return models;
  // Odporne na zapis: wielkość liter, myślniki i spacje znikają przy
  // normalizacji, a zapytanie z osobnymi wyrazami („asus rt ax58u”)
  // pasuje, gdy każdy wyraz występuje w nazwie albo aliasach.
  final tokens = query
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .map(_normalize)
      .where((t) => t.isNotEmpty)
      .toList();
  bool matches(HardwareSpec s) {
    final haystacks = [
      _normalize(s.displayName),
      _normalize(s.model),
      ...s.aliases.map(_normalize),
    ];
    if (haystacks.any((h) => h.contains(q))) return true;
    final joined = haystacks.join(' ');
    return tokens.isNotEmpty && tokens.every(joined.contains);
  }

  final results = models.where(matches).toList();
  int rank(HardwareSpec s) {
    final variants = _modelVariants(s).map(_normalize).toList();
    if (variants.any((v) => v == q) || _normalize(s.model) == q) return 0;
    if (_normalize(s.model).startsWith(q) ||
        _normalize(s.displayName).startsWith(q)) {
      return 1;
    }
    if (variants.any((v) => v.startsWith(q))) return 2;
    // Wszystkie wyrazy zapytania jako osobne tokeny nazwy/aliasu.
    final words = <String>{
      for (final v in [s.displayName, s.model, ...s.aliases])
        ...v
            .toLowerCase()
            .split(RegExp(r'[^a-z0-9]+'))
            .map(_normalize)
            .where((t) => t.isNotEmpty),
    };
    if (tokens.isNotEmpty && tokens.every(words.contains)) return 3;
    return 4;
  }

  results.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    // Przy tym samym rankingu krótsza (bliższa zapytaniu) nazwa najpierw,
    // żeby dłuższy podobny model nie przykrywał dokładniejszego.
    final len = _normalize(a.model).length
        .compareTo(_normalize(b.model).length);
    return len != 0 ? len : a.displayName.compareTo(b.displayName);
  });
  return results;
}

/// Podobne modele z bazy, bez dokładnego dopasowania. Pokazywane tylko
/// jako osobna lista do wyboru; nigdy nie zastępują wpisanego modelu.
List<HardwareSpec> similarHardware(String query) {
  final exact = exactHardwareMatch(query);
  return searchHardware(query)
      .where((s) => s.displayName != exact?.displayName)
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
      final shortToken =
          needle.length == 3 &&
          text
              .toLowerCase()
              .split(RegExp(r'[^a-z0-9]+'))
              .map(_foldOcr)
              .contains(needle);
      if ((needle.length >= 4 && haystack.contains(needle)) || shortToken) {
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
  'play': 'Play',
  'vectra': 'Vectra',
  'netia': 'Netia',
  'upc': 'UPC',
  'virgin media': 'Virgin Media',
  'telekom': 'Telekom',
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

  // Operatorzy w Polsce: FunBox 6, Livebox 6, Connect Box, Speedport.
  final operator = RegExp(
    r'(FunBox|Livebox|Connect Box|Speedport)[\s\-_]*([0-9]+(?:\.[0-9]+)?)',
    caseSensitive: false,
  ).firstMatch(clean);
  if (operator != null) {
    final name = operator.group(1)!;
    return ExtractedModel(
      manufacturer:
          _brandIn(clean) ??
          (name.toLowerCase().contains('box') &&
                  !name.toLowerCase().contains('connect')
              ? 'Orange'
              : null),
      model: '$name ${operator.group(2)}',
      basis: 'model operatora odczytany z tekstu/SSID',
    );
  }

  // 3) Znane serie bez marki w tekście: Archer/Deco/Orbi/Nighthawk/hAP…
  final series = RegExp(
    r'\b(Archer|Deco|Orbi|Nighthawk|ZenWiFi|hAP|FRITZ!Box|FunBox|'
    r'Speedport|Livebox|Connect Box|ZXHN|F@st|CGA|CH7465|CH7466|'
    r'G-24[0-9]{2}[A-Z]?|H[0-9]{3}[A-Z]?|EG[0-9]{4}[A-Z]?)'
    r'[\s\-]+([A-Za-z0-9][A-Za-z0-9\-]{0,16}'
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
