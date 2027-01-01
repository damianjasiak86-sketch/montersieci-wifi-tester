import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:montersieci_wifi_tester/hardware_db.dart';

void main() {
  tearDown(() {
    // Aktywna baza jest globalna: po teście wracamy do wbudowanej.
    activeHardwareDb = hardwareDb;
    activeHardwareDbVersion = hardwareDbVersion;
    activeHardwareDbDate = hardwareDbDate;
    activeHardwareDbSource = 'wbudowana';
    activeHardwareDbDownloadedAt = null;
    setUserHardwareDb([]);
  });

  group('baza ASUS', () {
    test('ma co najmniej 30 modeli ASUS', () {
      final asus = hardwareDb.where((e) => e.manufacturer == 'ASUS');
      expect(asus.length, greaterThanOrEqualTo(30));
    });

    test('rozpoznaje popularne modele z zapisu UPnP/tabliczki', () {
      expect(matchHardware('ASUS RT-AX58U')?.model, 'RT-AX58U');
      expect(matchHardware('RT-AC66U B1')?.model, 'RT-AC66U B1');
      expect(matchHardware('ASUS ZenWiFi XT8')?.model, 'ZenWiFi XT8');
      expect(matchHardware('TUF-AX5400')?.model, 'TUF-AX5400');
      expect(matchHardware('RT-BE58U')?.wifiGeneration, contains('WiFi 7'));
      expect(matchHardware('ExpertWiFi EBA63')?.poe, contains('802.3af'));
    });

    test('ZenWiFi Pro XT12 ma zasilanie i porty producenta', () {
      final spec = matchHardware('ASUS zenwifi pro xt12');
      expect(spec?.model, 'ZenWiFi Pro XT12');
      expect(spec?.wifiGeneration, 'WiFi 6');
      expect(spec?.power, contains('19 V / 2,37 A'));
      expect(spec?.power, contains('110–240 V'));
      expect(spec?.lanPorts, contains('2,5 Gb/s'));
      expect(spec?.lanPorts, contains('1 Gb/s'));
      expect(spec?.wanPorts, contains('1 × 2,5 Gb/s'));
      expect(spec?.manufacturerUrl, contains('asus-zenwifi-pro-xt12/techspec'));
    });

    test('oznaczenie marketingowe samo nie dopasowuje modelu', () {
      // AX3000/AC1200 to klasy prędkości wielu producentów, nie model.
      expect(matchHardware('AX3000'), isNull);
      expect(matchHardware('AC1200'), isNull);
    });

    test('każdy ASUS ma panel i link producenta', () {
      for (final spec in hardwareDb.where((e) => e.manufacturer == 'ASUS')) {
        expect(
          spec.defaultPanel,
          contains('router.asus.com'),
          reason: spec.model,
        );
        expect(spec.manufacturerUrl, contains('asus.com'), reason: spec.model);
      }
    });
  });

  group('baza JSON z internetu', () {
    String bundleJson({int version = 20270103, int count = 25}) {
      return jsonEncode({
        'version': version,
        'date': '2027-01-01',
        'models': [
          for (var i = 0; i < count; i++)
            {
              'manufacturer': 'Test',
              'model': 'Model-$i',
              'wifiGeneration': 'WiFi 6 (AX3000)',
              'bandsAndSpeeds': '2,4 GHz do 574 Mb/s',
              'ports': '4× LAN 1 Gb/s',
              'defaultPanel': '192.168.1.1',
              'manufacturerUrl': 'https://example.com',
              'aliases': ['Model-$i'],
            },
        ],
      });
    }

    test('parsuje poprawną bazę i wykrywa nowszą wersję', () {
      final bundle = parseHardwareDbJson(bundleJson());
      expect(bundle.models.length, 25);
      expect(isNewerHardwareDb(bundle), isTrue);
      final older = parseHardwareDbJson(bundleJson(version: 20260101));
      expect(isNewerHardwareDb(older), isFalse);
    });

    test('aktywowana baza zastępuje rozpoznawanie', () {
      final bundle = parseHardwareDbJson(bundleJson());
      activateHardwareDb(bundle, source: 'pobrana z internetu');
      expect(activeHardwareDbSource, 'pobrana z internetu');
      expect(matchHardware('Test Model-3')?.model, 'Model-3');
      expect(matchHardware('ASUS RT-AX58U'), isNull);
    });

    test('lokalna baza uzytkownika laczy sie i przezywa aktualizacje', () {
      const entry = HardwareSpec(
        manufacturer: 'Acme',
        model: 'Router X1',
        wifiGeneration: 'WiFi 6',
        bandsAndSpeeds: '2,4 GHz do 574 Mb/s + 5 GHz do 1201 Mb/s',
        ports: '4x LAN 1 Gb/s Ethernet',
        firmware: 'Firmware 1.2.3',
        userAdded: true,
        addedAt: '2027-01-01',
        sourceNote:
            'dodane przez montera, specyfikacja ze strony producenta, '
            '2027-01-01',
        defaultPanel: '192.168.1.1',
        manufacturerUrl: 'https://example.com/router-x1',
      );
      upsertUserHardwareSpec(entry);
      expect(exactHardwareMatch('Acme Router X1')?.userAdded, isTrue);
      expect(searchHardware('Acme Router X1').first.model, 'Router X1');
      expect(matchHardware('Acme Router X1')?.firmware, 'Firmware 1.2.3');
      // Duplikat dokładnego modelu aktualizuje, nie dubluje.
      upsertUserHardwareSpec(entry);
      expect(
        activeHardwareDb.where((e) => e.displayName == 'Acme Router X1'),
        hasLength(1),
      );
      // Aktualizacja bazy z internetu nie kasuje wpisów użytkownika.
      activateHardwareDb(
        parseHardwareDbJson(bundleJson()),
        source: 'pobrana z internetu',
      );
      expect(exactHardwareMatch('Acme Router X1')?.userAdded, isTrue);
      expect(removeUserHardwareSpec('Acme', 'Router X1'), isTrue);
      expect(exactHardwareMatch('Acme Router X1'), isNull);
    });

    test('odrzuca uszkodzony JSON i podejrzanie małą bazę', () {
      expect(() => parseHardwareDbJson('nie json'), throwsFormatException);
      expect(
        () => parseHardwareDbJson(bundleJson(count: 3)),
        throwsFormatException,
      );
      expect(
        () => parseHardwareDbJson('{"version":1,"date":"2027-01-01"}'),
        throwsFormatException,
      );
    });

    test('odrzuca model bez wymaganych pól i duplikaty', () {
      final bad = jsonDecode(bundleJson()) as Map<String, dynamic>;
      (bad['models'] as List).first.remove('model');
      expect(() => parseHardwareDbJson(jsonEncode(bad)), throwsFormatException);
      final dup = jsonDecode(bundleJson()) as Map<String, dynamic>;
      (dup['models'] as List)[1] = (dup['models'] as List).first;
      expect(() => parseHardwareDbJson(jsonEncode(dup)), throwsFormatException);
    });

    test('wbudowana baza przechodzi własną walidację JSON', () {
      final raw = jsonEncode(
        HardwareDbBundle(
          version: hardwareDbVersion,
          date: hardwareDbDate,
          models: hardwareDb,
        ).toJson(),
      );
      final parsed = parseHardwareDbJson(raw);
      expect(parsed.models.length, hardwareDb.length);
      expect(
        parsed.models.where((e) => e.manufacturer == 'ASUS').length,
        greaterThanOrEqualTo(40),
      );
    });

    test('baza ma Cisco i innych producentow swiatowych', () {
      expect(hardwareDb.length, greaterThanOrEqualTo(250));
      for (final brand in [
        'Cisco',
        'Cisco Meraki',
        'Aruba',
        'Ruckus',
        'Fortinet',
        'Teltonika',
        'TP-Link',
        'Netgear',
        'D-Link',
        'Linksys',
        'Mercusys',
        'Xiaomi',
        'Huawei',
        'FRITZ!',
        'MikroTik',
        'Ubiquiti',
      ]) {
        expect(
          hardwareDb.where((e) => e.manufacturer == brand).length,
          greaterThanOrEqualTo(3),
          reason: brand,
        );
      }
      expect(matchHardware('Cisco RV340')?.model, 'RV340');
      expect(matchHardware('Meraki MR46')?.manufacturer, 'Cisco Meraki');
    });

    test('wyszukiwarka odporna na zapis i czesciowa nazwe', () {
      expect(searchHardware('asus rt ax58u').first.model, 'RT-AX58U');
      expect(searchHardware('RTAX58U').first.model, 'RT-AX58U');
      expect(searchHardware('cisco rv340').first.model, 'RV340');
      expect(searchHardware('archer ax').length, greaterThan(3));
      expect(searchHardware('model-ktorego-nie-ma-xyz'), isEmpty);
      // Dokładny model wygrywa z podobnym; inna cyfra to inny model.
      expect(exactHardwareMatch('ASUS RT-AX58U')?.model, 'RT-AX58U');
      expect(exactHardwareMatch('RTAX58U')?.model, 'RT-AX58U');
      expect(exactHardwareMatch('ASUS RT-AX61U'), isNull);
      expect(searchHardware('ASUS RT-AX58U').first.model, 'RT-AX58U');
      expect(
        similarHardware('ASUS RT-AX58U').any((e) => e.model == 'RT-AX58U'),
        isFalse,
      );
      expect(exactHardwareMatch('Deco M4')?.model, 'Deco M4');
      expect(exactHardwareMatch('Deco M5')?.model, 'Deco M5');
      expect(exactHardwareMatch('M4R')?.model, 'Deco M4');
    });
  });
}
