import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montersieci_wifi_tester/main.dart';
import 'package:montersieci_wifi_tester/hardware_db.dart';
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
    await tester.pumpAndSettle();
    expect(find.text('Pomiar'), findsOneWidget);
    expect(find.text('Urządzenia'), findsOneWidget);
    expect(find.text('Sprzęt'), findsOneWidget);
    expect(find.text('Raport'), findsOneWidget);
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
    // Pozwól dokończyć automatyczne rozpoznanie bramy (timery SSH/panelu).
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('splash: ikona bez zmian, pasek widoczny co najmniej 1,5 s', (
    tester,
  ) async {
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        home: SplashPage(ready: true, onFinished: () => finished = true),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    // Pasek widoczny od niskiego procentu, nie dopiero przy 90%.
    final early = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(early.value, lessThan(0.3));
    await tester.pump(const Duration(milliseconds: 500));
    final later = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(later.value, greaterThan(early.value!));
    expect(later.value, lessThan(0.9));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('%'), findsOneWidget);
    expect(finished, isFalse);
    final icon = tester.getSize(find.byType(Image));
    expect(icon.width, 144);
    expect(icon.height, 144);
    await tester.pump(const Duration(milliseconds: 700));
    expect(finished, isFalse);
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 400));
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
    expect(matchHardware('xiaomi,mi-router-4a-gigabit')?.model,
        'Mi Router 4A Gigabit');
    expect(matchHardware('Nieznany Router XYZ123'), isNull);
  });

  testWidgets('Sprzet: sekcja specyfikacji widoczna bez modelu', (tester) async {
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
}
