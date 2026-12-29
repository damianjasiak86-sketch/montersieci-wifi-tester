import 'package:flutter_test/flutter_test.dart';
import 'package:montersieci_wifi_tester/router_identity.dart';

void main() {
  group(
    'tozsamosc sieci routera (regresja: stary router po zmianie sieci)',
    () {
      test('inny BSSID przy tym samym SSID i bramie to inny router', () {
        final morning = RouterNetworkIdentity.fromNetwork(
          ssid: 'Dom',
          bssid: 'aa:bb:cc:dd:ee:01',
          gateway: '192.168.1.1',
        );
        final evening = RouterNetworkIdentity.fromNetwork(
          ssid: 'Dom',
          bssid: 'aa:bb:cc:dd:ee:02',
          gateway: '192.168.1.1',
        );
        expect(morning.fingerprint, isNot(evening.fingerprint));
        expect(morning.primaryStorageKey, isNot(evening.primaryStorageKey));
        expect(evening.conflictsWith(morning), isTrue);
      });

      test('ta sama siec daje ten sam klucz zapisu', () {
        final a = RouterNetworkIdentity.fromNetwork(
          ssid: '"Dom"',
          bssid: 'AA-BB-CC-DD-EE-01',
          gateway: '192.168.1.1',
        );
        final b = RouterNetworkIdentity.fromNetwork(
          ssid: 'Dom',
          bssid: 'aa:bb:cc:dd:ee:01',
          gateway: '192.168.1.1',
        );
        expect(a.fingerprint, b.fingerprint);
        expect(a.primaryStorageKey, b.primaryStorageKey);
        expect(a.conflictsWith(b), isFalse);
      });

      test('placeholder BSSID nie wiaze zapisu, liczy sie SSID i brama', () {
        final a = RouterNetworkIdentity.fromNetwork(
          ssid: 'Klient A',
          bssid: '02:00:00:00:00:00',
          gateway: '192.168.1.1',
        );
        final b = RouterNetworkIdentity.fromNetwork(
          ssid: 'Klient B',
          bssid: '02:00:00:00:00:00',
          gateway: '192.168.1.1',
        );
        expect(a.bssid, isNull);
        expect(a.fingerprint, isNot(b.fingerprint));
        expect(a.conflictsWith(b), isTrue);
      });

      test('inny MAC bramy przy tym samym SSID i bramie to inny router', () {
        final saved = RouterNetworkIdentity.fromNetwork(
          ssid: 'Dom',
          gateway: '192.168.1.1',
          gatewayMac: 'aa:bb:cc:dd:ee:01',
        );
        final current = RouterNetworkIdentity.fromNetwork(
          ssid: 'Dom',
          gateway: '192.168.1.1',
          gatewayMac: 'aa:bb:cc:dd:ee:99',
        );
        expect(current.conflictsWith(saved), isTrue);
      });

      test('brak MAC po jednej stronie nie jest konfliktem', () {
        final saved = RouterNetworkIdentity.fromNetwork(
          ssid: 'Dom',
          bssid: 'aa:bb:cc:dd:ee:01',
          gateway: '192.168.1.1',
        );
        final current = saved.withGatewayMac('aa:bb:cc:dd:ee:02');
        expect(current.conflictsWith(saved), isFalse);
        expect(current.fingerprint, saved.fingerprint);
      });

      test('klucze zapisu od najmocniejszego do najslabszego', () {
        final identity = RouterNetworkIdentity.fromNetwork(
          ssid: 'Dom',
          bssid: 'aa:bb:cc:dd:ee:01',
          gateway: '192.168.1.1',
        );
        expect(identity.storageKeys.length, 3);
        expect(identity.storageKeys.first, contains('bssid:'));
        expect(identity.storageKeys.last, 'hardware:router:gw:192.168.1.1');
      });

      test('MAC bramy z tabeli ARP, placeholdery odrzucane', () {
        final entries = [
          {'ip': '192.168.1.50', 'mac': 'aa:bb:cc:dd:ee:50'},
          {'ip': '192.168.1.1', 'mac': '00:00:00:00:00:00'},
          {'ip': '192.168.1.1', 'mac': 'AA:BB:CC:DD:EE:01'},
        ];
        expect(gatewayMacFromArp(entries, '192.168.1.1'), 'aa:bb:cc:dd:ee:01');
        expect(gatewayMacFromArp(entries, '192.168.0.1'), isNull);
        expect(normalizeMacAddress('ff:ff:ff:ff:ff:ff'), isNull);
        expect(normalizeMacAddress('nie-mac'), isNull);
      });

      test('tozsamosc przezywa zapis JSON', () {
        final identity = RouterNetworkIdentity.fromNetwork(
          ssid: 'Dom',
          bssid: 'aa:bb:cc:dd:ee:01',
          gateway: '192.168.1.1',
          gatewayMac: 'aa:bb:cc:dd:ee:02',
        );
        final restored = RouterNetworkIdentity.fromJson(identity.toJson());
        expect(restored, identity);
      });
    },
  );
}
