import 'package:flutter_test/flutter_test.dart';
import 'package:montersieci_wifi_tester/devices.dart';
import 'package:montersieci_wifi_tester/hardware_db.dart';

void main() {
  group('podsiec do skanu', () {
    test('/24 daje 254 adresy', () {
      final subnet = scanSubnetFor('192.168.1.123', 24)!;
      expect(subnet.hosts.length, 254);
      expect(subnet.hosts.first, '192.168.1.1');
      expect(subnet.limitedTo24, isFalse);
    });

    test('wieksza siec ograniczona do /24 wokol telefonu', () {
      final subnet = scanSubnetFor('10.0.5.20', 16)!;
      expect(subnet.limitedTo24, isTrue);
      expect(subnet.base, '10.0.5');
      expect(subnet.description, contains('/24'));
    });

    test('brak IP telefonu daje null', () {
      expect(scanSubnetFor(null, 24), isNull);
      expect(scanSubnetFor('nie-ip', 24), isNull);
    });
  });

  group('klasyfikacja typu urzadzenia', () {
    DeviceClassification classify({
      bool gateway = false,
      Set<int> ports = const {},
      Set<String> services = const {},
      String? hostname,
    }) => classifyDevice(
      isGateway: gateway,
      openPorts: ports,
      services: services,
      hostname: hostname,
    );

    test('brama to router', () {
      expect(classify(gateway: true).type, DeviceType.router);
    });
    test('RTSP 554 to kamera z podstawa', () {
      final c = classify(ports: {554, 80});
      expect(c.type, DeviceType.camera);
      expect(c.basis, contains('RTSP'));
    });
    test('port 37777 to rejestrator', () {
      expect(classify(ports: {37777}).type, DeviceType.recorder);
    });
    test('9100 i IPP to drukarka', () {
      expect(classify(ports: {9100}).type, DeviceType.printer);
      expect(classify(services: {'_ipp._tcp'}).type, DeviceType.printer);
    });
    test('Chromecast i AirPlay to TV', () {
      expect(classify(services: {'_googlecast._tcp'}).type, DeviceType.tv);
      expect(classify(ports: {7000}).type, DeviceType.tv);
    });
    test('SMB plus panel 5000 to NAS, sam SMB to komputer', () {
      expect(classify(ports: {445, 5000}).type, DeviceType.nas);
      expect(classify(ports: {445}).type, DeviceType.computer);
      expect(classify(ports: {32400}).type, DeviceType.nas);
    });
    test('62078 to telefon, 1883 to IoT', () {
      expect(classify(ports: {62078}).type, DeviceType.phone);
      expect(classify(ports: {1883}).type, DeviceType.iot);
    });
    test('sam panel WWW to typ niepewny, brak portow to nieznane', () {
      expect(classify(ports: {80}).type, DeviceType.webPanel);
      expect(classify().type, DeviceType.unknown);
    });
  });

  group('SSDP i UPnP', () {
    test('parsuje odpowiedz SSDP', () {
      const text =
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.1:1900/rootDesc.xml\r\n'
          'SERVER: Linux/3.4 UPnP/1.0\r\n'
          'ST: urn:schemas-upnp-org:device:InternetGatewayDevice:1\r\n'
          'USN: uuid:1234::urn:schemas-upnp-org:device:InternetGatewayDevice:1\r\n'
          '\r\n';
      final parsed = parseSsdpResponse(text, '192.168.1.1')!;
      expect(parsed.location, 'http://192.168.1.1:1900/rootDesc.xml');
      expect(parsed.st, contains('InternetGatewayDevice'));
    });

    test('parsuje opis UPnP XML z zagniezdzonym IGD', () {
      const xml = '''
<root><device>
<deviceType>urn:schemas-upnp-org:device:Basic:1</deviceType>
<friendlyName>Archer AX55</friendlyName>
<manufacturer>TP-Link</manufacturer>
<modelName>Archer AX55</modelName>
<deviceList><device>
<deviceType>urn:schemas-upnp-org:device:InternetGatewayDevice:1</deviceType>
</device></deviceList>
</device></root>''';
      final desc = parseUpnpDescription(xml);
      expect(desc.manufacturer, 'TP-Link');
      expect(desc.modelName, 'Archer AX55');
      expect(desc.deviceType, contains('InternetGatewayDevice'));
    });
  });

  group('mDNS', () {
    test('zapytanie PTR ma bit QU i nazwe uslugi', () {
      final query = buildMdnsQuery('_googlecast._tcp');
      expect(query.length, greaterThan(12));
      expect(query[query.length - 4], 0);
      expect(query[query.length - 3], 12); // PTR
      expect(query[query.length - 2], 0x80); // QU
    });

    test('parsuje odpowiedz PTR z kompresja nazw', () {
      // Odpowiedz: pytanie _http._tcp.local PTR, odpowiedz PTR wskazujaca
      // na nazwe instancji, rekord A w sekcji dodatkowej.
      final data = <int>[
        0, 0, 0x84, 0, 0, 1, 0, 1, 0, 0, 0, 1, // naglowek
        5, ...'_http'.codeUnits,
        4, ...'_tcp'.codeUnits,
        5, ...'local'.codeUnits,
        0, 0, 12, 0, 1, // pytanie
        0xC0, 0x0C, 0, 12, 0x80, 0x01, 0, 0, 0, 120, 0, 10, // odpowiedz PTR
        7, ...'Drukarka'.codeUnits.take(7), 0xC0, 0x0C,
        7, ...'Drukarka'.codeUnits.take(7), 0xC0, 0x0C,
        0, 1, 0x80, 0x01, 0, 0, 0, 120, 0, 4, 192, 168, 1, 50, // A
      ];
      final records = parseMdnsResponse(data);
      expect(records.length, 2);
      expect(records.first.type, 12);
      expect(records.first.target, contains('_http._tcp.local'));
      expect(records.last.target, '192.168.1.50');
    });
  });

  group('baza sprzetu offline', () {
    test('ma co najmniej 20 modeli', () {
      expect(hardwareDb.length, greaterThanOrEqualTo(20));
    });
    test('dopasowuje model z tekstu UPnP/panelu', () {
      expect(matchHardware('TP-Link Archer AX55')?.model, 'Archer AX55');
      expect(matchHardware('FRITZ!Box 7590 AX')?.wifiGeneration, 'WiFi 6');
      expect(matchHardware('hAP ax2')?.manufacturer, 'MikroTik');
      expect(matchHardware('jakis nieznany sprzet xyz'), isNull);
    });
    test('rozpoznaje producenta bez modelu', () {
      expect(matchManufacturer('Deco mesh'), 'TP-Link Deco');
      expect(matchManufacturer('RouterOS'), 'MikroTik');
      expect(matchManufacturer('cos innego'), isNull);
    });
    test('wyszukiwarka modeli', () {
      expect(searchHardware('deco').length, greaterThanOrEqualTo(2));
      expect(searchHardware('').length, hardwareDb.length);
    });
  });

  group('wynik skanu i ocena', () {
    test('osiagalnosc urzadzen to odsetek odpowiadajacych', () {
      final a = NetworkDevice(ip: '192.168.1.1')..responds = true;
      final b = NetworkDevice(ip: '192.168.1.50')..responds = true;
      final c = NetworkDevice(ip: '192.168.1.60');
      final result = ScanResult(
        devices: [a, b, c],
        subnetDescription: '',
        checkedHosts: 254,
      );
      expect(result.reachabilityScore, 67);
      expect(
        const ScanResult(
          devices: [],
          subnetDescription: '',
          checkedHosts: 0,
        ).reachabilityScore,
        isNull,
      );
    });

    test('sortowanie: brama najpierw, potem po IP', () {
      final devices = [
        NetworkDevice(ip: '192.168.1.50'),
        NetworkDevice(ip: '192.168.1.1')..isGateway = true,
        NetworkDevice(ip: '192.168.1.10'),
      ];
      sortDevices(devices);
      expect(devices.map((d) => d.ip).toList(), [
        '192.168.1.1',
        '192.168.1.10',
        '192.168.1.50',
      ]);
    });
  });
}
