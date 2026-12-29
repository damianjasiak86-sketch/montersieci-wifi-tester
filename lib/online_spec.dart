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

/// Domeny producentów preferowane w wynikach wyszukiwania.
const manufacturerDomains = [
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

String onlineSpecCacheKey(String manufacturer, String model) {
  final norm = '$manufacturer $model'
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
  return 'onlineSpec:$norm';
}

bool isManufacturerUrl(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  return manufacturerDomains.any((d) => host == d || host.endsWith('.$d'));
}

/// Wyciąga linki wyników z HTML wyszukiwarki (DuckDuckGo html / Bing).
/// Preferuje domeny producentów i strony wyglądające na specyfikację.
List<String> extractSearchLinks(String html) {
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
    if (lower.contains('support')) s += 5;
    if (lower.endsWith('.pdf')) s -= 30;
    return s;
  }

  list.sort((a, b) => score(b).compareTo(score(a)));
  return list;
}

String _stripHtml(String html) {
  var text = html
      .replaceAll(
        RegExp(r'<script[^>]*>.*?</script>', dotAll: true, caseSensitive: false),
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
Map<String, String> parseSpecPage(String html) {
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
    RegExp(r'(LAN|WAN|Ethernet).*(Gb/s|Gbps|Mb/s|Mbps|port)', caseSensitive: false),
    RegExp(r'\d\s*[×x]\s*(LAN|WAN|Ethernet)', caseSensitive: false),
  ]);
  if (ports != null) fields['Porty'] = ports;

  final poe = _firstLine(text, [
    RegExp(r'\bPoE\b|802\.3(a[ft]|bt)', caseSensitive: false),
  ]);
  if (poe != null) fields['PoE'] = poe;

  final power = _firstLine(text, [
    RegExp(r'(zasilanie|power supply|pobór mocy|power consumption)', caseSensitive: false),
  ]);
  if (power != null) fields['Zasilanie'] = power;

  final dims = _firstLine(text, [
    RegExp(r'(wymiary|dimensions).*\d', caseSensitive: false),
    RegExp(r'\d+\s*[×x]\s*\d+\s*[×x]\s*\d+\s*mm'),
  ]);
  if (dims != null) fields['Wymiary'] = dims;

  return fields;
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
    final request = await client.getUrl(uri).timeout(
      const Duration(seconds: 15),
    );
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120 Mobile Safari/537.36',
    );
    request.headers.set(HttpHeaders.acceptLanguageHeader, 'pl,en;q=0.8');
    final response = await request.close().timeout(
      const Duration(seconds: 15),
    );
    if (response.statusCode < 200 || response.statusCode >= 400) return null;
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 20))) {
      bytes.addAll(chunk);
      if (bytes.length > 2 * 1024 * 1024) break;
    }
    return utf8.decode(bytes, allowMalformed: true);
  } catch (_) {
    return null;
  }
}

/// Szuka strony producenta dla modelu i pobiera specyfikację.
/// Zwraca null przy braku internetu / braku wyników.
Future<OnlineSpec?> fetchOnlineSpec({
  required String manufacturer,
  required String model,
}) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12);
  try {
    final query = Uri.encodeQueryComponent(
      '$manufacturer $model specyfikacja producenta',
    );
    final searchUrls = [
      Uri.parse('https://html.duckduckgo.com/html/?q=$query'),
      Uri.parse('https://www.bing.com/search?q=$query'),
    ];
    var links = <String>[];
    for (final url in searchUrls) {
      final html = await _fetchText(client, url);
      if (html == null) continue;
      links = extractSearchLinks(html);
      if (links.any(isManufacturerUrl)) break;
    }
    if (links.isEmpty) return null;

    final manufacturerLinks = links.where(isManufacturerUrl).toList();
    final candidates = (manufacturerLinks.isNotEmpty
            ? manufacturerLinks
            : links)
        .take(3)
        .toList();

    OnlineSpec? best;
    for (final link in candidates) {
      final html = await _fetchText(client, Uri.parse(link));
      if (html == null) continue;
      final fields = parseSpecPage(html);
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
      if (fields.length >= 2) return spec;
      best ??= spec;
      if (best.fields.isEmpty && fields.isNotEmpty) best = spec;
    }
    // Nie udało się odczytać pól: zwracamy linki do producenta,
    // bez zgadywania wartości.
    return best ??
        OnlineSpec(
          manufacturer: manufacturer,
          model: model,
          sourceUrl: candidates.first,
          sourceName: Uri.parse(candidates.first).host,
          fetchedAt: DateTime.now().toIso8601String().substring(0, 10),
          links: candidates,
        );
  } finally {
    client.close(force: true);
  }
}
