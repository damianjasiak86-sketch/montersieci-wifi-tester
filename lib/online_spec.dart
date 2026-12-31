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

/// Domeny producentów preferowane w wynikach wyszukiwania.
const manufacturerDomains = [
  'cisco.com',
  'meraki.com',
  'arubanetworks.com',
  'ruckusnetworks.com',
  'fortinet.com',
  'sophos.com',
  'teltonika-networks.com',
  'grandstream.com',
  'ruijienetworks.com',
  'reyee.com',
  'tp-link.com',
  'asus.com',
  'avm.de',
  'netgear.com',
  'mi.com',
  'xiaomi.com',
  'huawei.com',
  'mercusys.com',
  'tendacn.com',
  'ui.com',
  'mikrotik.com',
  'dlink.com',
  'linksys.com',
  'gl-inet.com',
  'zyxel.com',
  'cudy.com',
  'keenetic.com',
  'synology.com',
];

class OnlineSpec {
  const OnlineSpec({
    required this.manufacturer,
    required this.model,
    required this.sourceUrl,
    required this.sourceName,
    required this.fetchedAt,
    this.fields = const {},
    this.links = const [],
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

  bool get hasFields => fields.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'manufacturer': manufacturer,
    'model': model,
    'sourceUrl': sourceUrl,
    'sourceName': sourceName,
    'fetchedAt': fetchedAt,
    'fields': fields,
    'links': links,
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
  );
}

/// Wynik pobrania specyfikacji online: zawsze z komunikatem dla montera.
/// Żadnego cichego „nic się nie dzieje” po kliknięciu Pobierz.
class OnlineSpecResult {
  const OnlineSpecResult({this.spec, required this.message, this.links = const []});
  final OnlineSpec? spec;
  final String message;
  final List<String> links;
  bool get ok => spec != null;
}

/// Pobieranie tekstu strony; wstrzykiwane w testach ścieżki błędu.
typedef OnlineTextFetcher = Future<String?> Function(Uri uri);

String onlineSpecCacheKey(String manufacturer, String model) {
  final norm = '$manufacturer $model'.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]'),
    '',
  );
  return 'onlineSpecV2:$norm';
}

bool isManufacturerUrl(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  return manufacturerDomains.any((d) => host == d || host.endsWith('.$d'));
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
  final links = spec.links.where((l) => !isGenericManufacturerPage(l)).toList();
  if (spec.hasFields &&
      !pageMatchesModel(
        url: spec.sourceUrl,
        title: spec.sourceName,
        manufacturer: spec.manufacturer,
        model: spec.model,
      )) {
    return links.isEmpty
        ? null
        : OnlineSpec(
            manufacturer: spec.manufacturer,
            model: spec.model,
            sourceUrl: links.first,
            sourceName: Uri.tryParse(links.first)?.host ?? links.first,
            fetchedAt: spec.fetchedAt,
            links: links,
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
  );
}

/// Wyciąga linki wyników z HTML wyszukiwarki (DuckDuckGo html / Bing).
/// Preferuje domeny producentów i strony wyglądające na specyfikację.
List<String> extractSearchLinks(String html, {String model = ''}) {
  final urls = <String>{};
  final hrefRe = RegExp(r'href="([^"]+)"', caseSensitive: false);
  for (final m in hrefRe.allMatches(html)) {
    var href = m.group(1)!.replaceAll('&amp;', '&');
    // DuckDuckGo: //duckduckgo.com/l/?uddg=<urlencoded>
    final uddg = RegExp(r'[?&]uddg=([^&]+)').firstMatch(href);
    if (uddg != null) {
      href = Uri.decodeComponent(uddg.group(1)!);
    }
    if (!href.startsWith('http')) continue;
    final host = Uri.tryParse(href)?.host.toLowerCase() ?? '';
    if (host.contains('duckduckgo.') ||
        host.contains('bing.') ||
        host.contains('microsoft.') ||
        host.contains('google.')) {
      continue;
    }
    urls.add(href);
  }
  final list = urls.toList();
  int score(String u) {
    var s = 0;
    if (isManufacturerUrl(u)) s += 100;
    final lower = u.toLowerCase();
    if (lower.contains('spec')) s += 20;
    if (lower.contains('product')) s += 10;
    if (model.isNotEmpty && _normModel(u).contains(_normModel(model))) {
      s += 50;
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

  final ports = _firstLine(text, [
    RegExp(
      r'(LAN|WAN|Ethernet).*(Gb/s|Gbps|Mb/s|Mbps|port)',
      caseSensitive: false,
    ),
    RegExp(r'\d\s*[×x]\s*(LAN|WAN|Ethernet)', caseSensitive: false),
  ]);
  if (ports != null) fields['Porty'] = ports;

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

/// Szuka strony producenta dla modelu i pobiera specyfikację.
/// Zawsze zwraca wynik z komunikatem: specyfikację, linki albo przyczynę
/// błędu (brak internetu, wyszukiwarka nie odpowiada, walidacja strony).
Future<OnlineSpecResult> fetchOnlineSpec({
  required String manufacturer,
  required String model,
  void Function(String stage)? onStage,
  OnlineTextFetcher? fetcher,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  Future<String?> fetch(Uri uri) =>
      fetcher != null ? fetcher(uri) : _fetchText(client, uri);
  try {
    final name = [manufacturer, model].where((e) => e.trim().isNotEmpty).join(' ');
    if (name.isEmpty) {
      return const OnlineSpecResult(
        message: 'Nie znam producenta ani modelu, więc nie wiem, czego szukać online. Wpisz model ręcznie albo zrób zdjęcie tabliczki.',
      );
    }
    onStage?.call('Szukam strony producenta dla „$name” w wyszukiwarce…');
    final queries = [
      '"$name" specyfikacja dane techniczne producent',
      '$name specifications datasheet',
      name,
    ];
    var links = <String>[];
    var anySearchAnswered = false;
    for (final q in queries) {
      final encoded = Uri.encodeQueryComponent(q);
      final searchUrls = [
        Uri.parse('https://html.duckduckgo.com/html/?q=$encoded'),
        Uri.parse('https://lite.duckduckgo.com/lite/?q=$encoded'),
        Uri.parse('https://www.bing.com/search?q=$encoded'),
      ];
      for (final url in searchUrls) {
        final html = await fetch(url);
        if (html == null || html.isEmpty) continue;
        anySearchAnswered = true;
        final found = extractSearchLinks(html, model: model);
        for (final l in found) {
          if (!links.contains(l)) links.add(l);
        }
        if (links.any(isManufacturerUrl)) break;
      }
      if (links.any(isManufacturerUrl)) break;
    }
    if (links.isEmpty) {
      return OnlineSpecResult(
        message: anySearchAnswered
            ? 'Wyszukiwarka nie zwróciła strony producenta dla „$name”. Sprawdź zapis modelu z tabliczki i spróbuj ponownie albo zapisz model ręcznie bez specyfikacji.'
            : 'Nie udało się połączyć z wyszukiwarką. Sprawdź, czy telefon ma internet w tej sieci (brama może nie mieć wyjścia na świat), i spróbuj ponownie. Baza offline działa dalej.',
      );
    }

    final manufacturerLinks = links
        .where(isManufacturerUrl)
        .where((l) => !isGenericManufacturerPage(l))
        .toList();
    final candidates =
        (manufacturerLinks.isNotEmpty
                ? manufacturerLinks
                : links.where((l) => !isGenericManufacturerPage(l)).toList())
            .take(4)
            .toList();
    if (candidates.isEmpty) {
      final fallback = links.where(isManufacturerUrl).take(3).toList();
      if (fallback.isEmpty) {
        return OnlineSpecResult(
          message: 'Znalezione strony to tylko ogólne strony producenta, bez specyfikacji modelu „$name”. Nie pokazuję zgadywanych wartości.',
          links: links.take(3).toList(),
        );
      }
      return OnlineSpecResult(
        spec: OnlineSpec(
          manufacturer: manufacturer,
          model: model,
          sourceUrl: fallback.first,
          sourceName: Uri.parse(fallback.first).host,
          fetchedAt: DateTime.now().toIso8601String().substring(0, 10),
          links: fallback,
        ),
        message: 'Znaleziono tylko ogólne strony producenta. Otwórz link poniżej, specyfikacji nie odczytano automatycznie.',
        links: fallback,
      );
    }

    OnlineSpec? best;
    var anyPageAnswered = false;
    for (final link in candidates) {
      onStage?.call('Pobieram stronę producenta: ${Uri.parse(link).host}…');
      final html = await fetch(Uri.parse(link));
      if (html == null) continue;
      anyPageAnswered = true;
      final fields = parseSpecPage(
        html,
        manufacturer: manufacturer,
        model: model,
        sourceUrl: link,
      );
      final host = Uri.parse(link).host;
      final spec = OnlineSpec(
        manufacturer: manufacturer,
        model: model,
        sourceUrl: link,
        sourceName: pageTitle(html).isNotEmpty ? pageTitle(html) : host,
        fetchedAt: DateTime.now().toIso8601String().substring(0, 10),
        fields: fields,
        links: candidates,
      );
      if (fields.length >= 2) {
        return OnlineSpecResult(
          spec: spec,
          message: 'Pobrano specyfikację ze strony producenta.',
          links: candidates,
        );
      }
      best ??= spec;
      if (best.fields.isEmpty && fields.isNotEmpty) best = spec;
    }
    final fallbackSpec = best ??
        OnlineSpec(
          manufacturer: manufacturer,
          model: model,
          sourceUrl: candidates.first,
          sourceName: Uri.parse(candidates.first).host,
          fetchedAt: DateTime.now().toIso8601String().substring(0, 10),
          links: candidates,
        );
    return OnlineSpecResult(
      spec: fallbackSpec,
      message: anyPageAnswered
          ? 'Strona producenta się otworzyła, ale specyfikacji modelu „$name” nie udało się odczytać automatycznie (walidacja odrzuca ogólne strony i pola o złym formacie). Otwórz link do producenta poniżej.'
          : 'Strony producenta nie odpowiadają. Sprawdź internet i spróbuj ponownie; linki poniżej możesz otworzyć ręcznie.',
      links: candidates,
    );
  } catch (e) {
    return OnlineSpecResult(
      message: 'Pobieranie specyfikacji nie powiodło się: $e. Sprawdź internet i spróbuj ponownie. Baza offline działa dalej.',
    );
  } finally {
    client.close(force: true);
  }
}
