// Pobieranie specyfikacji online ze strony producenta, gdy modelu nie ma
// w bazie offline. Tylko na wyraźne dotknięcie montera: nazwa modelu jest
// wysyłana do wyszukiwarki, a potem pobierana jest strona producenta.
// Bez klucza API i bez własnego serwera. Wynik zapisuje się lokalnie
// (cache w LocalStore) i działa potem offline. Wartości, których nie da
// się wiarygodnie odczytać ze strony, nie są zgadywane — pokazujemy
// linki do producenta i komunikat o braku automatycznego odczytu.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'hardware_db.dart';

/// Oficjalne domeny producentów. Specyfikacja online i linki mogą
/// pochodzić wyłącznie z domeny producenta rozpoznanego modelu.
/// Wikipedia, sklepy, porównywarki, fora i recenzje są odrzucane
/// całkowicie — wyszukiwarka służy tylko do znalezienia strony producenta.
const manufacturerDomains = [
  'tp-link.com',
  'asus.com',
  'cisco.com',
  'meraki.com',
  'netgear.com',
  'dlink.com',
  'linksys.com',
  'mercusys.com',
  'mi.com',
  'xiaomi.com',
  'huawei.com',
  'avm.de',
  'fritz.com',
  'mikrotik.com',
  'ui.com',
  'arubanetworks.com',
  'hpe.com',
  'ruckusnetworks.com',
  'commscope.com',
  'fortinet.com',
  'sophos.com',
  'zyxel.com',
  'tenda.com',
  'tendacn.com',
  'gl-inet.com',
  'synology.com',
  'keenetic.com',
  'teltonika-networks.com',
  'grandstream.com',
  'ruijienetworks.com',
  'reyee.com',
  'cambiumnetworks.com',
  'engeniustech.com',
  'edimax.com',
  'totolink.net',
  'trendnet.com',
  'qnap.com',
  'sonicwall.com',
  'watchguard.com',
  'checkpoint.com',
  'peplink.com',
  'cudy.com',
  'alta.inc',
];

/// Domeny przypisane do producenta (klucz: znormalizowana nazwa marki).
const manufacturerDomainsByBrand = <String, List<String>>{
  'tplink': ['tp-link.com'],
  'tplinkdeco': ['tp-link.com'],
  'deco': ['tp-link.com'],
  'asus': ['asus.com'],
  'cisco': ['cisco.com', 'meraki.com'],
  'ciscomeraki': ['meraki.com', 'cisco.com'],
  'meraki': ['meraki.com', 'cisco.com'],
  'netgear': ['netgear.com'],
  'dlink': ['dlink.com'],
  'linksys': ['linksys.com'],
  'mercusys': ['mercusys.com'],
  'xiaomi': ['mi.com', 'xiaomi.com'],
  'redmi': ['mi.com', 'xiaomi.com'],
  'huawei': ['huawei.com'],
  'avm': ['avm.de', 'fritz.com'],
  'fritz': ['avm.de', 'fritz.com'],
  'fritzbox': ['avm.de', 'fritz.com'],
  'mikrotik': ['mikrotik.com'],
  'ubiquiti': ['ui.com'],
  'unifi': ['ui.com'],
  'aruba': ['arubanetworks.com', 'hpe.com'],
  'hpe': ['hpe.com', 'arubanetworks.com'],
  'ruckus': ['ruckusnetworks.com', 'commscope.com'],
  'commscope': ['commscope.com', 'ruckusnetworks.com'],
  'fortinet': ['fortinet.com'],
  'sophos': ['sophos.com'],
  'zyxel': ['zyxel.com'],
  'tenda': ['tenda.com', 'tendacn.com'],
  'glinet': ['gl-inet.com'],
  'synology': ['synology.com'],
  'keenetic': ['keenetic.com'],
  'teltonika': ['teltonika-networks.com'],
  'grandstream': ['grandstream.com'],
  'ruijie': ['ruijienetworks.com', 'reyee.com'],
  'reyee': ['reyee.com', 'ruijienetworks.com'],
  'cambium': ['cambiumnetworks.com'],
  'engenius': ['engeniustech.com'],
  'edimax': ['edimax.com'],
  'totolink': ['totolink.net'],
  'trendnet': ['trendnet.com'],
  'qnap': ['qnap.com'],
  'sonicwall': ['sonicwall.com'],
  'watchguard': ['watchguard.com'],
  'checkpoint': ['checkpoint.com'],
  'peplink': ['peplink.com'],
  'cudy': ['cudy.com'],
  'alta': ['alta.inc'],
  'altalabs': ['alta.inc'],
};

String _brandKey(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Oficjalne domeny producenta rozpoznanego modelu. Pusta lista, gdy
/// producenta nie da się ustalić — wtedy nie pokazujemy żadnych linków
/// pośrednich, tylko komunikat o braku specyfikacji producenta.
List<String> manufacturerDomainsFor({
  String manufacturer = '',
  String model = '',
}) {
  final direct = manufacturerDomainsByBrand[_brandKey(manufacturer)];
  if (direct != null) return direct;
  final known = matchHardware('$manufacturer $model');
  if (known != null) {
    final byKnown = manufacturerDomainsByBrand[_brandKey(known.manufacturer)];
    if (byKnown != null) return byKnown;
  }
  final inferred = matchManufacturer('$manufacturer $model');
  if (inferred != null) {
    final byInferred = manufacturerDomainsByBrand[_brandKey(inferred)];
    if (byInferred != null) return byInferred;
  }
  // Marka wpisana w nazwie modelu, np. „Cisco RV340”.
  final modelKey = _brandKey(model);
  for (final entry in manufacturerDomainsByBrand.entries) {
    if (entry.key.length >= 4 && modelKey.startsWith(entry.key)) {
      return entry.value;
    }
  }
  return const [];
}

class OnlineSpec {
  const OnlineSpec({
    required this.manufacturer,
    required this.model,
    required this.sourceUrl,
    required this.sourceName,
    required this.fetchedAt,
    this.fields = const {},
    this.links = const [],
    this.searchDiagnostic = '',
  });

  final String manufacturer;
  final String model;
  final String sourceUrl;
  final String sourceName;
  final String fetchedAt;

  /// Odczytane pola, np. {'Generacja WiFi': 'WiFi 6', 'Porty': '...'}.
  final Map<String, String> fields;

  /// Znalezione linki do producenta (gdy parsowanie się nie udało).
  final List<String> links;

  /// Diagnostyka wyszukiwania: zapytanie, wyszukiwarka, wybrana strona
  /// producenta albo powód odrzucenia. Kopiowalna z ekranu Sprzęt.
  final String searchDiagnostic;

  bool get hasFields => fields.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'manufacturer': manufacturer,
    'model': model,
    'sourceUrl': sourceUrl,
    'sourceName': sourceName,
    'fetchedAt': fetchedAt,
    'fields': fields,
    'links': links,
    'searchDiagnostic': searchDiagnostic,
  };

  factory OnlineSpec.fromJson(Map<String, dynamic> j) => OnlineSpec(
    manufacturer: j['manufacturer'] as String? ?? '',
    model: j['model'] as String? ?? '',
    sourceUrl: j['sourceUrl'] as String? ?? '',
    sourceName: j['sourceName'] as String? ?? '',
    fetchedAt: j['fetchedAt'] as String? ?? '',
    fields: (j['fields'] as Map<String, dynamic>? ?? const {}).map(
      (k, v) => MapEntry(k, v.toString()),
    ),
    links: (j['links'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(),
    searchDiagnostic: j['searchDiagnostic'] as String? ?? '',
  );
}

/// Wynik pobrania specyfikacji online: zawsze z komunikatem dla montera.
/// Żadnego cichego „nic się nie dzieje” po kliknięciu Pobierz.
class OnlineSpecResult {
  const OnlineSpecResult({
    this.spec,
    required this.message,
    this.links = const [],
    this.diagnostic = '',
  });
  final OnlineSpec? spec;
  final String message;
  final List<String> links;

  /// Zapytanie, wyszukiwarka i powód wyboru/odrzucenia strony.
  final String diagnostic;
  bool get ok => spec != null;
}

/// Pobieranie tekstu strony; wstrzykiwane w testach ścieżki błędu.
typedef OnlineTextFetcher = Future<String?> Function(Uri uri);

String onlineSpecCacheKey(String manufacturer, String model) {
  final norm = '$manufacturer $model'.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]'),
    '',
  );
  return 'onlineSpecV3:$norm';
}

bool isManufacturerUrl(
  String url, {
  String manufacturer = '',
  String model = '',
}) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  if (host.isEmpty) return false;
  final specific = manufacturerDomainsFor(
    manufacturer: manufacturer,
    model: model,
  );
  final domains = (manufacturer.isEmpty && model.isEmpty)
      ? manufacturerDomains
      : specific;
  if (domains.isEmpty) return false;
  return domains.any((d) => host == d || host.endsWith('.$d'));
}

String _normModel(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Ogólne strony producenta (pobieranie, kategorie, porównania, listy
/// produktów) nie są stroną specyfikacji konkretnego modelu.
bool isGenericManufacturerPage(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return true;
  final path = uri.path.toLowerCase();
  const generic = [
    '/support/download',
    '/support/',
    '/download',
    '/compare',
    '/comparison',
    '/category',
    '/categories',
    '/products',
    '/product-list',
    '/all-products',
    '/search',
  ];
  if (generic.any(path.contains)) return true;
  // Sama strona główna / sekcja bez modelu w ścieżce.
  final segments = path.split('/').where((e) => e.isNotEmpty).toList();
  return segments.length <= 1;
}

/// Czy strona dotyczy dokładnie rozpoznanego modelu: nazwa modelu musi
/// wystąpić w tytule albo adresie strony. Ogólna strona „Do pobrania”
/// z menu innych produktów tego warunku nie spełnia.
bool pageMatchesModel({
  required String url,
  required String title,
  required String manufacturer,
  required String model,
}) {
  if (isGenericManufacturerPage(url)) return false;
  final modelNorm = _normModel(model);
  if (modelNorm.length < 3) return false;
  final titleNorm = _normModel(title);
  final urlNorm = _normModel(Uri.tryParse(url)?.path ?? url);
  if (titleNorm.contains(modelNorm) || urlNorm.contains(modelNorm)) {
    return true;
  }
  // Tokeny znaczące modelu (z cyfrą albo dłuższe niż 3 znaki, bez marki):
  // wszystkie muszą być w tytule/adresie, np. „Deco M4” -> deco + m4.
  final brandNorm = _normModel(manufacturer);
  final tokens = model
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((t) => t.isNotEmpty && _normModel(t) != brandNorm)
      .where((t) => t.length >= 3 || RegExp(r'[0-9]').hasMatch(t))
      .toList();
  if (tokens.isEmpty) return false;
  final haystack = '$titleNorm $urlNorm';
  return tokens.every((t) => haystack.contains(_normModel(t)));
}

bool _hasBreadcrumb(String v) => v.contains('>') || v.contains('›');

/// Walidacja formatu pól specyfikacji online. Pole, które nie wygląda
/// jak wartość specyfikacji (nazwa innego modelu, ścieżka menu),
/// jest odrzucane, a nie pokazywane monterowi.
Map<String, String> validateSpecFields(
  Map<String, String> fields, {
  String manufacturer = '',
  String model = '',
}) {
  final out = <String, String>{};
  final known = matchHardware('$manufacturer $model');
  for (final e in fields.entries) {
    final key = e.key;
    final value = e.value.trim();
    if (value.isEmpty || value.length > 220 || _hasBreadcrumb(value)) {
      continue;
    }
    final lower = value.toLowerCase();
    var ok = false;
    switch (key) {
      case 'Generacja WiFi':
        ok = RegExp(r'^WiFi (4|5|6E|6|7)$').hasMatch(value);
        // Generacja sprzeczna z bazą offline dla tego modelu = śmietnik
        // z menu producenta (np. WiFi 7 dla Deco M4).
        if (ok && known != null && known.wifiGeneration != value) {
          ok = false;
        }
      case 'Pasma i prędkości':
        ok =
            RegExp(
              r'(2[.,]4|5|6)\s*GHz',
              caseSensitive: false,
            ).hasMatch(value) &&
            RegExp(
              r'\d+\s*(Mb/s|Mbps|Gb/s|Gbps)',
              caseSensitive: false,
            ).hasMatch(value);
      case 'Porty':
      case 'Porty LAN':
      case 'Porty WAN':
        ok =
            RegExp(r'\d').hasMatch(value) &&
            RegExp(
              r'(LAN|WAN|Ethernet|Gb/s|Gbps|Mb/s|Mbps|port)',
              caseSensitive: false,
            ).hasMatch(value);
      case 'PoE':
        // Tylko tak/nie/brak/standard; nazwa produktu (Deco X50-PoE)
        // nie jest wartością PoE.
        ok =
            !RegExp(
              r'\b(deco|archer|orbi|nighthawk|zenwifi)\b',
              caseSensitive: false,
            ).hasMatch(value) &&
            (RegExp(
                  r'^(poe\s*:\s*)?(brak|nie|tak|yes|no)\b',
                  caseSensitive: false,
                ).hasMatch(lower) ||
                RegExp(
                  r'802\.3(a[ft]|bt)',
                  caseSensitive: false,
                ).hasMatch(value) ||
                RegExp(
                  r'(pasywn|passive)',
                  caseSensitive: false,
                ).hasMatch(value));
      case 'Zasilanie':
        ok = RegExp(r'\d+\s*(V|A|W)\b', caseSensitive: false).hasMatch(value);
      case 'Wymiary':
        ok = RegExp(r'\d+\s*[×x]\s*\d+', caseSensitive: false).hasMatch(value);
      case 'Oprogramowanie':
        ok =
            !RegExp(
              r'^(menu|support|download|pobierz|strona główna)\b',
              caseSensitive: false,
            ).hasMatch(lower) &&
            RegExp(
              r'(firmware|oprogramowan|system operacyjny|routeros|asuswrt|openwrt|luci|sfos|fortios|pan-os|wersja|version|v?\d+\.\d+)',
              caseSensitive: false,
            ).hasMatch(value);
      case 'Domyślny adres panelu':
        ok = RegExp(
          r'(\b\d{1,3}(\.\d{1,3}){3}\b|[a-z0-9-]+\.(local|net|com|lan)\b)',
          caseSensitive: false,
        ).hasMatch(value);
      default:
        ok = false;
    }
    if (ok) out[key] = value;
  }
  return out;
}

/// Czyści zapisany cache specyfikacji online po aktualizacji aplikacji.
/// Zwraca null, gdy cache pochodzi z ogólnej strony producenta albo po
/// walidacji nie zostaje nic wiarygodnego — taki cache ma zniknąć.
OnlineSpec? validatedOnlineSpec(OnlineSpec spec) {
  final links = spec.links
      .where(
        (l) =>
            isManufacturerUrl(
              l,
              manufacturer: spec.manufacturer,
              model: spec.model,
            ) &&
            !isGenericManufacturerPage(l),
      )
      .toList();
  if (spec.hasFields &&
      (!isManufacturerUrl(
            spec.sourceUrl,
            manufacturer: spec.manufacturer,
            model: spec.model,
          ) ||
          !pageMatchesModel(
            url: spec.sourceUrl,
            title: spec.sourceName,
            manufacturer: spec.manufacturer,
            model: spec.model,
          ))) {
    return links.isEmpty
        ? null
        : OnlineSpec(
            manufacturer: spec.manufacturer,
            model: spec.model,
            sourceUrl: links.first,
            sourceName: Uri.tryParse(links.first)?.host ?? links.first,
            fetchedAt: spec.fetchedAt,
            links: links,
            searchDiagnostic: spec.searchDiagnostic,
          );
  }
  final fields = validateSpecFields(
    spec.fields,
    manufacturer: spec.manufacturer,
    model: spec.model,
  );
  if (fields.isEmpty && links.isEmpty) return null;
  return OnlineSpec(
    manufacturer: spec.manufacturer,
    model: spec.model,
    sourceUrl: isGenericManufacturerPage(spec.sourceUrl) && links.isNotEmpty
        ? links.first
        : spec.sourceUrl,
    sourceName: spec.sourceName,
    fetchedAt: spec.fetchedAt,
    fields: fields,
    links: links,
    searchDiagnostic: spec.searchDiagnostic,
  );
}

/// Wyciąga linki wyników z HTML wyszukiwarki (DuckDuckGo html / Bing).
/// Preferuje domeny producentów i strony wyglądające na specyfikację.
List<String> extractSearchLinks(
  String html, {
  String model = '',
  String manufacturer = '',
}) {
  final urls = <String>{};
  final hrefRe = RegExp(r'href="([^"]+)"', caseSensitive: false);
  for (final m in hrefRe.allMatches(html)) {
    var href = m.group(1)!.replaceAll('&amp;', '&');
    if (href.startsWith('//')) href = 'https:$href';
    // DuckDuckGo: //duckduckgo.com/l/?uddg=<urlencoded>
    final uddg = RegExp(r'[?&]uddg=([^&]+)').firstMatch(href);
    if (uddg != null) {
      href = Uri.decodeComponent(uddg.group(1)!);
    }
    // Google: /url?q=<urlencoded>&sa=... oraz google.com/url?q=...
    final googleQ = RegExp(r'(?:^|/)url\?q=([^&]+)').firstMatch(href);
    if (googleQ != null) {
      href = Uri.decodeComponent(googleQ.group(1)!);
    }
    // Bing: /ck/a?...&u=a1<base64url adresu>
    final bingU = RegExp(r'[?&]u=a1([^&]+)').firstMatch(href);
    if (bingU != null) {
      try {
        var b64 = Uri.decodeComponent(bingU.group(1)!);
        b64 = b64.padRight((b64.length + 3) ~/ 4 * 4, '=');
        href = utf8.decode(base64Url.decode(b64));
      } catch (_) {
        continue;
      }
    }
    if (!href.startsWith('http')) continue;
    final host = Uri.tryParse(href)?.host.toLowerCase() ?? '';
    if (host.contains('duckduckgo.') ||
        host.contains('bing.') ||
        host.contains('microsoft.') ||
        host.contains('google.')) {
      continue;
    }
    // Tylko oficjalna domena producenta tego modelu. Wikipedia, sklepy,
    // porównywarki, fora i recenzje nie są źródłem ani linkiem.
    if (!isManufacturerUrl(href, manufacturer: manufacturer, model: model)) {
      continue;
    }
    urls.add(href);
  }
  final list = urls.toList();
  int score(String u) {
    var s = 0;
    if (isManufacturerUrl(u, manufacturer: manufacturer, model: model)) {
      s += 100;
    }
    final lower = u.toLowerCase();
    if (lower.contains('spec')) s += 20;
    if (lower.contains('product')) s += 10;
    if (model.isNotEmpty && _normModel(u).contains(_normModel(model))) {
      s += 50;
    }
    // Strona innego, podobnego modelu nie wygrywa z dokładnym modelem.
    if (model.isNotEmpty &&
        !pageMatchesModel(
          url: u,
          title: '',
          manufacturer: manufacturer,
          model: model,
        )) {
      s -= 40;
    }
    if (isGenericManufacturerPage(u)) s -= 80;
    if (lower.endsWith('.pdf')) s -= 30;
    return s;
  }

  list.sort((a, b) => score(b).compareTo(score(a)));
  return list;
}

String _stripHtml(String html) {
  var text = html
      .replaceAll(
        RegExp(
          r'<script[^>]*>.*?</script>',
          dotAll: true,
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(
        RegExp(r'<style[^>]*>.*?</style>', dotAll: true, caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'<[^>]+>'), '\n')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  final lines = text
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.length >= 3)
      .toList();
  return lines.join('\n');
}

String? _firstLine(String text, List<RegExp> patterns, {int maxLen = 160}) {
  final lines = text.split('\n');
  // Wzorce w kolejności priorytetu: najpierw dokładniejsze.
  for (final p in patterns) {
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.length > maxLen) continue;
      if (p.hasMatch(line)) {
        // Tabele specyfikacji: etykieta i wartość bywają w osobnych
        // komórkach, czyli po usunięciu tagów w osobnych liniach.
        if (!RegExp(r'\d').hasMatch(line) && i + 1 < lines.length) {
          return '$line: ${lines[i + 1]}';
        }
        return line;
      }
    }
  }
  return null;
}

/// Parsuje stronę specyfikacji producenta do czytelnych pól.
/// Zwraca tylko pola faktycznie znalezione na stronie.
Map<String, String> parseSpecPage(
  String html, {
  String manufacturer = '',
  String model = '',
  String sourceUrl = '',
}) {
  if (sourceUrl.isNotEmpty &&
      !isManufacturerUrl(sourceUrl, manufacturer: manufacturer, model: model)) {
    return const {};
  }
  // Strona musi dotyczyć dokładnie tego modelu; ogólna strona
  // producenta z menu innych produktów nie daje specyfikacji.
  if (model.isNotEmpty &&
      !pageMatchesModel(
        url: sourceUrl,
        title: pageTitle(html),
        manufacturer: manufacturer,
        model: model,
      )) {
    return const {};
  }
  final text = _stripHtml(html);
  final fields = <String, String>{};

  final gen = RegExp(
    r'wi-?fi\s*(7|6e|6|5|4)\b|802\.11\s*(be|ax|ac|n)\b',
    caseSensitive: false,
  ).firstMatch(text);
  if (gen != null) {
    final g = (gen.group(1) ?? gen.group(2) ?? '').toLowerCase();
    final label = switch (g) {
      '7' || 'be' => 'WiFi 7',
      '6e' => 'WiFi 6E',
      '6' || 'ax' => 'WiFi 6',
      '5' || 'ac' => 'WiFi 5',
      '4' || 'n' => 'WiFi 4',
      _ => null,
    };
    if (label != null) fields['Generacja WiFi'] = label;
  }

  final bands = _firstLine(text, [
    RegExp(r'2[.,]4\s*GHz.*(Mb/s|Mbps)', caseSensitive: false),
    RegExp(r'\b(AX|BE|AC)\d{3,5}\b'),
  ]);
  if (bands != null) fields['Pasma i prędkości'] = bands;

  // Porty: zbieramy wszystkie linie o LAN/WAN/Ethernet, bo producent
  // często podaje LAN i WAN w osobnych wierszach tabeli. Z tego
  // wyliczamy ilość i prędkość osobno dla LAN i WAN.
  final portLines = <String>{};
  final textLines = text.split('\n');
  for (var i = 0; i < textLines.length; i++) {
    final line = textLines[i];
    if (line.length > 180) continue;
    final l = line.toLowerCase();
    final aboutPorts = RegExp(
      r'(ethernet ports|porty ethernet|interfejsy|interfaces)',
    ).hasMatch(l);
    final portValue = RegExp(
      r'(\d+\s*[×x]\s*)?(lan|wan|ethernet).*(gb/s|gbps|mb/s|mbps|gigabit|10/100|port)',
      caseSensitive: false,
    ).hasMatch(line);
    if (portValue) portLines.add(line);
    if (aboutPorts) {
      // Wartość bywa w następnych komórkach tabeli.
      for (var j = i + 1; j < textLines.length && j <= i + 3; j++) {
        final next = textLines[j];
        if (RegExp(
          r'(lan|wan|ethernet|gigabit|10/100)',
          caseSensitive: false,
        ).hasMatch(next)) {
          portLines.add(next);
        }
      }
      if (RegExp(r'\d').hasMatch(line)) portLines.add(line);
    }
    if (portLines.length >= 6) break;
  }
  if (portLines.isNotEmpty) {
    final joined = portLines.join(', ');
    fields['Porty'] = joined.length > 220 ? joined.substring(0, 220) : joined;
    final split = splitPorts(joined);
    if (split.lan != 'nie podano') fields['Porty LAN'] = split.lan;
    if (split.wan != 'nie podano') fields['Porty WAN'] = split.wan;
  }

  final poe = _firstLine(text, [
    RegExp(r'\bPoE\b|802\.3(a[ft]|bt)', caseSensitive: false),
  ]);
  if (poe != null) fields['PoE'] = poe;

  final power = _firstLine(text, [
    RegExp(
      r'(zasilanie|power supply|pobór mocy|power consumption)',
      caseSensitive: false,
    ),
  ]);
  if (power != null) fields['Zasilanie'] = power;

  final dims = _firstLine(text, [
    RegExp(r'(wymiary|dimensions).*\d', caseSensitive: false),
    RegExp(r'\d+\s*[×x]\s*\d+\s*[×x]\s*\d+\s*mm'),
  ]);
  if (dims != null) fields['Wymiary'] = dims;

  final firmware = _firstLine(text, [
    RegExp(
      r'(firmware|oprogramowanie|system operacyjny|operating system).*(v?\d+\.\d+|routeros|asuswrt|openwrt|luci|sfos|fortios)',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(RouterOS|ASUSWRT|OpenWrt|LuCI|SFOS|FortiOS)\b.*',
      caseSensitive: false,
    ),
  ]);
  if (firmware != null) fields['Oprogramowanie'] = firmware;

  final panel = _firstLine(text, [
    RegExp(
      r'(domyślny adres|default (ip|address|gateway)|adres panelu|panel administracyjny).*\d{1,3}(\.\d{1,3}){3}',
      caseSensitive: false,
    ),
    RegExp(
      r'(tplinkwifi\.net|router\.asus\.com|routerlogin\.net|fritz\.box|192\.168\.\d+\.\d+)',
      caseSensitive: false,
    ),
  ]);
  if (panel != null) fields['Domyślny adres panelu'] = panel;

  return validateSpecFields(fields, manufacturer: manufacturer, model: model);
}

String pageTitle(String html) {
  final m = RegExp(
    r'<title[^>]*>(.*?)</title>',
    dotAll: true,
    caseSensitive: false,
  ).firstMatch(html);
  if (m == null) return '';
  return m.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim();
}

Future<String?> _fetchText(HttpClient client, Uri uri) async {
  try {
    final request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 10));
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120 Mobile Safari/537.36',
    );
    request.headers.set(HttpHeaders.acceptLanguageHeader, 'pl,en;q=0.8');
    final response = await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 400) return null;
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 12))) {
      bytes.addAll(chunk);
      if (bytes.length > 2 * 1024 * 1024) break;
    }
    return utf8.decode(bytes, allowMalformed: true);
  } catch (_) {
    return null;
  }
}

/// Czy odpowiedź wyszukiwarki to blokada/consent, a nie wyniki.
/// Google potrafi zwrócić captcha albo stronę zgody dla zapytania
/// automatycznego; wtedy przechodzimy do wyszukiwarki zapasowej.
bool searchEngineBlocked(String html) {
  final lower = html.toLowerCase();
  return lower.contains('unusual traffic') ||
      lower.contains('before you continue') ||
      lower.contains('consent.google') ||
      lower.contains('/sorry/') ||
      lower.contains('captcha') ||
      lower.contains('are you a robot') ||
      lower.contains('verify you are human');
}

/// Szuka strony producenta dla modelu i pobiera specyfikację.
/// Kolejność jak prosił monter: najpierw wyszukiwarka (Google, zapasowo
/// Bing i DuckDuckGo) z dokładnym modelem w cudzysłowie, a z wyników
/// wybierana jest wyłącznie oficjalna domena producenta i tylko strona
/// dokładnie tego modelu. Wyniki spoza producenta są odrzucane w całości.
/// Zawsze zwraca wynik z komunikatem i diagnostyką wyszukiwania.
Future<OnlineSpecResult> fetchOnlineSpec({
  required String manufacturer,
  required String model,
  void Function(String stage)? onStage,
  OnlineTextFetcher? fetcher,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  Future<String?> fetch(Uri uri) =>
      fetcher != null ? fetcher(uri) : _fetchText(client, uri);
  final diagnostic = <String>[];
  String diag() => diagnostic.join('\n');
  // „Deco M4 (M4R 1.0)” i „Archer C7 v5” szukamy jako Deco M4 / Archer C7:
  // kod węzła i wersja sprzętowa nie są częścią nazwy handlowej modelu.
  final effectiveModel = model
      .replaceAll(RegExp(r'\([^)]*\)'), '')
      .replaceAll(
        RegExp(
          r'\b(v|ver\.?|rev\.?|version)\s*[0-9a-z.]+$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  final searchModel = effectiveModel.isEmpty ? model : effectiveModel;
  try {
    final name = [
      manufacturer,
      searchModel,
    ].where((e) => e.trim().isNotEmpty).join(' ');
    if (name.isEmpty) {
      return const OnlineSpecResult(
        message: 'Nie znam producenta ani modelu, więc nie wiem, czego szukać online. Wpisz model ręcznie albo zrób zdjęcie tabliczki.',
        diagnostic: 'Brak producenta i modelu, wyszukiwania nie uruchomiono.',
      );
    }
    final domains = manufacturerDomainsFor(
      manufacturer: manufacturer,
      model: searchModel,
    );
    if (domains.isEmpty) {
      return OnlineSpecResult(
        message:
            'Nie znaleziono specyfikacji na stronie producenta dla „$name”, '
            'bo nie znam oficjalnej domeny producenta tego modelu. '
            'Nie pokazuję linków pośrednich (Wikipedia, sklepy, recenzje). '
            'Wpisz producenta z tabliczki albo zapisz model ręcznie.',
        diagnostic:
            'Model: $name\nNie znam oficjalnej domeny producenta, '
            'wyszukiwania nie uruchomiono.',
      );
    }
    diagnostic.add('Model: $name');
    diagnostic.add('Oficjalna domena producenta: ${domains.join(', ')}');
    onStage?.call('Szukam „$name” w wyszukiwarce, potem strona producenta…');
    // Najpierw zwykłe zapytanie z dokładnym modelem, potem site: domeny
    // producenta. W obu przypadkach z wyników zostaje tylko producent.
    final queries = <String>[
      '"$name" specyfikacja',
      for (final domain in domains.take(2))
        'site:$domain "$name" specyfikacja dane techniczne',
      for (final domain in domains.take(2))
        'site:$domain "$searchModel" specifications',
    ];
    final engines = <(String, Uri Function(String))>[
      (
        'Google',
        (q) => Uri.parse(
          'https://www.google.com/search?q=${Uri.encodeQueryComponent(q)}&hl=pl',
        ),
      ),
      (
        'Bing',
        (q) => Uri.parse(
          'https://www.bing.com/search?q=${Uri.encodeQueryComponent(q)}',
        ),
      ),
      (
        'DuckDuckGo',
        (q) => Uri.parse(
          'https://html.duckduckgo.com/html/?q=${Uri.encodeQueryComponent(q)}',
        ),
      ),
    ];
    var links = <String>[];
    var anySearchAnswered = false;
    bool hasExactCandidate() => links.any(
      (l) =>
          isManufacturerUrl(l, manufacturer: manufacturer, model: model) &&
          !isGenericManufacturerPage(l) &&
          pageMatchesModel(
            url: l,
            title: '',
            manufacturer: manufacturer,
            model: searchModel,
          ),
    );
    for (final q in queries) {
      diagnostic.add('Zapytanie: $q');
      for (final (engineName, buildUrl) in engines) {
        final html = await fetch(buildUrl(q));
        if (html == null || html.isEmpty) {
          diagnostic.add('$engineName: brak odpowiedzi');
          continue;
        }
        if (searchEngineBlocked(html)) {
          diagnostic.add(
            '$engineName: zablokował zapytanie automatyczne, '
            'przechodzę do wyszukiwarki zapasowej',
          );
          continue;
        }
        anySearchAnswered = true;
        final found = extractSearchLinks(
          html,
          model: searchModel,
          manufacturer: manufacturer,
        );
        diagnostic.add(
          '$engineName: odpowiedział, stron producenta w wynikach: '
          '${found.length} (wyniki spoza producenta odrzucone)',
        );
        for (final l in found) {
          if (!links.contains(l)) links.add(l);
        }
        if (hasExactCandidate()) break;
      }
      if (hasExactCandidate()) break;
    }
    final supportUrl = 'https://${domains.first}/';
    if (links.isEmpty) {
      diagnostic.add('Wybrana strona producenta: brak');
      return OnlineSpecResult(
        message: anySearchAnswered
            ? 'Nie znaleziono specyfikacji na stronie producenta dla „$name”. '
                  'Wyszukiwarka nie dała strony producenta dla dokładnie tego '
                  'modelu, a linków pośrednich nie pokazuję. Sprawdź zapis '
                  'modelu z tabliczki albo otwórz oficjalną stronę producenta poniżej.'
            : 'Nie udało się połączyć z wyszukiwarką (Google, Bing ani '
                  'DuckDuckGo nie odpowiedziały). Sprawdź, czy telefon ma '
                  'internet w tej sieci, i spróbuj ponownie. Baza offline działa dalej.',
        links: anySearchAnswered ? [supportUrl] : const [],
        diagnostic: diag(),
      );
    }

    // Kandydaci: tylko producent, tylko strona dokładnie tego modelu
    // (model w adresie strony). Strona podobnego modelu jest odrzucana,
    // nie pokazywana jako wynik dla wpisanego modelu.
    final candidates = links
        .where(
          (l) =>
              isManufacturerUrl(l, manufacturer: manufacturer, model: model) &&
              !isGenericManufacturerPage(l) &&
              pageMatchesModel(
                url: l,
                title: '',
                manufacturer: manufacturer,
                model: searchModel,
              ),
        )
        .take(4)
        .toList();
    final rejected = links.where((l) => !candidates.contains(l)).toList();
    for (final l in rejected.take(6)) {
      diagnostic.add(
        'Odrzucono stronę producenta nie dla dokładnie tego modelu '
        'albo ogólną: $l',
      );
    }
    if (candidates.isEmpty) {
      diagnostic.add(
        'Wybrana strona producenta: brak dla dokładnie tego modelu',
      );
      return OnlineSpecResult(
        spec: OnlineSpec(
          manufacturer: manufacturer,
          model: searchModel,
          sourceUrl: supportUrl,
          sourceName: Uri.parse(supportUrl).host,
          fetchedAt: DateTime.now().toIso8601String().substring(0, 10),
          links: [supportUrl],
          searchDiagnostic: diag(),
        ),
        message:
            'Nie znaleziono specyfikacji na stronie producenta dla dokładnie '
            'modelu „$name”. Nie zamieniam go na podobny model i nie pokazuję '
            'linków pośrednich. Poniżej tylko oficjalna strona producenta.',
        links: [supportUrl],
        diagnostic: diag(),
      );
    }

    OnlineSpec? best;
    var anyPageAnswered = false;
    final exactLinks = <String>[];
    for (final link in candidates) {
      onStage?.call('Pobieram stronę producenta: ${Uri.parse(link).host}…');
      final html = await fetch(Uri.parse(link));
      if (html == null) {
        diagnostic.add('Strona producenta nie odpowiada: $link');
        continue;
      }
      anyPageAnswered = true;
      // Tytuł strony też musi dotyczyć dokładnie tego modelu.
      if (!pageMatchesModel(
        url: link,
        title: pageTitle(html),
        manufacturer: manufacturer,
        model: searchModel,
      )) {
        diagnostic.add(
          'Odrzucono stronę producenta, tytuł nie dotyczy dokładnie '
          'modelu „$searchModel”: $link',
        );
        continue;
      }
      exactLinks.add(link);
      diagnostic.add('Wybrana strona producenta: $link');
      final fields = parseSpecPage(
        html,
        manufacturer: manufacturer,
        model: searchModel,
        sourceUrl: link,
      );
      final host = Uri.parse(link).host;
      final spec = OnlineSpec(
        manufacturer: manufacturer,
        model: searchModel,
        sourceUrl: link,
        sourceName: pageTitle(html).isNotEmpty ? pageTitle(html) : host,
        fetchedAt: DateTime.now().toIso8601String().substring(0, 10),
        fields: fields,
        links: exactLinks,
        searchDiagnostic: diag(),
      );
      if (fields.length >= 2) {
        return OnlineSpecResult(
          spec: spec,
          message: 'Pobrano specyfikację ze strony producenta.',
          links: exactLinks,
          diagnostic: diag(),
        );
      }
      if (best == null || (best.fields.isEmpty && fields.isNotEmpty)) {
        best = spec;
      }
    }
    if (best == null) {
      diagnostic.add('Wybrana strona producenta: brak po walidacji tytułu');
      return OnlineSpecResult(
        spec: OnlineSpec(
          manufacturer: manufacturer,
          model: searchModel,
          sourceUrl: supportUrl,
          sourceName: Uri.parse(supportUrl).host,
          fetchedAt: DateTime.now().toIso8601String().substring(0, 10),
          links: [supportUrl],
          searchDiagnostic: diag(),
        ),
        message: anyPageAnswered
            ? 'Nie znaleziono specyfikacji na stronie producenta dla dokładnie '
                  'modelu „$name” (znalezione strony dotyczyły innego modelu '
                  'albo były ogólne). Nie pokazuję linków pośrednich.'
            : 'Strony producenta nie odpowiadają. Sprawdź internet i spróbuj '
                  'ponownie; poniżej tylko oficjalna strona producenta.',
        links: [supportUrl],
        diagnostic: diag(),
      );
    }
    return OnlineSpecResult(
      spec: best,
      message:
          'Nie znaleziono specyfikacji na stronie producenta dla „$name” w formie '
          'do automatycznego odczytu (walidacja odrzuca ogólne strony i pola '
          'o złym formacie). Otwórz stronę producenta dla tego modelu poniżej.',
      links: exactLinks,
      diagnostic: diag(),
    );
  } catch (e) {
    diagnostic.add('Błąd pobierania: $e');
    return OnlineSpecResult(
      message:
          'Pobieranie specyfikacji nie powiodło się: $e. Sprawdź internet i spróbuj ponownie. Baza offline działa dalej.',
      diagnostic: diag(),
    );
  } finally {
    client.close(force: true);
  }
}

/// Zamienia pobraną specyfikację online na wpis lokalnej bazy
/// użytkownika. Wymaga producenta, modelu i choć jednego pola
/// specyfikacji; pola brakujące zostają „brak danych”, nie zgadywane.
HardwareSpec? hardwareSpecFromOnlineSpec(
  OnlineSpec spec, {
  String? addedAt,
  HardwareSpec? fallback,
}) {
  final manufacturer = spec.manufacturer.trim();
  final model = spec.model.trim();
  final fields = validateSpecFields(
    spec.fields,
    manufacturer: manufacturer,
    model: model,
  );
  if (manufacturer.isEmpty || model.isEmpty) return null;
  if (!isManufacturerUrl(
    spec.sourceUrl,
    manufacturer: manufacturer,
    model: model,
  )) {
    return null;
  }
  String field(String key, [String? fallbackValue]) =>
      fields[key] ??
      ((fallbackValue != null && fallbackValue.isNotEmpty)
          ? fallbackValue
          : 'brak danych');
  final date = addedAt ?? spec.fetchedAt;
  return HardwareSpec(
    manufacturer: manufacturer,
    model: model,
    wifiGeneration: field('Generacja WiFi', fallback?.wifiGeneration),
    bandsAndSpeeds: field('Pasma i prędkości', fallback?.bandsAndSpeeds),
    ports:
        fields['Porty'] ??
        ((fields['Porty LAN'] != null || fields['Porty WAN'] != null)
            ? [
                if (fields['Porty LAN'] != null) '${fields['Porty LAN']} LAN',
                if (fields['Porty WAN'] != null) '${fields['Porty WAN']} WAN',
              ].join(', ')
            : field('Porty', fallback?.ports)),
    poe: fields['PoE'] ?? fallback?.poe,
    power: fields['Zasilanie'] ?? fallback?.power,
    dimensions: fields['Wymiary'] ?? fallback?.dimensions,
    firmware: fields['Oprogramowanie'] ?? fallback?.firmware,
    userAdded: true,
    addedAt: date,
    sourceNote:
        'dodane przez montera, specyfikacja ze strony producenta, $date',
    defaultPanel: field('Domyślny adres panelu', fallback?.defaultPanel),
    manufacturerUrl: spec.sourceUrl,
  );
}
