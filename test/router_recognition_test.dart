import 'package:material_ui/material_ui.dart' hide DataRow;
import 'package:flutter_test/flutter_test.dart';
import 'package:montersieci_wifi_tester/devices.dart';
import 'package:montersieci_wifi_tester/hardware_db.dart';
import 'package:montersieci_wifi_tester/main.dart';
import 'package:montersieci_wifi_tester/score.dart';

void main() {
  group('OCR tabliczki: dopasowanie do bazy', () {
    test('model jako fragment dłuższego tekstu, wielkie litery', () {
      final c = ocrCandidates(
        'TP-LINK TECHNOLOGIES CO. MODEL: ARCHER AX55 '
        'INPUT 12V 1.5A S/N 222A1B2C3D4E MADE IN VIETNAM',
      );
      expect(c.first.spec.model, 'Archer AX55');
      expect(c.first.confidence, 'wysoka');
    });

    test('błędy OCR 5/S, 0/O, 1/I w modelu', () {
      expect(
        ocrCandidates('Model Archer AXSS Ver: 1.0').first.spec.model,
        'Archer AX55',
      );
      expect(
        ocrCandidates('ASUS RT-AXS8U').first.spec.model,
        'RT-AX58U',
      );
      expect(
        matchHardware('FRITZ!Box 759O AX')?.model,
        'FRITZ!Box 7590 AX',
      );
    });

    test('myślniki, spacje i wersja sprzętowa', () {
      expect(
        ocrCandidates('Model: Archer-C7 (EU) Ver:5.0').first.spec.model,
        'Archer C7',
      );
      expect(matchHardware('archer c7 v5')?.model, 'Archer C7');
      expect(matchHardware('RT AX58U')?.model, 'RT-AX58U');
    });

    test('sam zasilacz bez modelu nie zgaduje', () {
      expect(ocrCandidates('Zasilacz 12V 1.5A Made in China'), isEmpty);
      expect(extractModelFromText('Input 100-240V 50/60Hz'), isNull);
    });
  });

  group('OCR tabliczki: model spoza bazy', () {
    test('etykieta Model z modelem spoza bazy', () {
      final e = extractModelFromText(
        'ZTE Corporation Model: ZXHN H388X Input 12V S/N ZTE123456',
      );
      expect(e?.manufacturer, 'ZTE');
      expect(e?.model, 'ZXHN H388X');
    });

    test('marka i model bez etykiety', () {
      final e = extractModelFromText(
        'Huawei WiFi AX2 WS7001-20 Power 12V/1A',
      );
      expect(e?.manufacturer, 'Huawei');
      expect(e?.model, contains('AX2'));
    });

    test('seria Archer spoza bazy', () {
      final e = extractModelFromText('Archer AX23 AX1800 Dual Band');
      expect(e?.model, 'Archer AX23');
    });
  });

  group('panel producenta po zalogowaniu', () {
    test('tytuł panelu z modelem spoza bazy', () {
      final r = parsePanelPage(
        '<html><head><title>Archer AX23</title></head><body>Login</body></html>',
        basis: 'test',
      );
      expect(r?.model, 'Archer AX23');
    });

    test('pola JSON producenta', () {
      final r = parsePanelPage(
        '{"productName":"RT-AX88U","firmwareVersion":"3.0.0.4.388"}',
        basis: 'test',
      );
      expect(r?.model, 'RT-AX88U');
      expect(r?.firmware, '3.0.0.4.388');
    });

    test('wiersze statusu Model/Firmware', () {
      final r = parsePanelPage(
        '<table><tr><td>Model</td><td>DIR-853</td></tr>'
        '<tr><td>Firmware Version</td><td>1.20</td></tr></table>',
        basis: 'test',
      );
      expect(r?.model, 'DIR-853');
      expect(r?.firmware, '1.20');
    });

    test('MikroTik REST', () {
      final r = parseMikrotikRest(
        '{"board-name":"hAP ax3","version":"7.15.3 (stable)"}',
        '{"model":"C53UiG+5HPaxD2HPaxD"}',
      );
      expect(r?.manufacturer, 'MikroTik');
      expect(r?.model, 'C53UiG+5HPaxD2HPaxD');
      expect(r?.firmware, contains('7.15.3'));
    });

    test('diagnostyka nie zawiera hasła ani tokenów', () {
      final d = sanitizeDiagnostic(
        '<p>password: tajne123 sysauth=abc '
        'token=0123456789abcdef0123456789abcdef0123456789</p>',
      );
      expect(d, isNot(contains('tajne123')));
      expect(d, isNot(contains('0123456789abcdef')));
    });

    test('identifyRouter: model spoza bazy z tytułu panelu', () {
      final ident = identifyRouter(
        panel: const PanelInfo(title: 'TP-Link Archer AX999', path: '/'),
      );
      expect(ident.model, 'Archer AX999');
      expect(ident.spec, isNull);
    });
  });

  testWidgets('specyfikacja: długie wartości nie rozjeżdżają wierszy', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                DataRow(
                  label: 'Generacja WiFi',
                  value: 'WiFi 6',
                  source: DataSource.inferred,
                ),
                Divider(height: 1),
                DataRow(
                  label: 'Pasma i maksymalne prędkości',
                  value:
                      '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s + '
                      '6 GHz do 5760 Mb/s (BE9300, bardzo długa wartość)',
                  source: DataSource.inferred,
                ),
                Divider(height: 1),
                DataRow(
                  label: 'Porty LAN/WAN',
                  value:
                      '4× LAN 2,5 Gb/s, 1× WAN 2,5 Gb/s, 2× USB 3.0, '
                      '1× SFP+ 10 Gb/s, konsola szeregowa',
                  source: DataSource.inferred,
                ),
                Divider(height: 1),
                DataRow(
                  label: 'Strona producenta',
                  value:
                      'https://www.tp-link.com/pl/home-networking/'
                      'wifi-router/archer-ax55/specifications/',
                  source: DataSource.inferred,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Etykieta zachowuje swoją kolumnę, wartość zawija się obok niej.
    final labelRect = tester.getRect(find.text('Pasma i maksymalne prędkości'));
    final valueRect = tester.getRect(
      find.textContaining('2,4 GHz do 574'),
    );
    expect(valueRect.left, greaterThan(labelRect.right));
    expect(valueRect.right, lessThanOrEqualTo(360));
  });

  group('rozpoznanie automatyczne bez podawania modelu', () {
    test('kod węzła Deco i Orbi z UPnP mapuje na nazwę handlową', () {
      expect(matchHardware('TP-LINK X20R 1.0')?.model, 'Deco X20');
      expect(matchHardware('NETGEAR RBS750')?.model, contains('Orbi'));
      expect(ocrCandidates('Model: M4R Ver 1.0').first.spec.model, 'Deco M4');
    });

    test('model operatora z tabliczki spoza bazy', () {
      final e = extractModelFromText(
        'Orange FunBox 6 Sagemcom Model: FunBox 6 Input 12V',
      );
      expect(e?.model, contains('FunBox'));
      final zte = extractModelFromText('ZTE ZXHN H388X Input 12V');
      expect(zte?.manufacturer, 'ZTE');
      expect(zte?.model, contains('H388X'));
    });

    test('panel producenta: pola JS/XML i wersja sprzętowa', () {
      final asus = parsePanelPage(
        "productid='RT-AX58U'; firmware='3.0.0.4'; hw_version='A1';",
        basis: 'test',
      );
      expect(asus?.model, 'RT-AX58U');
      expect(asus?.boardName, contains('A1'));
      final dlink = parsePanelPage(
        '<GetDeviceSettings><ModelName>DIR-853</ModelName>'
        '<FirmwareVersion>1.20</FirmwareVersion></GetDeviceSettings>',
        basis: 'test',
      );
      expect(dlink?.model, 'DIR-853');
    });

    test('identifyRouter łączy SSID, porty i usługi', () {
      final ident = identifyRouter(
        ssid: 'Orange_FunBox6-1234',
        gateway: '192.168.1.1',
        openPorts: const [80, 443],
        services: const ['_http._tcp'],
      );
      expect(ident.model, contains('FunBox'));
      final mikrotik = identifyRouter(openPorts: const [8291]);
      expect(mikrotik.manufacturer, 'MikroTik');
      expect(mikrotik.model, isNull);
    });

    test('favicon hash stabilny i diagnostyka bez hasła', () {
      expect(faviconHashOf([1, 2, 3]), faviconHashOf([1, 2, 3]));
      expect(faviconHashOf([1, 2, 3]), isNot(faviconHashOf([1, 2, 4])));
      final d = sanitizeDiagnostic('login_passwd=sekret token=abc');
      expect(d, isNot(contains('sekret')));
    });
  });
}
