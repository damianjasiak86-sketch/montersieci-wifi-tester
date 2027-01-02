import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montersieci_wifi_tester/devices.dart';
import 'package:montersieci_wifi_tester/main.dart';
import 'package:montersieci_wifi_tester/hardware_db.dart';
import 'package:montersieci_wifi_tester/network_info.dart';
import 'package:montersieci_wifi_tester/online_spec.dart';
import 'package:montersieci_wifi_tester/router_identity.dart';
import 'package:montersieci_wifi_tester/score.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('pl.montersieci/network'),
          (call) async {
            if (call.method == 'consumeFirstRun') return false;
            return <String, Object?>{
              'ssid': 'Klient-5G',
              'rssiDbm': -48,
              'frequencyMhz': 5220,
              'wifiStandard': 6,
              'security': 'WPA3',
              'ipAddress': '192.168.1.123',
              'prefixLength': 24,
              'gateway': '192.168.1.1',
              'dnsServers': ['192.168.1.1', '8.8.8.8'],
              'pingMs': 2.0,
              'jitterMs': 1.0,
              'lossPercent': 0.0,
            };
          },
        );
  });

  testWidgets('szkielet: nawigacja, SSID i ocena wstepna', (tester) async {
    await tester.pumpWidget(const MonterSieciApp());
    // Splash z paskiem krokowym trwa kilka sekund; przeczekaj go.
    for (var i = 0; i < 60 && find.text('Pomiar').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump();
    expect(find.text('Pomiar'), findsOneWidget);
    expect(find.text('Urządzenia'), findsOneWidget);
    expect(find.text('Sprzęt'), findsOneWidget);
    expect(find.text('Raport'), findsOneWidget);
    // Ustawienia u góry pod kołem zębatym, nie w dolnej nawigacji.
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Ustawienia'),
      ),
      findsNothing,
    );
    expect(find.text('Ocena wstępna'), findsOneWidget);
    expect(find.text('SSID sieci:'), findsOneWidget);
    expect(find.text('Klient-5G'), findsOneWidget);
    expect(find.text('WiFi 6'), findsWidgets);
    expect(find.text('Siła sygnału'), findsOneWidget);
    expect(find.textContaining('-48'), findsOneWidget);
    expect(find.text('niedostępna'), findsNothing);
    expect(find.text('brak punktów pomiaru'), findsOneWidget);
    expect(find.text('Pasmo'), findsOneWidget);
    expect(find.text('Kanał'), findsOneWidget);
    expect(find.text('Ping do bramy'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Zobacz poszczególne wyniki oceny'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Zobacz poszczególne wyniki oceny'), findsOneWidget);
    expect(find.text('Nowy pomiar'), findsOneWidget);
    // Adres IP z maską w jednej linii, DNS każdy w osobnej linii.
    expect(find.text('192.168.1.123/24'), findsOneWidget);
    expect(find.text('8.8.8.8'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Ustawienia'), findsWidgets);
    expect(find.text('Baza sprzętu'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Pozwól dokończyć automatyczne rozpoznanie bramy (timery SSH/panelu).
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('splash: pasek rosnie krokami od niskiego procentu', (
    tester,
  ) async {
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        home: SplashPage(ready: true, onFinished: () => finished = true),
      ),
    );
    // Po pierwszej klatce procent jest niski (pauza przed startem),
    // nie przy 90% jak przy animacji liczonej z czasu sciennego.
    await tester.pump(const Duration(milliseconds: 100));
    final early = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(early.value, lessThan(0.1));
    expect(find.textContaining('%'), findsOneWidget);
    final icon = tester.getSize(find.byType(Image));
    expect(icon.width, 144);
    expect(icon.height, 144);
    // Procent rosnie o stale kroki przy kolejnych tickach.
    await tester.pump(const Duration(milliseconds: 700));
    final later = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(later.value, greaterThan(early.value!));
    expect(later.value, lessThan(0.5));
    expect(finished, isFalse);
    // Do 100% potrzeba kolejnych tickow; splash nie konczy sie od razu.
    for (var i = 0; i < 60 && !finished; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('100%'), findsOneWidget);
    expect(finished, isTrue);
  });

  testWidgets('Sprzet: wiersz Model rowny, wyjasnienie pelna szerokoscia', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(14),
            child: HardwareRow(
              label: 'Model',
              value: 'nie wykryto',
              source: DataSource.noMeasurement,
              detail:
                  'Modelu nie wykryto bez logowania do routera. OpenWrt '
                  'zastepuje oprogramowanie producenta, a strona logowania '
                  'LuCI nie podaje modelu sprzetu.',
            ),
          ),
        ),
      ),
    );
    expect(find.text('nie wykryto'), findsOneWidget);
    final detail = tester.getSize(find.textContaining('Modelu nie wykryto'));
    // Wyjasnienie zajmuje prawie cala szerokosc karty, nie jest zbite z lewej.
    expect(detail.width, greaterThan(300));
  });

  test('dopasowanie modelu OpenWrt board_name do bazy', () {
    expect(matchHardware('tplink,archer-c7-v5')?.model, 'Archer C7');
    expect(matchHardware('GL.iNet GL-AR750S')?.model, contains('GL-AR750S'));
    expect(
      matchHardware('xiaomi,mi-router-4a-gigabit')?.model,
      'Mi Router 4A Gigabit',
    );
    expect(matchHardware('Nieznany Router XYZ123'), isNull);
  });

  testWidgets('Sprzet: sekcja specyfikacji widoczna bez modelu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: HardwarePage(network: null, scanResult: null)),
      ),
    );
    await tester.pump();
    expect(
      find.text('Informacje o sprzęcie / Specyfikacja producenta'),
      findsOneWidget,
    );
    expect(find.textContaining('Specyfikacja pojawi się'), findsOneWidget);
  });

  testWidgets(
    'Sprzet: zapisany router nie przechodzi na inna siec o tej samej bramie',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const morning = CurrentNetwork(
        ssid: 'Dom',
        bssid: 'aa:bb:cc:dd:ee:01',
        gateway: '192.168.1.1',
      );
      const evening = CurrentNetwork(
        ssid: 'Dom',
        bssid: 'aa:bb:cc:dd:ee:02',
        gateway: '192.168.1.1',
      );
      final morningIdentity = RouterNetworkIdentity.fromNetwork(
        ssid: morning.ssid,
        bssid: morning.bssid,
        gateway: morning.gateway,
      );
      final store = <String, String>{
        morningIdentity.primaryStorageKey!: jsonEncode({
          'manufacturer': 'Acme',
          'model': 'RouterPoranny123',
          'manualModel': '',
          'source': 'odczytane po zalogowaniu do routera, tylko odczyt',
          'identity': morningIdentity.toJson(),
        }),
        // Stary globalny zapis sprzed poprawki: ma byc ignorowany.
        'hardware:manualManufacturer': 'Acme',
        'hardware:manualModelText': 'RouterPoranny123',
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('pl.montersieci/network'),
            (call) async {
              switch (call.method) {
                case 'getString':
                  return store[(call.arguments as Map)['key']];
                case 'setString':
                  final args = call.arguments as Map;
                  store[args['key'] as String] = args['value'] as String;
                  return null;
                case 'readArpTable':
                  return <Object?>[];
                default:
                  return null;
              }
            },
          );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HardwarePage(network: morning, scanResult: null),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('RouterPoranny123'), findsWidgets);

      // Wieczorny router: ten sam SSID i adres bramy, inny BSSID.
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HardwarePage(network: evening, scanResult: null),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('RouterPoranny123'), findsNothing);
      expect(find.text('nie wykryto'), findsWidgets);
      // Pozwol dokonczyc rozpoznawanie panelu (timery).
      await tester.pump(const Duration(seconds: 10));
    },
  );

  test('systemy app-only: Deco tak, Orbi i AiMesh z panelem nie', () {
    final deco = appManagedSystem(
      spec: matchHardware('TP-LINK M4R 1.0'),
      manufacturer: 'TP-LINK',
      model: 'Deco M4 (M4R 1.0)',
    );
    expect(deco?.value, 'zarządzane aplikacją Deco');
    expect(deco?.explanation, contains('aplikacji TP-Link Deco'));
    expect(deco?.explanation, contains('nie loguje się do konta Deco'));
    expect(
      appManagedSystem(manufacturer: 'Netgear', model: 'Orbi RBK752'),
      isNull,
    );
    expect(
      appManagedSystem(manufacturer: 'ASUS', model: 'ZenWiFi XD4'),
      isNull,
    );
    expect(
      appManagedSystem(manufacturer: 'TP-Link', model: 'Archer AX55'),
      isNull,
    );
  });

  testWidgets(
    'Sprzet: Deco M4 oprogramowanie z aplikacji, bez logowania do panelu',
    (tester) async {
      tester.view.physicalSize = const Size(800, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('pl.montersieci/network'),
            (call) async {
              if (call.method == 'readArpTable') return <Object?>[];
              return null;
            },
          );
      final gateway = NetworkDevice(ip: '192.168.68.1')
        ..isGateway = true
        ..responds = true
        ..manufacturer = 'TP-LINK'
        ..modelName = 'M4R 1.0';
      const network = CurrentNetwork(
        ssid: 'Dom',
        bssid: 'aa:bb:cc:dd:ee:03',
        gateway: '192.168.68.1',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HardwarePage(
              network: network,
              scanResult: ScanResult(
                devices: [gateway],
                subnetDescription: '192.168.68.0/24',
                checkedHosts: 254,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('Deco M4 (M4R 1.0)'), findsWidgets);
      expect(find.text('zarządzane aplikacją Deco'), findsWidgets);
      expect(find.text('wnioskowane'), findsWidgets);
      expect(find.textContaining('Deco nie ma panelu WWW'), findsWidgets);
      expect(
        find.textContaining('Logowanie przez aplikację TP-Link Deco'),
        findsOneWidget,
      );
      expect(
        find.text('Zaloguj się do routera, aby poznać sprzęt'),
        findsNothing,
      );
      // Pozwol dokonczyc rozpoznawanie panelu (timery).
      await tester.pump(const Duration(seconds: 10));
    },
  );

  testWidgets('Sprzet: zwykly router nadal ma przycisk logowania', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: HardwarePage(network: null, scanResult: null)),
      ),
    );
    await tester.pump();
    expect(
      find.text('Zaloguj się do routera, aby poznać sprzęt'),
      findsOneWidget,
    );
  });

  testWidgets('Sprzet: przycisk Szukaj i model spoza bazy', (tester) async {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: HardwarePage(network: null, scanResult: null)),
      ),
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Szukaj'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Szukaj'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Model routera'),
      'Cisco RV340',
    );
    await tester.tap(find.text('Szukaj'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Znaleziono w bazie:'), findsOneWidget);
    expect(find.text('Cisco RV340'), findsWidgets);

    await tester.enterText(
      find.widgetWithText(TextField, 'Model routera'),
      'NieznanyModel XYZ123',
    );
    await tester.tap(find.text('Szukaj'));
    await tester.pumpAndSettle();
    expect(find.textContaining('nie ma w bazie sprzętu'), findsOneWidget);
    expect(find.text('Pobierz specyfikację online'), findsWidgets);
    await tester.tap(find.text('Zapisz ten model ręcznie bez specyfikacji'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('NieznanyModel XYZ123'), findsWidgets);
  });

  testWidgets('Sprzet: zrodla i diagnostyka zwiniete, rozwijane dotknieciem', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: HardwarePage(network: null, scanResult: null)),
      ),
    );
    await tester.pump();
    expect(find.text('Źródła i podstawy rozpoznania'), findsOneWidget);
    expect(find.text('Diagnostyka rozpoznania'), findsOneWidget);
    // Treść diagnostyki i kopiowanie dopiero po rozwinięciu.
    expect(find.text('Kopiuj diagnostykę'), findsNothing);
    expect(find.textContaining('Sygnały z sieci i dopasowanie'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Diagnostyka rozpoznania'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Diagnostyka rozpoznania'));
    await tester.pumpAndSettle();
    expect(find.text('Kopiuj diagnostykę'), findsOneWidget);
    expect(find.textContaining('Sygnały z sieci i dopasowanie'), findsWidgets);
  });

  testWidgets('Sprzet: podobny model nie zastępuje wpisanego spoza bazy', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 5000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: HardwarePage(network: null, scanResult: null)),
      ),
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Szukaj'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Model routera'),
      'ASUS RT-AX58',
    );
    await tester.tap(find.text('Szukaj'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Wpisany model:'), findsOneWidget);
    expect(find.text('Pobierz specyfikację online'), findsWidgets);
    expect(
      find.text('Zapisz ten model ręcznie bez specyfikacji'),
      findsOneWidget,
    );
    expect(find.textContaining('Podobne w bazie'), findsWidgets);
    expect(find.textContaining('Dokładny model:'), findsNothing);
    // Dokładny model jest oznaczony i pierwszy.
    await tester.enterText(
      find.widgetWithText(TextField, 'Model routera'),
      'ASUS RT-AX58U',
    );
    await tester.tap(find.text('Szukaj'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Dokładny model: ASUS RT-AX58U'),
      findsOneWidget,
    );
  });
  testWidgets('Sprzet: specyfikacja online w tabeli i przycisk Dodaj do bazy', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    setUserHardwareDb([]);
    addTearDown(() => setUserHardwareDb([]));
    const network = CurrentNetwork(
      ssid: 'Dom',
      bssid: 'aa:bb:cc:dd:ee:03',
      gateway: '192.168.1.1',
    );
    final identity = RouterNetworkIdentity.fromNetwork(
      ssid: network.ssid,
      bssid: network.bssid,
      gateway: network.gateway,
    );
    const online = OnlineSpec(
      manufacturer: 'ASUS',
      model: 'RT-AX58U',
      sourceUrl: 'https://www.asus.com/pl/networking/rt-ax58u/techspec/',
      sourceName: 'RT-AX58U | ASUS',
      fetchedAt: '2027-01-01',
      fields: {
        'Generacja WiFi': 'WiFi 6',
        'Pasma i prędkości': '2,4 GHz do 574 Mb/s + 5 GHz do 2402 Mb/s',
        'Porty': '4x LAN 1 Gb/s Ethernet',
        'PoE': 'brak',
        'Zasilanie': '12 V / 1,5 A',
        'Wymiary': '224 x 160 x 41 mm',
        'Oprogramowanie': 'ASUSWRT firmware 3.0.0.4',
        'Domyślny adres panelu': '192.168.1.1',
      },
      links: ['https://www.asus.com/pl/networking/rt-ax58u/techspec/'],
    );
    final store = <String, String>{
      identity.primaryStorageKey!: jsonEncode({
        'manufacturer': 'ASUS',
        'model': 'RT-AX58U',
        'manualModel': 'ASUS RT-AX58U',
        'source': 'wpisane ręcznie przez montera',
        'identity': identity.toJson(),
      }),
      onlineSpecCacheKey('ASUS', 'RT-AX58U'): jsonEncode(online.toJson()),
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('pl.montersieci/network'),
          (call) async {
            switch (call.method) {
              case 'getString':
                return store[(call.arguments as Map)['key']];
              case 'setString':
                final args = call.arguments as Map;
                store[args['key'] as String] = args['value'] as String;
                return null;
              case 'readArpTable':
                return <Object?>[];
              default:
                return null;
            }
          },
        );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: HardwarePage(network: network, scanResult: null)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    // Model jest w bazie offline, a mimo to pola online i wiersz
    // oprogramowania muszą być w tabeli wyników.
    expect(find.text('Oprogramowanie'), findsWidgets);
    expect(find.textContaining('ASUSWRT firmware'), findsWidgets);
    expect(find.textContaining('574 Mb/s'), findsWidgets);
    expect(find.textContaining('224 x 160'), findsOneWidget);
    expect(find.text('Porty LAN'), findsOneWidget);
    expect(find.text('Porty WAN'), findsOneWidget);
    expect(find.textContaining('4 × 1 Gb/s'), findsWidgets);
    expect(
      find.textContaining('Pobrane online ze strony producenta'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Dodaj do bazy danych'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Dodaj do bazy danych'), findsOneWidget);
    await tester.tap(find.text('Dodaj do bazy danych'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Dodano do bazy danych'), findsWidgets);
    expect(exactHardwareMatch('ASUS RT-AX58U')?.userAdded, isTrue);
    // Po dodaniu przycisk nie znika: status i aktualizacja wpisu.
    expect(find.text('W Twojej bazie danych'), findsOneWidget);
    expect(find.text('Aktualizuj wpis w bazie danych'), findsOneWidget);
    expect(store['hardwareDb:userModelsJson'], contains('RT-AX58U'));
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('Urzadzenia: diagnostyka skanu zwinieta, rozwijana dotknieciem', (
    tester,
  ) async {
    const network = CurrentNetwork(
      ssid: 'Klient-5G',
      ipAddress: '192.168.1.123',
      prefixLength: 24,
      gateway: '192.168.1.1',
    );
    final device = NetworkDevice(ip: '192.168.1.50')
      ..responds = true
      ..detectionBasis.add('wpis ARP po skanie');
    final result = ScanResult(
      devices: [device],
      subnetDescription: 'Skanuję 192.168.1.0/24 (254 adresów).',
      checkedHosts: 254,
      networkFingerprint: scanNetworkKeyOf(network),
      diagnostics: const ScanDiagnostics(
        phoneIp: '192.168.1.123',
        gatewayIp: '192.168.1.1',
        range: '192.168.1.0/24',
        arpEntries: 3,
        foundDevices: 1,
        checkedHosts: 254,
        durationMs: 30000,
        secondPassHosts: 250,
        secondPassFound: 1,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DevicesPage(
            network: network,
            scanResult: result,
            onScanResult: (_) {},
            onRefreshNetwork: () async {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Znaleziono urządzeń: 1'), findsOneWidget);
    expect(find.text('Diagnostyka skanu'), findsOneWidget);
    // Szczegóły i kopiowanie dopiero po rozwinięciu.
    expect(find.text('Kopiuj diagnostykę skanu'), findsNothing);
    await tester.tap(find.text('Diagnostyka skanu'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Druga wolniejsza próba'), findsOneWidget);
    expect(find.text('Kopiuj diagnostykę skanu'), findsOneWidget);
    // Urządzenie wykryte jedną metodą jest na liście z podstawą.
    await tester.scrollUntilVisible(
      find.textContaining('wpis ARP po skanie'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('wpis ARP po skanie'), findsWidgets);
  });
}
