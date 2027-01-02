import 'dart:async';
import 'dart:io';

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

    test('wieksza siec ograniczona do /22 wokol telefonu', () {
      final subnet = scanSubnetFor('10.0.5.20', 16)!;
      expect(subnet.limited, isTrue);
      expect(subnet.prefix, 22);
      expect(subnet.rangeLabel, '10.0.4.0/22');
      expect(subnet.hosts.length, 1022);
      expect(subnet.description, contains('10.0.4.0/22'));
    });

    test('/24 pokazuje zakres i liczbe adresow', () {
      final subnet = scanSubnetFor('192.168.52.10', 24)!;
      expect(subnet.rangeLabel, '192.168.52.0/24');
      expect(subnet.description, contains('Skanuję 192.168.52.0/24'));
      expect(subnet.limited, isFalse);
    });

    test('mniejsza podsieć /25 skanowana dokladnie w zakresie', () {
      final subnet = scanSubnetFor('192.168.1.200', 25)!;
      expect(subnet.rangeLabel, '192.168.1.128/25');
      expect(subnet.hosts.length, 126);
      expect(subnet.hosts.first, '192.168.1.129');
      expect(subnet.hosts.last, '192.168.1.254');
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
    test('komputer bez portow: ping/ARP daje obecnosc, typ nieznany', () {
      final ping = classifyDevice(
        isGateway: false,
        openPorts: const {},
        services: const {},
        respondsToPing: true,
      );
      expect(ping.type, DeviceType.unknown);
      expect(ping.basis, contains('odpowiada na ping'));
      final arp = classifyDevice(
        isGateway: false,
        openPorts: const {},
        services: const {},
        inArpTable: true,
      );
      expect(arp.basis, contains('ARP'));
    });
    test('nowe porty: RDP/VNC komputer, Chromecast TV, SIP telefon', () {
      expect(classify(ports: {3389}).type, DeviceType.computer);
      expect(classify(ports: {5900}).type, DeviceType.computer);
      expect(classify(ports: {135}).type, DeviceType.computer);
      expect(classify(ports: {8009}).type, DeviceType.tv);
      expect(classify(ports: {5060}).type, DeviceType.phone);
      expect(classify(services: {'_onvif'}).type, DeviceType.camera);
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
    test('bramy/firewalle w bazie bez zgadywania modelu', () {
      expect(matchHardware('Sophos Firewall')?.manufacturer, 'Sophos');
      expect(matchHardware('OPNsense')?.manufacturer, 'OPNsense');
      expect(matchHardware('pfSense')?.manufacturer, 'Netgate');
      expect(matchHardware('SSH-2.0-ROSSSH')?.manufacturer, 'MikroTik');
      expect(matchManufacturer('Archer AX55 login'), 'TP-Link');
    });
    test('wyszukiwarka modeli', () {
      expect(searchHardware('deco').length, greaterThanOrEqualTo(2));
      expect(
        searchHardware('').length,
        hardwareDb.where((e) => !e.isFirmware).length,
      );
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

  group('ARP NetBIOS WS-Discovery', () {
    test('parsuje tabele ARP, odrzuca wpisy niekompletne', () {
      const text =
          'IP address       HW type     Flags       HW address            Mask     Device\n'
          '192.168.1.1      0x1         0x2         aa:bb:cc:dd:ee:01     *        wlan0\n'
          '192.168.1.50     0x1         0x2         aa:bb:cc:dd:ee:32     *        wlan0\n'
          '192.168.1.99     0x1         0x0         00:00:00:00:00:00     *        wlan0\n';
      final entries = parseArpTable(text);
      expect(entries.length, 2);
      expect(entries.last.ip, '192.168.1.50');
      expect(entries.last.mac, 'aa:bb:cc:dd:ee:32');
    });

    test('zapytanie NetBIOS NBSTAT ma typ 0x21', () {
      final query = buildNetbiosQuery();
      expect(query.length, 50);
      expect(query[query.length - 4], 0x00);
      expect(query[query.length - 3], 0x21);
    });

    test('parsuje odpowiedz NetBIOS z nazwa komputera', () {
      // Naglowek + pytanie (34+4) + odpowiedz: wskaznik, typ, klasa,
      // TTL, rdlength, liczba nazw, nazwy po 18 bajtow.
      List<int> nameEntry(String name, int type, int flags) {
        final padded = name.padRight(15).codeUnits;
        return [...padded, type, (flags >> 8) & 0xff, flags & 0xff];
      }

      final names = [
        ...nameEntry('KOMPUTER-DAMIAN', 0x00, 0x0400),
        ...nameEntry('WORKGROUP', 0x00, 0x8400),
        ...nameEntry('KOMPUTER-DAMIAN', 0x20, 0x0400),
      ];
      final data = <int>[
        0x4d,
        0x53,
        0x85,
        0x00,
        0x00,
        0x01,
        0x00,
        0x01,
        0,
        0,
        0,
        0,
        0x20,
        ...'CKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'.codeUnits,
        0x00,
        0x00,
        0x21,
        0x00,
        0x01,
        0xc0,
        0x0c,
        0x00,
        0x21,
        0x00,
        0x01,
        0,
        0,
        0,
        0,
        0x00,
        1 + names.length,
        3,
        ...names,
      ];
      expect(parseNetbiosResponse(data), 'KOMPUTER-DAMIAN');
    });

    test('zapytanie LLMNR o nazwe komputera', () {
      final query = buildLlmnrQuery('KOMPUTER-DAMIAN');
      expect(query[12], 15);
      expect(query[query.length - 3], 1); // typ A
    });

    test('parsuje WS-Discovery kamery ONVIF', () {
      const xml =
          '<soap:Envelope><soap:Body><wsd:ProbeMatches><wsd:ProbeMatch>'
          '<wsd:Types>dn:NetworkVideoTransmitter</wsd:Types>'
          '<wsd:XAddrs>http://192.168.1.60/onvif/device_service</wsd:XAddrs>'
          '<wsd:Scopes>onvif://www.onvif.org/name/Kamera</wsd:Scopes>'
          '</wsd:ProbeMatch></wsd:ProbeMatches></soap:Body></soap:Envelope>';
      final parsed = parseWsdResponse(xml)!;
      expect(parsed.isCamera, isTrue);
      expect(parsed.xaddrs, contains('192.168.1.60'));
    });
  });
  group('OpenWrt LuCI: firmware osobno od modelu', () {
    const luciLogin =
        '<html><head><title>OpenWrt - LuCI</title>'
        '<link rel="stylesheet" href="/luci-static/bootstrap/cascade.css">'
        '</head><body><form action="/cgi-bin/luci/" method="post">'
        'Authorization Required</form>'
        '<footer>Powered by LuCI openwrt-23.05 branch '
        '(git-24.086.45142-09d5a38) / OpenWrt 23.05.5</footer>'
        '</body></html>';

    test('wykrywa OpenWrt LuCI i wersje ze strony logowania', () {
      final fw = detectFirmware(luciLogin)!;
      expect(fw.name, 'OpenWrt LuCI');
      expect(fw.version, '23.05.5');
      expect(fw.confidence, 'wysoka');
    });

    test('LuCI bez modelu: firmware znany, model nie zgadywany', () {
      final id = identifyRouter(
        panel: const PanelInfo(
          title: 'OpenWrt - LuCI',
          server: 'uhttpd',
          bodyText: luciLogin,
          path: '/cgi-bin/luci/',
        ),
        sshBanner: 'SSH-2.0-dropbear',
      );
      expect(id.isOpenWrt, isTrue);
      expect(id.model, isNull);
      expect(id.spec, isNull);
    });

    test('model z UPnP przy OpenWrt daje specyfikacje sprzetu', () {
      final id = identifyRouter(
        upnpManufacturer: 'TP-Link',
        upnpModel: 'Archer C7',
        panel: const PanelInfo(title: 'OpenWrt - LuCI', bodyText: luciLogin),
      );
      expect(id.isOpenWrt, isTrue);
      expect(id.manufacturer, 'TP-Link');
      expect(id.model, 'Archer C7');
      expect(id.modelConfidence, 'wysoka');
      expect(id.spec?.wifiGeneration, 'WiFi 5');
    });

    test('OpenWrt w bazie to firmware, nie model', () {
      expect(matchHardware('OpenWrt LuCI'), isNull);
      expect(searchHardware('openwrt'), isEmpty);
      expect(hardwareDb.any((e) => e.isFirmware), isTrue);
    });

    test('OUI z MAC/BSSID daje tylko wskazowke producenta', () {
      expect(ouiManufacturer('50:C7:BF:11:22:33'), 'TP-Link');
      expect(ouiManufacturer('00:11:22:33:44:55'), isNull);
      final id = identifyRouter(
        panel: const PanelInfo(title: 'OpenWrt - LuCI', bodyText: luciLogin),
        bssid: '50:c7:bf:aa:bb:cc',
      );
      expect(id.manufacturer, 'TP-Link');
      expect(id.manufacturerConfidence, 'niska');
      expect(id.model, isNull);
    });
  });

  group('logowanie do routera: parsowanie ubus i LuCI', () {
    test('ubus system board: model, producent, firmware, kernel', () {
      final r = parseUbusBoard(
        '{"jsonrpc":"2.0","id":2,"result":[0,{'
        '"kernel":"5.15.150","hostname":"OpenWrt",'
        '"model":"TP-Link Archer C7 v5",'
        '"board_name":"tplink,archer-c7-v5",'
        '"release":{"distribution":"OpenWrt","version":"23.05.5"}}]}',
      );
      expect(r, isNotNull);
      expect(r!.manufacturer, 'TP-Link');
      expect(r.model, 'TP-Link Archer C7 v5');
      expect(r.firmware, 'OpenWrt 23.05.5');
      expect(r.kernel, '5.15.150');
      expect(r.ok, isTrue);
    });

    test('ubus blad logowania nie daje modelu', () {
      expect(parseUbusBoard('{"result":[6]}'), isNull);
    });

    test('LuCI status: model i firmware z tabeli', () {
      final r = parseLuciStatus(
        '<table><tr><td>Model</td><td>Xiaomi Mi Router 4A Gigabit</td></tr>'
        '<tr><td>Firmware Version</td><td>OpenWrt 23.05.5</td></tr></table>',
      );
      expect(r?.model, 'Xiaomi Mi Router 4A Gigabit');
      expect(r?.manufacturer, 'Xiaomi');
      expect(r?.firmware, 'OpenWrt 23.05.5');
    });
  });

  group('OCR tabliczki: dopasowanie do bazy modeli', () {
    test('Archer C7 z tabliczki', () {
      final c = ocrCandidates(
        'TP-Link Wireless Router Model: Archer C7 Ver:5.0 '
        'S/N 22340A1 MAC: AA-BB-CC',
      );
      expect(c, isNotEmpty);
      expect(c.first.spec.displayName, contains('Archer C7'));
      expect(c.first.confidence, 'wysoka');
    });

    test('FRITZ Box z bledem OCR', () {
      final c = ocrCandidates('AVM FRITZ!Box 7590 AX Art.-Nr. 20002844');
      expect(c, isNotEmpty);
      expect(c.first.spec.model, contains('7590'));
    });

    test('brak dopasowania nie zgaduje modelu', () {
      expect(ocrCandidates('Zasilacz 12V 1.5A Made in China'), isEmpty);
    });
  });

  test('diagnostyka skanu pokazuje liczniki metod', () {
    const d = ScanDiagnostics(
      phoneIp: '192.168.68.10',
      gatewayIp: '192.168.68.1',
      range: '192.168.68.0/24',
      pingReachable: 5,
      arpEntries: 6,
      tcpOpen: 3,
      foundDevices: 7,
      checkedHosts: 254,
      durationMs: 42000,
      secondPassHosts: 240,
      secondPassFound: 2,
      notes: ['Uśpione urządzenie może się ukryć.'],
    );
    // Krótka linia na ekran: wynik, zakres pracy i czas.
    expect(d.summary, contains('Znaleziono urządzeń: 7'));
    expect(d.summary, contains('sprawdzono 254 adresów'));
    expect(d.summary, contains('czas skanu 42 s'));
    // Szczegóły w kopiowalnej diagnostyce.
    expect(d.copyText, contains('Diagnostyka skanu'));
    expect(d.copyText, contains('Zakres skanu: 192.168.68.0/24'));
    expect(d.copyText, contains('ping ICMP 5'));
    expect(d.copyText, contains('ARP 6'));
    expect(d.copyText, contains('Porty TCP: otwarte 3'));
    expect(d.copyText, contains('Druga wolniejsza próba: 240 adresów'));
    expect(d.copyText, contains('znalezione dopiero wtedy: 2'));
    expect(d.copyText, contains('Uwaga: Uśpione urządzenie'));
  });

  group('laczenie wynikow skanu', () {
    test('urzadzenie z jednej metody zostaje na liscie', () {
      final byIp = <String, NetworkDevice>{
        '192.168.1.10': NetworkDevice(ip: '192.168.1.10')
          ..detectionBasis.add('wpis ARP po skanie'),
        '192.168.1.11': NetworkDevice(ip: '192.168.1.11')
          ..detectionBasis.add('UDP 53'),
        '192.168.1.12': NetworkDevice(ip: '192.168.1.12')
          ..responds = true
          ..detectionBasis.add('porty TCP'),
        '192.168.1.13': NetworkDevice(ip: '192.168.1.13'),
      };
      final found = foundDevicesFrom(byIp);
      expect(found.map((d) => d.ip), [
        '192.168.1.10',
        '192.168.1.11',
        '192.168.1.12',
      ]);
      expect(isFoundDevice(byIp['192.168.1.13']!), isFalse);
    });

    test('diagnostyka pokazuje liczbe urzadzen i zakres', () {
      const d = ScanDiagnostics(
        range: '192.168.68.0/24',
        foundDevices: 9,
        checkedHosts: 254,
        udpResponses: 4,
        llmnrResponses: 1,
      );
      expect(d.summary, contains('Znaleziono urządzeń: 9'));
      expect(d.copyText, contains('192.168.68.0/24'));
      expect(d.copyText, contains('UDP 4'));
      expect(d.copyText, contains('LLMNR 1'));
    });

    test('druga proba tylko dla adresow niewidzianych', () {
      final byIp = <String, NetworkDevice>{
        '192.168.1.10': NetworkDevice(ip: '192.168.1.10')
          ..detectionBasis.add('mDNS'),
        '192.168.1.11': NetworkDevice(ip: '192.168.1.11'),
      };
      final unseen = unseenHosts([
        '192.168.1.10',
        '192.168.1.11',
        '192.168.1.12',
      ], byIp);
      expect(unseen, ['192.168.1.11', '192.168.1.12']);
      // Druga próba obejmuje telefon, TV, drukarkę i kamerę.
      expect(secondPassPorts, containsAll([62078, 7000, 9100, 554]));
      expect(scanPorts, containsAll([515, 3000, 5555, 34567]));
    });

    test('typ z nowych uslug mDNS: telefon, TV, drukarka, IoT', () {
      DeviceType typeOf(Set<String> services) => classifyDevice(
        isGateway: false,
        openPorts: const {},
        services: services,
      ).type;
      expect(typeOf({'_companion-link._tcp'}), DeviceType.phone);
      expect(typeOf({'_androidtvremote2._tcp'}), DeviceType.tv);
      expect(typeOf({'_pdl-datastream._tcp'}), DeviceType.printer);
      expect(typeOf({'_matter._tcp'}), DeviceType.iot);
    });
  });

  group('ASUSWRT logowanie i firmware', () {
    test('ekran wyboru bezpieczne/niebezpieczne prowadzi do HTTPS', () {
      const html =
          '<html><body><h1>ASUS Router</h1>'
          '<p>Please choose secure connection or insecure connection.</p>'
          '<a href="https://192.168.50.1:8443/Main_Login.asp">Secure connection</a>'
          '<a href="http://192.168.50.1/Main_Login.asp">Insecure connection</a>'
          '</body></html>';
      expect(isAsusConnectionChoice(html), isTrue);
      final uri = asusSecureConnectionUri(
        html,
        Uri.parse('http://192.168.50.1/'),
      );
      expect(uri?.scheme, 'https');
      expect(uri?.port, 8443);
      expect(uri?.path, '/Main_Login.asp');
    });

    test('ekran wyboru ASUS po polsku i zapas HTTP', () {
      const html =
          '<html><body><h1>ASUS</h1><p>Połączenie bezpieczne HTTPS</p>'
          '<p>Połączenie niebezpieczne HTTP</p>'
          '<a href="https://192.168.50.1:8443/Main_Login.asp">bezpieczne</a>'
          '<a href="http://192.168.50.1/Main_Login.asp">niebezpieczne</a>'
          '</body></html>';
      expect(isAsusConnectionChoice(html), isTrue);
      expect(
        asusInsecureConnectionUri(
          html,
          Uri.parse('http://192.168.50.1/'),
        )?.port,
        80,
      );
      final bodies = asusLoginBodies('admin', 'sekret');
      expect(bodies.length, 2);
      expect(bodies.first, contains('login_authorization='));
      expect(bodies.first, isNot(contains('sekret')));
    });

    test('appGet ASUS XT12: nowe firmware 3.0.0.6.102_37544', () {
      final r = parseAsusWrtAppGet(
        'var productid = "XT12"; var firmver = "3.0.0.6.102"; '
        'var buildno = "37544"; var extendno = "0"; '
        'var hw_version = "1.0";',
      );
      expect(r?.model, 'XT12');
      expect(r?.firmware, 'ASUSWRT 3.0.0.6.102_37544');
    });

    test('SHA-256 i login_v2 nonce bez hasła w treści', () {
      expect(
        asusSha256Hex('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(parseAsusNonce('{"nonce":"abc123"}'), 'abc123');
      final body = asusNonceLoginBody(
        username: 'admin',
        password: 'sekret',
        nonce: 'abc123',
        cnonce: 'cnonce-test',
        requestId: 'id-test',
      );
      expect(body, contains('login_authorization='));
      expect(body, contains('cnonce=cnonce-test'));
      expect(body, contains('id=id-test'));
      expect(body, isNot(contains('sekret')));
      expect(body, contains(asusSha256Hex('admin:abc123:sekret:cnonce-test')));
    });

    test('ciasteczko sesji HTTPS i przekierowanie AiMesh do bramy', () {
      expect(isAsusSessionCookie('asus_token=abc'), isTrue);
      expect(isAsusSessionCookie('asus_s_token=abc'), isTrue);
      expect(isAsusSessionCookie('other=abc'), isFalse);
      final target = asusLocalRedirect(
        Uri.parse('http://192.168.50.1/'),
        'https://www.asusrouter.com:8443/Main_Login.asp?token=sekret',
        '192.168.50.1',
      );
      expect(target?.host, '192.168.50.1');
      expect(target?.port, 8443);
      expect(asusSafeDiagUri(target!), isNot(contains('sekret')));
      expect(
        asusLocalRedirect(
          Uri.parse('http://192.168.50.1/'),
          'https://example.com/Main_Login.asp',
          '192.168.50.1',
        ),
        isNull,
      );
    });

    test('adresy etapów ASUS: pełne ścieżki bez pustego znaku zapytania', () {
      final https = Uri(scheme: 'https', host: '192.168.50.1', port: 8443);
      final http = Uri(scheme: 'http', host: '192.168.50.1', port: 80);
      expect(
        asusStageUri(https, '/Main_Login.asp').toString(),
        'https://192.168.50.1:8443/Main_Login.asp',
      );
      expect(
        asusStageUri(https, '/get_Nonce.cgi').toString(),
        'https://192.168.50.1:8443/get_Nonce.cgi',
      );
      expect(
        asusStageUri(https, '/login_v2.cgi').toString(),
        'https://192.168.50.1:8443/login_v2.cgi',
      );
      expect(
        asusStageUri(http, '/login.cgi').toString(),
        'http://192.168.50.1/login.cgi',
      );
      final appGet = asusStageUri(
        https,
        '/appGet.cgi',
        'hook=nvram_get(productid)',
      );
      expect(appGet.path, '/appGet.cgi');
      expect(appGet.query, contains('hook='));
      // Diagnostyka: pełna ścieżka, bez query/tokenów i bez samego „?”.
      expect(asusSafeDiagUri(appGet), 'https://192.168.50.1:8443/appGet.cgi');
      expect(asusSafeDiagUri(https), 'https://192.168.50.1:8443/');
      expect(asusSafeDiagUri(https), isNot(endsWith('?')));
    });

    test('diagnostyka braku odpowiedzi: timeout i reset bez hasła', () {
      expect(panelErrorKind(TimeoutException('x')), 'timeout');
      expect(
        panelErrorKind(const SocketException('Connection reset by peer')),
        'reset połączenia',
      );
    });

    test('appGet ASUSWRT: model, firmware i wersja sprzetowa', () {
      final r = parseAsusWrtAppGet(
        '{"productid":"RT-AX58U","firmware":"3.0.0.4",'
        '"buildno":"388_24762","extendno":"0","hw_version":"1.0"}',
      );
      expect(r?.manufacturer, 'ASUS');
      expect(r?.model, 'RT-AX58U');
      expect(r?.firmware, 'ASUSWRT 3.0.0.4.388_24762');
      expect(r?.boardName, contains('1.0'));
      expect(r?.basis, contains('odczytane po zalogowaniu'));
    });
  });
}
