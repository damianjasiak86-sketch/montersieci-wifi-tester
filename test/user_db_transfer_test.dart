import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montersieci_wifi_tester/hardware_db.dart';
import 'package:montersieci_wifi_tester/settings_page.dart';
import 'package:montersieci_wifi_tester/user_db_transfer.dart';

HardwareSpec entry({
  String manufacturer = 'TP-Link',
  String model = 'Deco M4',
  String url = 'https://www.tp-link.com/pl/home-networking/deco/deco-m4/',
}) => HardwareSpec(
  manufacturer: manufacturer,
  model: model,
  wifiGeneration: 'WiFi 5 (AC1200)',
  bandsAndSpeeds: '2,4 GHz do 300 Mb/s + 5 GHz do 867 Mb/s',
  ports: '2× LAN 1 Gb/s Ethernet',
  poe: 'brak',
  power: '12 V/1,2 A',
  userAdded: true,
  addedAt: '2027-01-01',
  sourceNote:
      'dodane przez montera, specyfikacja ze strony producenta, 2027-01-01',
  defaultPanel: '192.168.68.1',
  manufacturerUrl: url,
);

void main() {
  tearDown(() => setUserHardwareDb([]));

  group('eksport/import lokalnej bazy', () {
    test('eksport JSON bez danych klienta, import odtwarza wpisy', () {
      final json = exportUserDbJson([
        entry(),
      ], exportedAt: DateTime(2027, 1, 1));
      expect(json, contains('"kind": "montersieci-baza-uzytkownika"'));
      expect(json, contains('Deco M4'));
      expect(json.toLowerCase(), isNot(contains('klient')));
      expect(json.toLowerCase(), isNot(contains('haslo')));
      expect(
        userDbExportFileName(DateTime(2027, 1, 1)),
        'montersieci-baza-2027-01-01.json',
      );

      final result = importUserDbJson(json, existing: const []);
      expect(result.added, 1);
      expect(result.updated, 0);
      expect(result.rejected, 0);
      expect(result.merged.single.displayName, 'TP-Link Deco M4');
      expect(result.merged.single.userAdded, isTrue);
    });

    test('duplikat dokładnego modelu aktualizuje, nie dubluje', () {
      final json = exportUserDbJson([entry()]);
      final result = importUserDbJson(json, existing: [entry()]);
      expect(result.added, 0);
      expect(result.updated, 1);
      expect(result.merged, hasLength(1));
    });

    test('odrzuca źródło pośrednie i wpisy bez specyfikacji z powodem', () {
      final raw = jsonEncode({
        'models': [
          entry(url: 'https://pl.wikipedia.org/wiki/Deco').toJson(),
          {
            'manufacturer': 'Acme',
            'model': 'Pusty',
            'wifiGeneration': '',
            'bandsAndSpeeds': '',
            'ports': '',
            'defaultPanel': '',
            'manufacturerUrl': '',
          },
          entry(model: 'Deco M5').toJson(),
        ],
      });
      final result = importUserDbJson(raw, existing: const []);
      expect(result.added, 1);
      expect(result.rejected, 2);
      expect(result.reasons.join(' '), contains('spoza strony producenta'));
      expect(result.message, contains('odrzucono 2'));
    });

    test('uszkodzony plik rzuca FormatException', () {
      expect(
        () => importUserDbJson('nie json', existing: const []),
        throwsFormatException,
      );
      expect(
        () => importUserDbJson('{"models": 5}', existing: const []),
        throwsFormatException,
      );
    });

    test('aktualizacja wspólnej bazy nie kasuje lokalnej po imporcie', () {
      final result = importUserDbJson(
        exportUserDbJson([entry()]),
        existing: const [],
      );
      setUserHardwareDb(result.merged);
      activateHardwareDb(
        HardwareDbBundle(
          version: 20270102,
          date: '2027-01-01',
          models: [entry(manufacturer: 'Inny', model: 'Router')],
        ),
        source: 'pobrana z internetu',
      );
      addTearDown(() {
        activeHardwareDb = hardwareDb;
        activeHardwareDbVersion = hardwareDbVersion;
        activeHardwareDbDate = hardwareDbDate;
        activeHardwareDbSource = 'wbudowana';
        activeHardwareDbDownloadedAt = null;
      });
      expect(exactHardwareMatch('TP-Link Deco M4')?.userAdded, isTrue);
    });
  });

  group('propozycja do wspólnej bazy', () {
    test('zawiera źródło producenta, bez danych klienta i hasła', () {
      final proposal = buildSharedDbProposal(entry(), at: DateTime(2027, 1, 1));
      expect(proposal.body, contains('TP-Link'));
      expect(proposal.body, contains('Deco M4'));
      expect(proposal.body, contains('tp-link.com'));
      expect(proposal.body, contains('zatwierdzenie'));
      expect(proposal.body.toLowerCase(), isNot(contains('klient')));
      expect(proposal.body.toLowerCase(), isNot(contains('haslo')));
      expect(proposal.issueUrl, contains('github.com'));
      expect(proposal.issueUrl, contains('issues/new'));
      expect(canProposeToSharedDb(entry()), isTrue);
      expect(
        canProposeToSharedDb(
          entry(url: 'https://www.komputerswiat.pl/deco-m4'),
        ),
        isFalse,
      );
    });
  });

  testWidgets('Ustawienia: baza, eksport/import, wspólna baza, dzielenie', (
    tester,
  ) async {
    setUserHardwareDb([entry()]);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SettingsPage(active: true))),
    );
    await tester.pump();
    expect(find.text('Ustawienia'), findsOneWidget);
    expect(find.text('Baza sprzętu'), findsOneWidget);
    expect(find.text('Twoja baza dodanych sprzętów'), findsOneWidget);
    expect(find.text('TP-Link Deco M4'), findsOneWidget);
    expect(find.text('Eksport do pliku'), findsOneWidget);
    expect(find.text('Import z pliku'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Aktualizuj wspólną bazę'), 200);
    expect(find.text('Wspólna baza z internetu'), findsOneWidget);
    expect(find.text('Aktualizacja nie kasuje Twoich modeli'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Dzielenie specyfikacji'), 200);
    expect(find.text('1  propozycja ze źródłem producenta'), findsOneWidget);
    expect(find.text('3  model trafia do wszystkich'), findsOneWidget);
  });
}
