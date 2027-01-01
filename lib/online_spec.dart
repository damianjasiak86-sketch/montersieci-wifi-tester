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
    this.pdfUrl = '',
    this.fieldSources = const {},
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

  /// PDF producenta (datasheet/instrukcja), z którego uzupełniono pola.
  /// Pusty, gdy PDF nie znaleziono albo nie dał pól. Tylko domena producenta.
  final String pdfUrl;

  /// Źródło per pole: 'strona producenta' albo 'PDF producenta'.
  final Map<String, String> fieldSources;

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
    'pdfUrl': pdfUrl,
    'fieldSources': fieldSources,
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
    pdfUrl: j['pdfUrl'] as String? ?? '',
    fieldSources: (j['fieldSources'] as Map<String, dynamic>? ?? const {}).map(
      (k, v) => MapEntry(k, v.toString()),
    ),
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

/// Pobieranie bajtów PDF producenta; wstrzykiwane w testach.
typedef OnlineBytesFetcher = Future<List<int>?> Function(Uri uri);

String onlineSpecCacheKey(String manufacturer, String model) {
  final norm = '$manufacturer $model'.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]'),
    '',
  );
  return 'onlineSpecV5:$norm';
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
      case 'Anteny':
        ok = RegExp(
          r'(antena|antenna|dBi|wewnętrzn|zewnętrzn|internal|external)',
          caseSensitive: false,
        ).hasMatch(value);
      case 'Waga':
        ok = RegExp(
          r'\d+(?:[.,]\d+)?\s*(kg|g)\b',
          caseSensitive: false,
        ).hasMatch(value);
      case 'Temperatura pracy':
        ok = RegExp(
          r'-?\d+\s*(°C|℃|C\b)',
          caseSensitive: false,
        ).hasMatch(value);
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
            (!isGenericManufacturerPage(l) || l.toLowerCase().contains('.pdf')),
      )
      .toList();
  final pdfUrl =
      spec.pdfUrl.isNotEmpty &&
          isManufacturerUrl(
            spec.pdfUrl,
            manufacturer: spec.manufacturer,
            model: spec.model,
          )
      ? spec.pdfUrl
      : '';
  if (spec.hasFields &&
      (!isManufacturerUrl(
            spec.sourceUrl,
            manufacturer: spec.manufacturer,
            model: spec.model,
          ) ||
          (!pageMatchesModel(
                url: spec.sourceUrl,
                title: spec.sourceName,
                manufacturer: spec.manufacturer,
                model: spec.model,
              ) &&
              pdfUrl.isEmpty))) {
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
            pdfUrl: pdfUrl,
            fieldSources: spec.fieldSources,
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
    pdfUrl: pdfUrl,
    fieldSources: {
      for (final e in spec.fieldSources.entries)
        if (fields.containsKey(e.key)) e.key: e.value,
    },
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

/// Wyciąga napięcie/zasilanie z tekstu producenta w różnych zapisach:
/// „12V/1.5A”, „12 V ⎓ 1,5 A”, „Power Supply: 100-240V~50/60Hz”,
/// „zasilacz 12V/2A”, „DC 5V/2A”, pobór mocy w W. Zwraca znormalizowaną
/// wartość albo null — bez zgadywania.
String? extractPower(String text) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ');
  String norm(String v) => v
      .replaceAll('⎓', ' ')
      .replaceAll('/', ' / ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(
        RegExp(r'(\d+(?:[.,]\d+)?)\s*V\b', caseSensitive: false),
        (m) => '${m.group(1)} V',
      )
      .replaceAllMapped(
        RegExp(r'(\d+(?:[.,]\d+)?)\s*A\b'),
        (m) => '${m.group(1)} A',
      )
      .replaceAllMapped(
        RegExp(r'(\d+(?:[.,]\d+)?)\s*W\b'),
        (m) => '${m.group(1)} W',
      )
      .trim();

  // Format ASUS techspec, np. ZenWiFi Pro XT12:
  // „AC Input : 110V~240V(50~60Hz)
  //  DC Output : 19 V with max. 2.37 A current /
  //              19.5 V with max. 2.31 A current”.
  final asusAc = RegExp(
    r'AC Input\s*:?\s*(\d{2,3})\s*V?\s*[~\-–]\s*(\d{2,3})\s*V\s*\(?\s*(\d{2})\s*[~\-–/]\s*(\d{2})\s*Hz',
    caseSensitive: false,
  ).firstMatch(flat);
  final asusDc = RegExp(
    r'DC Output\s*:?\s*(\d+(?:[.,]\d+)?)\s*V\s*(?:with\s+)?(?:max\.?\s*)?(\d+(?:[.,]\d+)?)\s*A(?:\s*current)?'
    r'(?:\s*/\s*(\d+(?:[.,]\d+)?)\s*V\s*(?:with\s+)?(?:max\.?\s*)?(\d+(?:[.,]\d+)?)\s*A(?:\s*current)?)?',
    caseSensitive: false,
  ).firstMatch(flat);
  if (asusDc != null) {
    final dc = StringBuffer('DC ${asusDc.group(1)} V / ${asusDc.group(2)} A');
    if (asusDc.group(3) != null && asusDc.group(4) != null) {
      dc.write(' albo ${asusDc.group(3)} V / ${asusDc.group(4)} A');
    }
    if (asusAc != null) {
      return 'AC ${asusAc.group(1)}–${asusAc.group(2)} V '
          '(${asusAc.group(3)}–${asusAc.group(4)} Hz), $dc';
    }
    return dc.toString();
  }

  final dc = RegExp(
    r'(?:zasilacz|power supply|power adapter|adapter|input|wejście|zasilanie|DC|⎓)?'
    r'\s*:?\s*(\d+(?:[.,]\d+)?\s*V\s*(?:⎓|DC|/|,|=|-|–|with|max\.?|current|prąd|\s){0,5}?\d+(?:[.,]\d+)?\s*A)\b',
    caseSensitive: false,
  ).firstMatch(flat);
  final ac = RegExp(
    r'(\d{2,3}\s*[-–~]\s*\d{2,3}\s*V\s*(?:~|AC)?\s*(?:,|;)?\s*\d{2}\s*/\s*\d{2}\s*Hz)',
    caseSensitive: false,
  ).firstMatch(flat);
  final consumption = RegExp(
    r'(?:pobór mocy|power consumption|maksymalny pobór|max(?:imum)? power)'
    r'[^0-9]{0,30}(\d+(?:[.,]\d+)?\s*W)\b',
    caseSensitive: false,
  ).firstMatch(flat);
  final parts = <String>[
    if (dc != null) norm(dc.group(1)!),
    if (ac != null && dc == null) norm(ac.group(1)!),
    if (consumption != null) 'pobór mocy ${norm(consumption.group(1)!)}',
  ];
  if (parts.isNotEmpty) return parts.join(', ');
  final labelled = RegExp(
    r'(?:zasilanie|power supply|power input|input voltage|napięcie zasilania)'
    r'[^0-9]{0,40}(\d+(?:[.,]\d+)?\s*V)\b',
    caseSensitive: false,
  ).firstMatch(flat);
  if (labelled != null) return norm(labelled.group(1)!);
  return null;
}

/// Strony wsparcia/instrukcji producenta dla dokładnego modelu, z których
/// można wyciągnąć linki PDF. Dla ASUS strona techspec ma odpowiednik
/// helpdesk_manual, a instrukcje leżą na dlcdnets.asus.com.
List<String> manufacturerSupportManualUrls({
  required String sourceUrl,
  String manufacturer = '',
  String model = '',
}) {
  final urls = <String>[];
  void add(String u) {
    if (u.isNotEmpty && !urls.contains(u)) urls.add(u);
  }

  final uri = Uri.tryParse(sourceUrl);
  if (uri != null && uri.host.isNotEmpty) {
    final path = uri.path;
    for (final segment in const [
      'techspec',
      'tech-specs',
      'specifications',
      'specification',
    ]) {
      if (path.toLowerCase().contains('/$segment')) {
        add(
          uri
              .replace(
                path: path.replaceAll(
                  RegExp('/$segment/?', caseSensitive: false),
                  '/helpdesk_manual/',
                ),
                query: null,
              )
              .toString(),
        );
        add(
          uri
              .replace(
                path: path.replaceAll(
                  RegExp('/$segment/?', caseSensitive: false),
                  '/helpdesk_download/',
                ),
                query: null,
              )
              .toString(),
        );
      }
    }
  }
  final brand = _brandKey(manufacturer);
  if (brand == 'asus' && model.trim().isNotEmpty) {
    var m = model.trim();
    if (m.toLowerCase().startsWith('asus ')) m = m.substring(5).trim();
    final encoded = Uri.encodeComponent(m.toLowerCase());
    add('https://www.asus.com/supportonly/$encoded/helpdesk_manual/');
    add('https://www.asus.com/pl/supportonly/$encoded/helpdesk_manual/');
  }
  return urls
      .where(
        (u) => isManufacturerUrl(u, manufacturer: manufacturer, model: model),
      )
      .toList();
}

/// Linki do PDF producenta ze strony produktu: datasheet, dane
/// techniczne, specyfikacja, instrukcja. Wyłącznie domena producenta
/// tego modelu; PDF innego modelu i źródła pośrednie są odrzucane.
List<String> extractManufacturerPdfLinks(
  String html, {
  required String baseUrl,
  String manufacturer = '',
  String model = '',
}) {
  final base = Uri.tryParse(baseUrl);
  final found = <String, int>{};
  final hrefRe = RegExp(
    r'''href\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  for (final m in hrefRe.allMatches(html)) {
    var href = m.group(1)!.replaceAll('&amp;', '&').trim();
    if (href.isEmpty || href.startsWith('#') || href.startsWith('mailto:')) {
      continue;
    }
    final uri = base == null ? Uri.tryParse(href) : base.resolve(href);
    if (uri == null) continue;
    final url = uri.toString();
    final lower = url.toLowerCase();
    if (!lower.contains('.pdf')) continue;
    if (!isManufacturerUrl(url, manufacturer: manufacturer, model: model)) {
      continue;
    }
    final start = m.start > 120 ? m.start - 120 : 0;
    final end = m.end + 160 < html.length ? m.end + 160 : html.length;
    final around = _stripHtml(html.substring(start, end)).toLowerCase();
    var score = 0;
    if (RegExp(r'datasheet|data-sheet|dane techniczne|specyfikac|specification')
        .hasMatch('$lower $around')) {
      score += 60;
    }
    if (RegExp(r'manual|instrukcj|user guide|quick installation|qig|przewodnik')
        .hasMatch('$lower $around')) {
      score += 40;
    }
    if (RegExp(r'firmware|release.?notes|changelog|gpl|license|warranty|certif')
        .hasMatch(lower)) {
      score -= 80;
    }
    if (model.isNotEmpty && _normModel(url).contains(_normModel(model))) {
      score += 50;
    } else if (model.isNotEmpty &&
        !pageMatchesModel(
          url: url,
          title: around,
          manufacturer: manufacturer,
          model: model,
        )) {
      score -= 10;
    }
    found[url] = score;
  }
  final list = found.keys.toList()
    ..sort((a, b) => (found[b] ?? 0).compareTo(found[a] ?? 0));
  return list.where((u) => (found[u] ?? 0) > -50).toList();
}

/// Czy PDF dotyczy dokładnie tego modelu: model w adresie albo w tekście
/// dokumentu. PDF innego modelu jest odrzucany.
bool pdfMatchesModel({
  required String url,
  required String text,
  required String manufacturer,
  required String model,
}) {
  if (!isManufacturerUrl(url, manufacturer: manufacturer, model: model)) {
    return false;
  }
  if (pageMatchesModel(
    url: url,
    title: '',
    manufacturer: manufacturer,
    model: model,
  )) {
    return true;
  }
  final modelNorm = _normModel(model);
  if (modelNorm.length < 3) return false;
  final textNorm = _normModel(text);
  if (textNorm.contains(modelNorm)) return true;
  final brandNorm = _normModel(manufacturer);
  final tokens = model
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((t) => t.isNotEmpty && _normModel(t) != brandNorm)
      .where((t) => t.length >= 3 || RegExp(r'[0-9]').hasMatch(t))
      .toList();
  return tokens.isNotEmpty &&
      tokens.every((t) => textNorm.contains(_normModel(t)));
}

String _decodePdfLiteral(String raw) {
  final out = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    final c = raw[i];
    if (c == r'\' && i + 1 < raw.length) {
      final n = raw[++i];
      switch (n) {
        case 'n':
        case 'r':
          out.write('\n');
        case '(':
        case ')':
        case r'\':
          out.write(n);
        default:
          if (RegExp(r'[0-7]').hasMatch(n)) {
            var oct = n;
            while (oct.length < 3 &&
                i + 1 < raw.length &&
                RegExp(r'[0-7]').hasMatch(raw[i + 1])) {
              oct += raw[++i];
            }
            out.writeCharCode(int.parse(oct, radix: 8));
          } else {
            out.write(n);
          }
      }
    } else {
      out.write(c);
    }
  }
  return out.toString();
}

String _decodePdfHex(String hex) {
  final clean = hex.replaceAll(RegExp(r'\s+'), '');
  final bytes = <int>[];
  for (var i = 0; i + 1 < clean.length; i += 2) {
    final v = int.tryParse(clean.substring(i, i + 2), radix: 16);
    if (v != null) bytes.add(v);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    final units = <int>[];
    for (var i = 2; i + 1 < bytes.length; i += 2) {
      units.add((bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(units);
  }
  if (bytes.length >= 4 && bytes[0] == 0 && bytes[2] == 0) {
    final units = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      units.add((bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(units);
  }
  return latin1.decode(bytes, allowInvalid: true);
}

/// Wyciąga tekst z PDF na telefonie, bez zewnętrznej biblioteki:
/// strumienie FlateDecode są rozpakowywane zlib, a napisy Tj/TJ
/// (literalne i hex) łączone w linie. PDF skanowany jako obraz albo
/// z niestandardowym kodowaniem fontu może nie dać tekstu — wtedy
/// zwracamy pusty tekst i aplikacja pisze to w diagnostyce, bez zgadywania.
String extractPdfText(List<int> bytes) {
  if (bytes.length < 5 ||
      latin1.decode(bytes.take(5).toList(), allowInvalid: true) != '%PDF-') {
    return '';
  }
  final raw = latin1.decode(bytes, allowInvalid: true);
  final chunks = <String>[];
  final streamRe = RegExp(r'stream\r?\n', caseSensitive: false);
  var searchFrom = 0;
  while (true) {
    final m = streamRe.firstMatch(raw.substring(searchFrom));
    if (m == null) break;
    final start = searchFrom + m.end;
    final end = raw.indexOf('endstream', start);
    if (end < 0) break;
    var data = bytes.sublist(start, end);
    while (data.isNotEmpty && (data.last == 10 || data.last == 13)) {
      data = data.sublist(0, data.length - 1);
    }
    String content;
    try {
      content = latin1.decode(ZLibDecoder().convert(data), allowInvalid: true);
    } catch (_) {
      content = latin1.decode(data, allowInvalid: true);
    }
    searchFrom = end + 9;
    if (!content.contains('Tj') && !content.contains('TJ')) continue;
    final line = StringBuffer();
    final tokenRe = RegExp(
      r'\((?:\\.|[^\\()])*\)\s*Tj|<([0-9A-Fa-f\s]+)>\s*Tj|\[(.*?)\]\s*TJ|T\*|(?:^|\s)Td\b|(?:^|\s)TD\b',
      dotAll: true,
    );
    for (final t in tokenRe.allMatches(content)) {
      final whole = t.group(0)!;
      if (whole.contains('T*') ||
          whole.trim().endsWith('Td') ||
          whole.trim().endsWith('TD')) {
        line.write('\n');
        continue;
      }
      if (t.group(1) != null) {
        line.write(_decodePdfHex(t.group(1)!));
        line.write(' ');
        continue;
      }
      if (t.group(2) != null) {
        final inner = t.group(2)!;
        for (final part in RegExp(
          r'\((?:\\.|[^\\()])*\)|<([0-9A-Fa-f\s]+)>|(-?\d+(?:\.\d+)?)',
        ).allMatches(inner)) {
          final p = part.group(0)!;
          if (p.startsWith('(')) {
            line.write(_decodePdfLiteral(p.substring(1, p.length - 1)));
          } else if (p.startsWith('<')) {
            line.write(_decodePdfHex(part.group(1)!));
          } else {
            final shift = double.tryParse(p) ?? 0;
            if (shift < -120) line.write(' ');
          }
        }
        line.write('\n');
        continue;
      }
      final lit = RegExp(r'\(((?:\\.|[^\\()])*)\)').firstMatch(whole);
      if (lit != null) {
        line.write(_decodePdfLiteral(lit.group(1)!));
        line.write('\n');
      }
    }
    final text = line.toString().trim();
    if (text.length >= 20) chunks.add(text);
    if (chunks.join('\n').length > 400000) break;
  }
  return chunks.join('\n');
}

/// Łączy pola ze strony produktu i PDF producenta. PDF ma pierwszeństwo
/// dla zasilania, portów, wymiarów, anten, wagi i temperatury, gdy strona
/// pola nie ma albo jest mniej dokładna; pozostałe pola ze strony, a PDF
/// uzupełnia braki. Zwraca pola i źródło per pole.
({Map<String, String> fields, Map<String, String> sources}) mergeSpecFields(
  Map<String, String> pageFields,
  Map<String, String> pdfFields,
) {
  const pdfFirst = {
    'Zasilanie',
    'Porty',
    'Porty LAN',
    'Porty WAN',
    'Wymiary',
    'Anteny',
    'Waga',
    'Temperatura pracy',
    'PoE',
  };
  final fields = <String, String>{};
  final sources = <String, String>{};
  final keys = {...pageFields.keys, ...pdfFields.keys};
  for (final key in keys) {
    final page = pageFields[key];
    final pdf = pdfFields[key];
    if (pdf != null && (page == null || pdfFirst.contains(key))) {
      fields[key] = pdf;
      sources[key] = 'PDF producenta';
    } else if (page != null) {
      fields[key] = page;
      sources[key] = 'strona producenta';
    }
  }
  return (fields: fields, sources: sources);
}

/// Parsuje tekst specyfikacji producenta (strona albo PDF) do pól.
/// Zwraca tylko pola faktycznie znalezione w tekście.
Map<String, String> parseSpecText(
  String text, {
  String manufacturer = '',
  String model = '',
}) {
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
    final joined = portLines
        .join(', ')
        .replaceAllMapped(
          RegExp(r'\s+(\d+\s*[×x]\s*(?:Gigabit\s*)?(?:LAN|WAN)\b)'),
          (m) => ', ${m.group(1)}',
        );
    fields['Porty'] = joined.length > 220 ? joined.substring(0, 220) : joined;
    final split = splitPorts(joined);
    if (split.lan != 'nie podano') fields['Porty LAN'] = split.lan;
    if (split.wan != 'nie podano') fields['Porty WAN'] = split.wan;
  }

  final poe = _firstLine(text, [
    RegExp(r'\bPoE\b|802\.3(a[ft]|bt)', caseSensitive: false),
  ]);
  if (poe != null) fields['PoE'] = poe;

  final power = extractPower(text);
  if (power != null) fields['Zasilanie'] = power;

  final antennas = _firstLine(text, [
    RegExp(
      r'(antena|antenna).*(dBi|wewnętrzn|zewnętrzn|internal|external|\d)',
      caseSensitive: false,
    ),
    RegExp(r'\d+\s*[×x]?\s*(antena|antenna)', caseSensitive: false),
  ]);
  if (antennas != null) fields['Anteny'] = antennas;

  final weight = _firstLine(text, [
    RegExp(
      r'(waga|weight|masa).*\d+(?:[.,]\d+)?\s*(kg|g)\b',
      caseSensitive: false,
    ),
  ]);
  if (weight != null) fields['Waga'] = weight;

  final temperature = _firstLine(text, [
    RegExp(
      r'(temperatura pracy|operating temperature|working temperature).*-?\d+\s*(°C|℃)',
      caseSensitive: false,
    ),
  ]);
  if (temperature != null) fields['Temperatura pracy'] = temperature;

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
  if (model.isNotEmpty &&
      !pageMatchesModel(
        url: sourceUrl,
        title: pageTitle(html),
        manufacturer: manufacturer,
        model: model,
      )) {
    return const {};
  }
  return parseSpecText(
    _stripHtml(html),
    manufacturer: manufacturer,
    model: model,
  );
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

Future<List<int>?> _fetchBytes(HttpClient client, Uri uri) async {
  try {
    final request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 12));
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120 Mobile Safari/537.36',
    );
    request.headers.set(HttpHeaders.acceptLanguageHeader, 'pl,en;q=0.8');
    final response = await request.close().timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 400) return null;
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 20))) {
      bytes.addAll(chunk);
      if (bytes.length > 20 * 1024 * 1024) break;
    }
    return bytes;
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
  OnlineBytesFetcher? bytesFetcher,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  Future<String?> fetch(Uri uri) =>
      fetcher != null ? fetcher(uri) : _fetchText(client, uri);
  Future<List<int>?> fetchBytes(Uri uri) =>
      bytesFetcher != null ? bytesFetcher(uri) : _fetchBytes(client, uri);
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
              !l.toLowerCase().contains('.pdf') &&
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
    final rejected = links
        .where(
          (l) => !candidates.contains(l) && !l.toLowerCase().contains('.pdf'),
        )
        .toList();
    for (final l in rejected.take(6)) {
      diagnostic.add(
        'Odrzucono stronę producenta nie dla dokładnie tego modelu '
        'albo ogólną: $l',
      );
    }
    final pdfCandidates = <String>[
      for (final l in links)
        if (l.toLowerCase().contains('.pdf')) l,
    ];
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
      for (final pdf in extractManufacturerPdfLinks(
        html,
        baseUrl: link,
        manufacturer: manufacturer,
        model: searchModel,
      )) {
        if (!pdfCandidates.contains(pdf)) pdfCandidates.add(pdf);
      }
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
        fieldSources: {for (final k in fields.keys) k: 'strona producenta'},
      );
      if (best == null || fields.length > best.fields.length) {
        best = spec;
      }
      if (fields.length >= 4) break;
    }

    // PDF producenta: datasheet/instrukcja ma zasilanie, wymiary i porty,
    // których strona produktu często nie podaje. Szukamy go zawsze, gdy
    // brakuje ważnych pól albo strona nie dała specyfikacji.
    const important = [
      'Zasilanie',
      'Porty LAN',
      'Porty WAN',
      'Wymiary',
      'Generacja WiFi',
      'Pasma i prędkości',
    ];
    final missingImportant = important
        .where((k) => !(best?.fields.containsKey(k) ?? false))
        .toList();
    if (pdfCandidates.isEmpty && missingImportant.isNotEmpty) {
      // Najpierw strona wsparcia/instrukcji producenta dla dokładnego
      // modelu (ASUS: helpdesk_manual), dopiero potem wyszukiwarka PDF.
      final supportUrls = <String>{
        for (final link in exactLinks)
          ...manufacturerSupportManualUrls(
            sourceUrl: link,
            manufacturer: manufacturer,
            model: searchModel,
          ),
        if (best != null)
          ...manufacturerSupportManualUrls(
            sourceUrl: best.sourceUrl,
            manufacturer: manufacturer,
            model: searchModel,
          ),
      };
      for (final supportUrl in supportUrls.take(4)) {
        onStage?.call('Sprawdzam instrukcję na stronie wsparcia producenta…');
        final html = await fetch(Uri.parse(supportUrl));
        if (html == null || html.isEmpty) {
          diagnostic.add(
            'Strona wsparcia producenta nie odpowiada: $supportUrl',
          );
          continue;
        }
        final found = extractManufacturerPdfLinks(
          html,
          baseUrl: supportUrl,
          manufacturer: manufacturer,
          model: searchModel,
        );
        diagnostic.add(
          'Strona wsparcia producenta: $supportUrl, '
          'linków PDF producenta: ${found.length}',
        );
        for (final l in found) {
          if (!pdfCandidates.contains(l)) pdfCandidates.add(l);
        }
        if (pdfCandidates.isNotEmpty) break;
      }
    }
    if (pdfCandidates.isEmpty && missingImportant.isNotEmpty) {
      final pdfQueries = <String>[
        'site:${domains.first} "$name" filetype:pdf datasheet manual',
        if (_brandKey(manufacturer) == 'asus')
          'site:dlcdnets.asus.com "$searchModel" manual pdf',
        'site:${domains.first} "$searchModel" "user manual" pdf',
      ];
      for (final pdfQuery in pdfQueries) {
        diagnostic.add('Zapytanie PDF: $pdfQuery');
        for (final (engineName, buildUrl) in engines) {
          final html = await fetch(buildUrl(pdfQuery));
          if (html == null || html.isEmpty || searchEngineBlocked(html)) {
            diagnostic.add('$engineName PDF: brak wyników albo blokada');
            continue;
          }
          final found = extractSearchLinks(
            html,
            model: searchModel,
            manufacturer: manufacturer,
          ).where((l) => l.toLowerCase().contains('.pdf')).toList();
          diagnostic.add(
            '$engineName PDF: PDF producenta w wynikach: ${found.length}',
          );
          for (final l in found) {
            if (!pdfCandidates.contains(l)) pdfCandidates.add(l);
          }
          if (pdfCandidates.isNotEmpty) break;
        }
        if (pdfCandidates.isNotEmpty) break;
      }
    }
    if (missingImportant.isNotEmpty || best == null) {
      if (pdfCandidates.isEmpty) {
        diagnostic.add(
          'PDF producenta: nie znaleziono datasheetu/instrukcji '
          'dla dokładnie tego modelu na domenie producenta',
        );
      }
      for (final pdfUrl in pdfCandidates.take(3)) {
        onStage?.call('Pobieram PDF producenta (datasheet/instrukcja)…');
        final bytes = await fetchBytes(Uri.parse(pdfUrl));
        if (bytes == null || bytes.isEmpty) {
          diagnostic.add('PDF producenta nie odpowiada: $pdfUrl');
          continue;
        }
        final text = extractPdfText(bytes);
        if (text.trim().length < 40) {
          diagnostic.add(
            'PDF producenta bez tekstu do odczytu na telefonie '
            '(skan/obraz albo kodowanie fontu): $pdfUrl',
          );
          continue;
        }
        if (!pdfMatchesModel(
          url: pdfUrl,
          text: text,
          manufacturer: manufacturer,
          model: searchModel,
        )) {
          diagnostic.add(
            'Odrzucono PDF producenta, nie dotyczy dokładnie modelu '
            '„$searchModel”: $pdfUrl',
          );
          continue;
        }
        final pdfFields = parseSpecText(
          text,
          manufacturer: manufacturer,
          model: searchModel,
        );
        if (pdfFields.isEmpty) {
          diagnostic.add(
            'PDF producenta bez pól specyfikacji do odczytu: $pdfUrl',
          );
          continue;
        }
        final merged = mergeSpecFields(best?.fields ?? const {}, pdfFields);
        final fromPdf = merged.sources.entries
            .where((e) => e.value == 'PDF producenta')
            .map((e) => e.key)
            .toList();
        diagnostic.add('Wybrany PDF producenta: $pdfUrl');
        diagnostic.add(
          'Pola uzupełnione z PDF producenta: '
          '${fromPdf.isEmpty ? 'brak nowych' : fromPdf.join(', ')}',
        );
        final allLinks = <String>{
          ...exactLinks,
          pdfUrl,
          if (best != null) best.sourceUrl,
        }.toList();
        best = OnlineSpec(
          manufacturer: manufacturer,
          model: searchModel,
          sourceUrl: best?.sourceUrl ?? pdfUrl,
          sourceName: best?.sourceName ?? 'PDF producenta',
          fetchedAt: DateTime.now().toIso8601String().substring(0, 10),
          fields: merged.fields,
          links: allLinks,
          searchDiagnostic: diag(),
          pdfUrl: pdfUrl,
          fieldSources: merged.sources,
        );
        break;
      }
    }

    if (best != null && best.fields.isNotEmpty) {
      final spec = OnlineSpec(
        manufacturer: best.manufacturer,
        model: best.model,
        sourceUrl: best.sourceUrl,
        sourceName: best.sourceName,
        fetchedAt: best.fetchedAt,
        fields: best.fields,
        links: best.links,
        searchDiagnostic: diag(),
        pdfUrl: best.pdfUrl,
        fieldSources: best.fieldSources,
      );
      return OnlineSpecResult(
        spec: spec,
        message: spec.pdfUrl.isNotEmpty
            ? 'Pobrano specyfikację ze strony i PDF producenta.'
            : 'Pobrano specyfikację ze strony producenta.',
        links: spec.links,
        diagnostic: diag(),
      );
    }
    if (best == null) {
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
        message: anyPageAnswered
            ? 'Nie znaleziono specyfikacji u producenta dla dokładnie '
                  'modelu „$name” (strona ani PDF datasheet/instrukcja). '
                  'Nie zamieniam go na podobny model i nie pokazuję '
                  'linków pośrednich. Poniżej tylko oficjalna strona producenta.'
            : 'Nie znaleziono specyfikacji na stronie producenta dla dokładnie '
                  'modelu „$name”. Nie zamieniam go na podobny model i nie '
                  'pokazuję linków pośrednich. Poniżej tylko oficjalna '
                  'strona producenta.',
        links: [supportUrl],
        diagnostic: diag(),
      );
    }
    final spec = OnlineSpec(
      manufacturer: best.manufacturer,
      model: best.model,
      sourceUrl: best.sourceUrl,
      sourceName: best.sourceName,
      fetchedAt: best.fetchedAt,
      fields: best.fields,
      links: best.links,
      searchDiagnostic: diag(),
      pdfUrl: best.pdfUrl,
      fieldSources: best.fieldSources,
    );
    return OnlineSpecResult(
      spec: spec,
      message:
          'Nie znaleziono specyfikacji u producenta dla „$name” w formie '
          'do automatycznego odczytu (strona ani PDF). Otwórz stronę '
          'producenta dla tego modelu poniżej.',
      links: spec.links,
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
    antennas: fields['Anteny'] ?? fallback?.antennas,
    weight: fields['Waga'] ?? fallback?.weight,
    operatingTemperature:
        fields['Temperatura pracy'] ?? fallback?.operatingTemperature,
    pdfUrl: spec.pdfUrl.isNotEmpty ? spec.pdfUrl : fallback?.pdfUrl,
    firmware: fields['Oprogramowanie'] ?? fallback?.firmware,
    userAdded: true,
    addedAt: date,
    sourceNote: spec.pdfUrl.isNotEmpty
        ? 'dodane przez montera, specyfikacja ze strony i PDF producenta, $date'
        : 'dodane przez montera, specyfikacja ze strony producenta, $date',
    defaultPanel: field('Domyślny adres panelu', fallback?.defaultPanel),
    manufacturerUrl: spec.sourceUrl,
  );
}
