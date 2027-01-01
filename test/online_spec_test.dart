import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:montersieci_wifi_tester/devices.dart';
import 'package:montersieci_wifi_tester/hardware_db.dart';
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
    final fields = parseSpecPage(
      '<html><body><p>Witaj w sklepie</p></body></html>',
    );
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
    expect(
      onlineSpecCacheKey('TP-Link', 'Archer AX55'),
      onlineSpecCacheKey('tp link', 'archer-ax55'),
    );
  });
  test('Deco M4R 1.0 z UPnP mapuje sie na Deco M4 z baza offline', () {
    expect(matchHardware('TP-LINK M4R 1.0')?.model, 'Deco M4');
    expect(matchHardware('M4R')?.model, 'Deco M4');
    expect(matchHardware('Deco M4R')?.wifiGeneration, 'WiFi 5');
    expect(matchHardware('E4R 1.0')?.model, 'Deco E4');
    expect(matchHardware('S4R 1.0')?.model, 'Deco S4');
    final ident = identifyRouter(
      upnpManufacturer: 'TP-LINK',
      upnpModel: 'M4R 1.0',
    );
    expect(ident.manufacturer, 'TP-Link');
    expect(ident.model, 'Deco M4 (M4R 1.0)');
    expect(ident.modelBasis, contains('nazwa handlowa Deco M4'));
    expect(ident.spec?.bandsAndSpeeds, contains('867 Mb/s'));
    expect(ident.spec?.ports, contains('2× 1 Gb/s'));
    expect(ident.spec?.poe, 'brak');
    expect(ident.spec?.power, '12 V/1,2 A');
  });

  test('smietnik z ogolnej strony TP-Link jest odrzucany', () {
    const trash = {
      'Generacja WiFi': 'WiFi 7',
      'Pasma i prędkości': 'Archer BE3600',
      'PoE': 'Deco X50-PoE',
      'Zasilanie': 'Dla biznesu > Omada > Akcesoria > Zasilanie i PoE',
    };
    expect(
      validateSpecFields(trash, manufacturer: 'TP-Link', model: 'Deco M4'),
      isEmpty,
    );
    const html =
        '<html><head><title>Do pobrania | TP-Link Polska</title>'
        '</head><body><nav>WiFi 7 Archer BE3600 Deco X50-PoE</nav>'
        '<p>Dla biznesu > Omada > Akcesoria > Zasilanie i PoE</p>'
        '</body></html>';
    expect(
      parseSpecPage(
        html,
        manufacturer: 'TP-Link',
        model: 'Deco M4',
        sourceUrl: 'https://www.tp-link.com/pl/support/download/',
      ),
      isEmpty,
    );
    expect(
      isGenericManufacturerPage('https://www.tp-link.com/pl/support/download/'),
      isTrue,
    );
    expect(
      pageMatchesModel(
        url: 'https://www.tp-link.com/pl/support/download/',
        title: 'Do pobrania | TP-Link Polska',
        manufacturer: 'TP-Link',
        model: 'Deco M4',
      ),
      isFalse,
    );
    const cached = OnlineSpec(
      manufacturer: 'TP-Link',
      model: 'M4R 1.0',
      sourceUrl: 'https://www.tp-link.com/pl/support/download/',
      sourceName: 'Do pobrania | TP-Link Polska',
      fetchedAt: '2026-12-30',
      fields: trash,
      links: ['https://www.tp-link.com/pl/support/download/'],
    );
    expect(validatedOnlineSpec(cached), isNull);
  });

  test('poprawne pola specyfikacji przechodza walidacje', () {
    final fields = validateSpecFields(
      const {
        'Generacja WiFi': 'WiFi 5',
        'Pasma i prędkości': '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s',
        'Porty': '2× 1 Gb/s Ethernet LAN/WAN',
        'PoE': 'brak',
        'Zasilanie': '12 V/1,2 A',
        'Wymiary': '90 × 90 × 190 mm',
      },
      manufacturer: 'TP-Link',
      model: 'Deco M4',
    );
    expect(fields.length, 6);
    expect(
      pageMatchesModel(
        url: 'https://www.tp-link.com/pl/home-networking/deco/deco-m4/',
        title: 'Deco M4 | TP-Link Polska',
        manufacturer: 'TP-Link',
        model: 'Deco M4',
      ),
      isTrue,
    );
  });
  test('pobieranie online bez internetu daje komunikat, nie cisze', () async {
    final result = await fetchOnlineSpec(
      manufacturer: 'Cisco',
      model: 'RV340',
      fetcher: (_) async => null,
    );
    expect(result.spec, isNull);
    expect(result.message, contains('internet'));
  });

  test('pobieranie online: ogolna strona producenta daje linki i komunikat', () async {
    final result = await fetchOnlineSpec(
      manufacturer: 'TP-Link',
      model: 'Deco M4',
      fetcher: (uri) async {
        if (uri.host.contains('duckduckgo') || uri.host.contains('bing')) {
          return '<a href="https://www.tp-link.com/pl/support/download/">x</a>';
        }
        return null;
      },
    );
    expect(result.message, isNotEmpty);
    expect(result.spec?.fields ?? const {}, isEmpty);
  });

  test('online tylko producent: Wikipedia i Komputer Swiat odrzucane', () {
    const html =
        '<a href="https://pl.wikipedia.org/wiki/TP-Link">wiki</a>'
        '<a href="https://www.komputerswiat.pl/artykuly/router">ks</a>'
        '<a href="https://example.com/archer-ax55">sklep</a>'
        '<a href="https://www.tp-link.com/pl/home-networking/wifi-router/archer-ax55/">producent</a>'
        '<a href="https://www.asus.com/pl/networking/rt-ax58u/">inny</a>';
    final links = extractSearchLinks(
      html,
      manufacturer: 'TP-Link',
      model: 'Archer AX55',
    );
    expect(links, [
      'https://www.tp-link.com/pl/home-networking/wifi-router/archer-ax55/',
    ]);
    expect(
      isManufacturerUrl(
        'https://pl.wikipedia.org/wiki/TP-Link',
        manufacturer: 'TP-Link',
        model: 'Archer AX55',
      ),
      isFalse,
    );
    expect(
      parseSpecPage(
        '<html><head><title>Archer AX55</title></head><body>Wi-Fi 6 2,4 GHz 574 Mb/s</body></html>',
        manufacturer: 'TP-Link',
        model: 'Archer AX55',
        sourceUrl: 'https://pl.wikipedia.org/wiki/Archer_AX55',
      ),
      isEmpty,
    );
  });

  test('online brak producenta: komunikat bez linkow posrednich', () async {
    final result = await fetchOnlineSpec(
      manufacturer: 'NieznanaMarkaXYZ',
      model: 'ModelXYZ123',
      fetcher: (_) async =>
          '<a href="https://pl.wikipedia.org/wiki/ModelXYZ123">wiki</a>',
    );
    expect(result.spec, isNull);
    expect(result.links, isEmpty);
    expect(
      result.message,
      contains('Nie znaleziono specyfikacji na stronie producenta'),
    );
  });

  test(
    'online wyniki tylko posrednie: tylko oficjalna strona producenta',
    () async {
      final result = await fetchOnlineSpec(
        manufacturer: 'TP-Link',
        model: 'Archer AX55',
        fetcher: (uri) async {
          if (uri.host.contains('duckduckgo') || uri.host.contains('bing')) {
            return '<a href="https://pl.wikipedia.org/wiki/TP-Link">wiki</a>'
                '<a href="https://www.komputerswiat.pl/router">ks</a>';
          }
          return null;
        },
      );
      expect(result.links, ['https://tp-link.com/']);
      expect(result.links.any((l) => l.contains('wikipedia')), isFalse);
      expect(result.links.any((l) => l.contains('komputerswiat')), isFalse);
      expect(
        result.message,
        contains('Nie znaleziono specyfikacji na stronie producenta'),
      );
    },
  );

  test('cache z Wikipedii jest odrzucany', () {
    const cached = OnlineSpec(
      manufacturer: 'TP-Link',
      model: 'Archer AX55',
      sourceUrl: 'https://pl.wikipedia.org/wiki/Archer_AX55',
      sourceName: 'Archer AX55 - Wikipedia',
      fetchedAt: '2027-01-01',
      fields: {'Generacja WiFi': 'WiFi 6'},
      links: ['https://pl.wikipedia.org/wiki/Archer_AX55'],
    );
    expect(validatedOnlineSpec(cached), isNull);
  });

  test('online: Google najpierw, potem tylko strona producenta', () async {
    final seenHosts = <String>[];
    final result = await fetchOnlineSpec(
      manufacturer: 'ASUS',
      model: 'RT-AX58U',
      fetcher: (uri) async {
        seenHosts.add(uri.host);
        if (uri.host.contains('google')) {
          return '<a href="/url?q=https%3A%2F%2Fpl.wikipedia.org%2Fwiki%2FASUS&sa=U">wiki</a>'
              '<a href="/url?q=https%3A%2F%2Fwww.asus.com%2Fpl%2Fnetworking-iot-servers%2Fwifi-routers%2Fasus-wifi-routers%2Frt-ax58u%2Ftechspec%2F&sa=U">asus</a>';
        }
        if (uri.host.contains('asus.com')) {
          return '<html><head><title>RT-AX58U | ASUS</title></head><body>'
              'Wi-Fi 6 2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s '
              '4x LAN 1 Gb/s Ethernet PoE: brak Zasilanie 12 V / 1,5 A'
              '</body></html>';
        }
        return null;
      },
    );
    expect(seenHosts.first, contains('google'));
    expect(result.spec?.sourceUrl, contains('asus.com'));
    expect(result.spec?.sourceUrl, contains('rt-ax58u'));
    expect(result.links.any((l) => l.contains('wikipedia')), isFalse);
    expect(result.diagnostic, contains('Google: odpowiedział'));
    expect(result.diagnostic, contains('Wybrana strona producenta'));
    expect(result.diagnostic, contains('"ASUS RT-AX58U" specyfikacja'));
  });

  test('online: Google zablokowany, zapasowa wyszukiwarka odpowiada', () async {
    final result = await fetchOnlineSpec(
      manufacturer: 'TP-Link',
      model: 'Archer AX55',
      fetcher: (uri) async {
        if (uri.host.contains('google')) {
          return '<html>Our systems have detected unusual traffic captcha</html>';
        }
        if (uri.host.contains('bing')) {
          return '<a href="https://www.tp-link.com/pl/home-networking/wifi-router/archer-ax55/">x</a>';
        }
        if (uri.host.contains('tp-link.com')) {
          return '<html><head><title>Archer AX55 | TP-Link</title></head><body>'
              'Wi-Fi 6 2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s '
              '4x LAN 1 Gb/s Ethernet</body></html>';
        }
        return null;
      },
    );
    expect(result.spec?.sourceUrl, contains('archer-ax55'));
    expect(result.diagnostic, contains('Google: zablokował'));
    expect(result.diagnostic, contains('Bing: odpowiedział'));
  });

  test('online: strona podobnego modelu nie zastępuje wpisanego', () async {
    final result = await fetchOnlineSpec(
      manufacturer: 'ASUS',
      model: 'RT-AX61U',
      fetcher: (uri) async {
        if (uri.host.contains('google') ||
            uri.host.contains('bing') ||
            uri.host.contains('duckduckgo')) {
          return '<a href="https://www.asus.com/pl/networking/rt-ax58u/techspec/">x</a>';
        }
        return '<html><head><title>RT-AX58U | ASUS</title></head><body>'
            'Wi-Fi 6 2,4 GHz do 574 Mb/s</body></html>';
      },
    );
    expect(result.spec?.fields ?? const {}, isEmpty);
    expect(result.links, ['https://asus.com/']);
    expect(result.message, contains('dokładnie'));
    expect(result.diagnostic, contains('Odrzucono stronę producenta'));
  });

  test('online: oprogramowanie i panel trafiaja do pol specyfikacji', () {
    const html =
        '<html><head><title>Archer AX55 | TP-Link</title></head><body>'
        'Wi-Fi 6 2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s '
        '<p>Firmware: 1.2.3 Build 20270101</p>'
        '<p>Domyślny adres panelu: 192.168.0.1</p>'
        '</body></html>';
    final fields = parseSpecPage(
      html,
      manufacturer: 'TP-Link',
      model: 'Archer AX55',
      sourceUrl: 'https://www.tp-link.com/pl/archer-ax55/',
    );
    expect(fields['Oprogramowanie'], contains('1.2.3'));
    expect(fields['Domyślny adres panelu'], contains('192.168.0.1'));
  });

  test('online: wpis do lokalnej bazy wymaga producenta modelu i pola', () {
    const online = OnlineSpec(
      manufacturer: 'ASUS',
      model: 'RT-AX61U',
      sourceUrl: 'https://www.asus.com/pl/networking/rt-ax61u/techspec/',
      sourceName: 'RT-AX61U | ASUS',
      fetchedAt: '2027-01-01',
      fields: {
        'Generacja WiFi': 'WiFi 6',
        'Pasma i prędkości': '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s',
        'Porty': '4x LAN 1 Gb/s Ethernet',
        'Oprogramowanie': 'ASUSWRT firmware 3.0.0.4',
      },
    );
    final entry = hardwareSpecFromOnlineSpec(online);
    expect(entry?.displayName, 'ASUS RT-AX61U');
    expect(entry?.userAdded, isTrue);
    expect(entry?.firmware, contains('ASUSWRT'));
    expect(entry?.sourceNote, contains('dodane przez montera'));
    expect(entry?.sourceNote, contains('2027-01-01'));
    expect(
      hardwareSpecFromOnlineSpec(
        const OnlineSpec(
          manufacturer: '',
          model: 'RT-AX61U',
          sourceUrl: 'https://www.asus.com/rt-ax61u/',
          sourceName: 'ASUS',
          fetchedAt: '2027-01-01',
          fields: {'Generacja WiFi': 'WiFi 6'},
        ),
      ),
      isNull,
    );
    // Strona producenta bez odczytanych pól też daje wpis (przycisk
    // Dodaj do bazy nie znika po pobraniu).
    expect(
      hardwareSpecFromOnlineSpec(
        const OnlineSpec(
          manufacturer: 'ASUS',
          model: 'RT-AX61U',
          sourceUrl: 'https://www.asus.com/rt-ax61u/',
          sourceName: 'ASUS',
          fetchedAt: '2027-01-01',
        ),
      ),
      isNotNull,
    );
  });

  test('porty LAN/WAN: ilosc i predkosc osobno', () {
    final split = splitPorts('4× LAN 1 Gb/s, 1× WAN 2,5 Gb/s, USB 3.0');
    expect(split.lan, '4 × 1 Gb/s');
    expect(split.wan, '1 × 2,5 Gb/s');
    final mesh = splitPorts('2× 1 Gb/s (WAN/LAN automatycznie) na węzeł');
    expect(mesh.lan, contains('2 × 1 Gb/s na węzeł'));
    expect(mesh.wan, contains('2 × 1 Gb/s na węzeł'));
    expect(splitPorts('4 LAN Gigabit Ethernet').lan, '4 × 1 Gb/s');
    expect(splitPorts('').lan, 'nie podano');
    const html = '''
      <html><head><title>Archer AX55 | TP-Link</title></head><body>
      <table>
      <tr><td>Ethernet Ports</td><td>1× Gigabit WAN Port</td></tr>
      <tr><td></td><td>4× Gigabit LAN Ports</td></tr>
      </table></body></html>
    ''';
    final fields = parseSpecPage(
      html,
      manufacturer: 'TP-Link',
      model: 'Archer AX55',
      sourceUrl: 'https://www.tp-link.com/pl/archer-ax55/',
    );
    expect(fields['Porty LAN'], '4 × 1 Gb/s');
    expect(fields['Porty WAN'], '1 × 1 Gb/s');
  });

  test('wpis do bazy takze gdy strona producenta nie dala pol', () {
    const online = OnlineSpec(
      manufacturer: 'ASUS',
      model: 'RT-AX58U',
      sourceUrl: 'https://www.asus.com/pl/networking/rt-ax58u/',
      sourceName: 'RT-AX58U | ASUS',
      fetchedAt: '2027-01-01',
    );
    final entry = hardwareSpecFromOnlineSpec(
      online,
      fallback: exactHardwareMatch('ASUS RT-AX58U'),
    );
    expect(entry, isNotNull);
    expect(entry!.lanPorts, contains('Gb/s'));
    expect(entry.userAdded, isTrue);
  });

  test('zasilanie w roznych zapisach producenta', () {
    expect(extractPower('Power Supply: 12V/1.5A'), '12 V / 1.5 A');
    expect(extractPower('Zasilanie 12 V ⎓ 1,5 A'), contains('12 V'));
    expect(extractPower('zasilacz 12V/2A'), contains('2 A'));
    expect(extractPower('DC 5V/2A'), contains('5 V'));
    expect(
      extractPower('Power Supply: 100-240V~50/60Hz'),
      contains('100-240 V'),
    );
    expect(
      extractPower('Power Consumption: Max 18W'),
      contains('pobór mocy 18 W'),
    );
    expect(extractPower('brak danych o zasilaniu'), isNull);
  });

  test('ASUS techspec XT12: zasilanie AC/DC i porty', () {
    const html =
        '<html><head><title>ASUS ZenWiFi Pro XT12 - Specyfikacje</title></head><body>'
        '<p>Model ASUS ZenWiFi Pro XT12</p>'
        '<p>WiFi 6 (802.11ax) (5GHz-2) : maks. 4804 Mb/s</p>'
        '<p>WiFi 6 (802.11ax) (2,4 GHz): maks. 1148 Mb/s</p>'
        '<p>Porty RJ45 for 2.5G BaseT for WAN x 1, '
        'RJ45 for 2.5G BaseT for LAN x 1, '
        'RJ45 for Gigabits BaseT for LAN x 2</p>'
        '<p>Zasilacz AC Input : 110V~240V(50~60Hz) '
        'DC Output : 19 V with max. 2.37 A current / '
        '19.5 V with max. 2.31 A current</p>'
        '<p>Wymiary produktu 115 x 115 x 241mm</p>'
        '</body></html>';
    final fields = parseSpecPage(
      html,
      manufacturer: 'ASUS',
      model: 'ZenWiFi Pro XT12',
      sourceUrl: 'https://www.asus.com/pl/networking-iot-servers/whole-home-mesh-systems/asus-zenwifi/asus-zenwifi-pro-xt12/techspec/',
    );
    expect(fields['Zasilanie'], contains('110–240 V'));
    expect(fields['Zasilanie'], contains('19 V / 2.37 A'));
    expect(fields['Zasilanie'], contains('19.5 V / 2.31 A'));
    expect(
      extractPower(
        'AC Input : 110V~240V(50~60Hz) DC Output : 19 V with max. 2.37 A current',
      ),
      contains('19 V / 2.37 A'),
    );
  });

  test('ASUS wsparcie: helpdesk_manual i PDF dlcdnets', () {
    final urls = manufacturerSupportManualUrls(
      sourceUrl: 'https://www.asus.com/pl/networking-iot-servers/whole-home-mesh-systems/asus-zenwifi/asus-zenwifi-pro-xt12/techspec/',
      manufacturer: 'ASUS',
      model: 'ZenWiFi Pro XT12',
    );
    expect(urls.any((u) => u.contains('helpdesk_manual')), isTrue);
    expect(
      isManufacturerUrl(
        'https://dlcdnets.asus.com/pub/ASUS/wireless/ZenWIFI%20Pro%20XT12/E22786_ZenWiFi_Pro_XT12_UM_WEB.pdf?model=ZenWIFI%20Pro%20XT12',
        manufacturer: 'ASUS',
        model: 'ZenWiFi Pro XT12',
      ),
      isTrue,
    );
    final links = extractManufacturerPdfLinks(
      '<a href="https://dlcdnets.asus.com/pub/ASUS/wireless/ZenWIFI%20Pro%20XT12/E22786_ZenWiFi_Pro_XT12_UM_WEB.pdf?model=ZenWIFI%20Pro%20XT12">Manual</a>',
      baseUrl: urls.first,
      manufacturer: 'ASUS',
      model: 'ZenWiFi Pro XT12',
    );
    expect(links.single, contains('dlcdnets.asus.com'));
  });

  test(
    'PDF producenta: linki datasheet, inne modele i posrednie odrzucone',
    () {
      const html =
          '<a href="/pl/support/rt-ax58u-datasheet.pdf">Datasheet</a>'
          '<a href="https://www.asus.com/pl/rt-ax53u-manual.pdf">Manual RT-AX53U</a>'
          '<a href="https://example.com/rt-ax58u-datasheet.pdf">sklep</a>'
          '<a href="/pl/rt-ax58u-firmware.pdf">Firmware notes</a>';
      final links = extractManufacturerPdfLinks(
        html,
        baseUrl: 'https://www.asus.com/pl/networking/rt-ax58u/',
        manufacturer: 'ASUS',
        model: 'RT-AX58U',
      );
      expect(links.first, contains('rt-ax58u-datasheet.pdf'));
      expect(links.any((l) => l.contains('example.com')), isFalse);
      expect(
        pdfMatchesModel(
          url: 'https://www.asus.com/pl/rt-ax53u-manual.pdf',
          text: 'ASUS RT-AX53U User Manual Power Supply 12V/2A',
          manufacturer: 'ASUS',
          model: 'RT-AX58U',
        ),
        isFalse,
      );
      expect(
        pdfMatchesModel(
          url: 'https://example.com/rt-ax58u.pdf',
          text: 'ASUS RT-AX58U datasheet',
          manufacturer: 'ASUS',
          model: 'RT-AX58U',
        ),
        isFalse,
      );
    },
  );

  test('tekst PDF i laczenie pol strona + PDF', () {
    final content =
        'BT (ASUS RT-AX58U Datasheet) Tj '
        '(Power Supply: 12V/2A) Tj '
        '(Ethernet Ports 1x Gigabit WAN 4x Gigabit LAN) Tj '
        '(Dimensions 224 x 160 x 56 mm) Tj '
        '(Antenna 4 external antennas 5 dBi) Tj '
        '(Weight 0.54 kg) Tj '
        '(Operating Temperature 0 to 40 °C) Tj ET';
    final compressed = ZLibEncoder().convert(utf8.encode(content));
    final pdf = <int>[
      ...utf8.encode(
        '%PDF-1.4\n1 0 obj\n<< /Length ${compressed.length} /Filter /FlateDecode >>\nstream\n',
      ),
      ...compressed,
      ...utf8.encode('\nendstream\nendobj\n%%EOF'),
    ];
    final text = extractPdfText(pdf);
    expect(text, contains('RT-AX58U'));
    expect(text, contains('12V/2A'));
    final pdfFields = parseSpecText(
      text,
      manufacturer: 'ASUS',
      model: 'RT-AX58U',
    );
    expect(pdfFields['Zasilanie'], contains('12 V'));
    expect(pdfFields['Porty LAN'], '4 × 1 Gb/s');
    expect(pdfFields['Anteny'], contains('dBi'));
    final merged = mergeSpecFields(const {
      'Generacja WiFi': 'WiFi 6',
      'Pasma i prędkości': '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s',
    }, pdfFields);
    expect(merged.fields['Zasilanie'], contains('12 V'));
    expect(merged.sources['Zasilanie'], 'PDF producenta');
    expect(merged.sources['Generacja WiFi'], 'strona producenta');
  });

  test('online: zasilanie uzupelnione z PDF producenta do tabeli', () async {
    final content =
        'BT (ASUS RT-AX58U Datasheet) Tj '
        '(Power Supply: 12V/2A) Tj '
        '(Dimensions 224 x 160 x 56 mm) Tj ET';
    final compressed = ZLibEncoder().convert(utf8.encode(content));
    final pdf = <int>[
      ...utf8.encode('%PDF-1.4\nstream\n'),
      ...compressed,
      ...utf8.encode('\nendstream\n%%EOF'),
    ];
    final result = await fetchOnlineSpec(
      manufacturer: 'ASUS',
      model: 'RT-AX58U',
      fetcher: (uri) async {
        if (uri.host.contains('google')) {
          return '<a href="/url?q=https%3A%2F%2Fwww.asus.com%2Fpl%2Fnetworking%2Frt-ax58u%2Ftechspec%2F&sa=U">asus</a>';
        }
        if (uri.host.contains('asus.com')) {
          return '<html><head><title>RT-AX58U | ASUS</title></head><body>'
              'Wi-Fi 6 2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s '
              '<a href="/pl/support/rt-ax58u-datasheet.pdf">Datasheet PDF</a>'
              '</body></html>';
        }
        return null;
      },
      bytesFetcher: (uri) async =>
          uri.toString().contains('datasheet.pdf') ? pdf : null,
    );
    expect(result.spec?.fields['Zasilanie'], contains('12 V'));
    expect(result.spec?.pdfUrl, contains('rt-ax58u-datasheet.pdf'));
    expect(result.spec?.fieldSources['Zasilanie'], 'PDF producenta');
    expect(result.diagnostic, contains('Wybrany PDF producenta'));
    expect(result.diagnostic, contains('Pola uzupełnione z PDF'));
    final entry = hardwareSpecFromOnlineSpec(result.spec!);
    expect(entry?.power, contains('12 V'));
    expect(entry?.pdfUrl, contains('datasheet.pdf'));
    expect(entry?.sourceNote, contains('PDF producenta'));
  });
}
