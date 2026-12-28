import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montersieci_wifi_tester/main.dart';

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
  });
}
