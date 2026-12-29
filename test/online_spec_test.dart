import 'package:flutter_test/flutter_test.dart';
import 'package:montersieci_wifi_tester/online_spec.dart';

void main() {
  test('linki wyszukiwarki: producent przed innymi, DDG uddg', () {
    const html = '''
      <a href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Frouter">x</a>
      <a href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fwww.tp-link.com%2Fpl%2Fhome-networking%2Fwifi-router%2Farcher-ax55%2F">y</a>
      <a href="https://www.bing.com/search?q=x">z</a>
    ''';
    final links = extractSearchLinks(html);
    expect(links.first, contains('tp-link.com'));
    expect(isManufacturerUrl(links.first), isTrue);
    expect(links.any((l) => l.contains('bing.com')), isFalse);
  });

  test('parsowanie strony specyfikacji producenta', () {
    const html = '''
      <html><head><title>Archer AX55 | TP-Link</title></head><body>
      <script>var x=1;</script>
      <h1>Wi-Fi 6 Router AX3000</h1>
      <table>
      <tr><td>Predkosc</td><td>2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s</td></tr>
      <tr><td>Porty</td><td>4x LAN 1 Gb/s, 1x WAN 1 Gb/s Ethernet</td></tr>
      <tr><td>PoE</td><td>brak PoE</td></tr>
      <tr><td>Zasilanie</td><td>12 V / 1,5 A</td></tr>
      <tr><td>Wymiary</td><td>260 x 135 x 39 mm</td></tr>
      </table></body></html>
    ''';
    final fields = parseSpecPage(html);
    expect(fields['Generacja WiFi'], 'WiFi 6');
    expect(fields['Pasma i prędkości'], contains('574 Mb/s'));
    expect(fields['Porty'], contains('LAN'));
    expect(fields['PoE'], contains('PoE'));
    expect(fields['Zasilanie'], contains('12 V'));
    expect(fields['Wymiary'], contains('260'));
    expect(pageTitle(html), contains('Archer AX55'));
  });

  test('strona bez specyfikacji: brak zgadywanych pol', () {
    final fields = parseSpecPage('<html><body><p>Witaj w sklepie</p></body></html>');
    expect(fields, isEmpty);
  });

  test('cache JSON round-trip i klucz', () {
    const spec = OnlineSpec(
      manufacturer: 'TP-Link',
      model: 'Archer AX55',
      sourceUrl: 'https://www.tp-link.com/pl/archer-ax55/',
      sourceName: 'Archer AX55 | TP-Link',
      fetchedAt: '2026-12-29',
      fields: {'Generacja WiFi': 'WiFi 6'},
      links: ['https://www.tp-link.com/pl/archer-ax55/'],
    );
    final back = OnlineSpec.fromJson(spec.toJson());
    expect(back.fields['Generacja WiFi'], 'WiFi 6');
    expect(back.sourceUrl, contains('tp-link.com'));
    expect(onlineSpecCacheKey('TP-Link', 'Archer AX55'),
        onlineSpecCacheKey('tp link', 'archer-ax55'));
  });
}
