import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montersieci_wifi_tester/score.dart';
import 'package:montersieci_wifi_tester/survey.dart';
import 'package:montersieci_wifi_tester/survey_page.dart';

MeasurePoint point({
  String id = 'p',
  double? x,
  double? y,
  int? rssi,
  String? room,
  String? note,
  String? ssid = 'Klient',
  String? bssid,
  double? ping,
}) => MeasurePoint(
  id: id,
  time: DateTime(2026, 12, 30, 20),
  x: x,
  y: y,
  rssiDbm: rssi,
  roomName: room,
  note: note,
  ssid: ssid,
  bssid: bssid,
  pingMs: ping,
  jitterMs: ping == null ? null : 1,
  lossPercent: ping == null ? null : 0,
);

NearbyNetwork nearby({
  String? ssid = 'Sasiad',
  String bssid = 'aa:bb:cc:dd:ee:01',
  int freq = 2412,
  int rssi = -55,
  int? width = 20,
  String? capabilities = '[WPA2-PSK-CCMP][ESS]',
  int? standard,
}) => NearbyNetwork(
  ssid: ssid,
  bssid: bssid,
  frequencyMhz: freq,
  rssiDbm: rssi,
  channelWidthMhz: width,
  capabilities: capabilities,
  wifiStandard: standard,
);

void main() {
  group('progi i mapa cieplna IDW', () {
    test('progi -60/-75 dBm', () {
      expect(rssiClass(-50), RssiClass.good);
      expect(rssiClass(-60), RssiClass.good);
      expect(rssiClass(-61), RssiClass.medium);
      expect(rssiClass(-75), RssiClass.medium);
      expect(rssiClass(-76), RssiClass.dead);
    });

    test('IDW bez punktow z pozycja zwraca null', () {
      expect(idwRssi(const [], 0.5, 0.5), isNull);
      expect(idwRssi([point(rssi: -50)], 0.5, 0.5), isNull);
      expect(idwRssi([point(x: 0.5, y: 0.5)], 0.5, 0.5), isNull);
    });

    test('IDW w punkcie pomiarowym zwraca jego wartosc', () {
      final points = [
        point(id: 'a', x: 0.1, y: 0.1, rssi: -45),
        point(id: 'b', x: 0.9, y: 0.9, rssi: -85),
      ];
      expect(idwRssi(points, 0.1, 0.1), -45);
      expect(idwRssi(points, 0.9, 0.9), -85);
    });

    test('IDW w polowie drogi daje srednia, blizej silniejszego rosnie', () {
      final points = [
        point(id: 'a', x: 0, y: 0.5, rssi: -40),
        point(id: 'b', x: 1, y: 0.5, rssi: -80),
      ];
      expect(idwRssi(points, 0.5, 0.5), closeTo(-60, 0.01));
      expect(idwRssi(points, 0.25, 0.5), greaterThan(-60));
      expect(idwRssi(points, 0.75, 0.5), lessThan(-60));
    });
  });

  group('skladnik zasiegu', () {
    test('bez punktow brak pomiaru', () {
      expect(coverageFromPoints(const []), isNull);
      expect(coverageFromPoints([point()]), isNull);
    });

    test('udzial dobrych/srednich/martwych i najslabszy', () {
      final result = coverageFromPoints([
        point(id: 'a', rssi: -50, room: 'Salon'),
        point(id: 'b', rssi: -55, room: 'Kuchnia'),
        point(id: 'c', rssi: -70, room: 'Sypialnia'),
        point(id: 'd', rssi: -82, room: 'Piwnica'),
      ])!;
      expect(result.good, 2);
      expect(result.medium, 1);
      expect(result.dead, 1);
      expect(result.weakestDbm, -82);
      expect(result.weakestRoom, 'Piwnica');
      // (100+100+55+10)/4 = 66,25 minus 5 za najslabszy < -80 = 61.
      expect(result.score, 61);
      expect(result.basis, 'rssi');
    });

    test('wszystkie dobre daja 100', () {
      final result = coverageFromPoints([
        point(id: 'a', rssi: -45),
        point(id: 'b', rssi: -58),
      ])!;
      expect(result.score, 100);
    });

    test('iOS bez RSSI: zasieg z jakosci polaczenia punktow', () {
      final result = coverageFromPoints([
        point(id: 'a', ping: 3),
        point(id: 'b', ping: 30),
      ])!;
      expect(result.basis, 'jakosc');
      expect(result.pointCount, 2);
      expect(result.score, lessThan(100));
      expect(result.score, greaterThan(50));
    });

    test('zalecenie AP tylko przy slabych punktach, jako wnioskowane', () {
      expect(apRecommendation([point(rssi: -50)]), isNull);
      final text = apRecommendation([
        point(id: 'a', rssi: -50, room: 'Salon'),
        point(id: 'b', rssi: -84, room: 'Sypialnia'),
      ])!;
      expect(text, contains('Sypialnia'));
      expect(text, contains('martwa strefa'));
      expect(text, contains('ponowny pomiar'));
    });

    test('wynik pomieszczenia per pokoj', () {
      final points = [
        point(id: 'a', rssi: -50, room: 'Salon'),
        point(id: 'b', rssi: -72, room: 'Salon'),
      ];
      final result = roomResult('Salon', points);
      expect(result.pointCount, 2);
      expect(result.bestDbm, -50);
      expect(result.weakestDbm, -72);
      expect(roomResult('Kuchnia', points).label, 'brak punktów');
    });
  });

  group('widok mesh: grupowanie BSSID', () {
    test('kilka BSSID tej samej SSID, koncowka i propozycja pokoju', () {
      final nodes = groupMeshNodes(
        ssid: 'Klient',
        nearby: [
          nearby(
            ssid: 'Klient',
            bssid: 'aa:bb:cc:dd:ee:01',
            freq: 2437,
            rssi: -60,
          ),
          nearby(
            ssid: 'Klient',
            bssid: 'aa:bb:cc:dd:ee:02',
            freq: 5180,
            rssi: -48,
          ),
          nearby(ssid: 'Inna', bssid: 'aa:bb:cc:dd:ee:03', rssi: -40),
        ],
        points: [
          point(id: 'a', rssi: -44, room: 'Salon', bssid: 'aa:bb:cc:dd:ee:02'),
          point(
            id: 'b',
            rssi: -70,
            room: 'Kuchnia',
            bssid: 'aa:bb:cc:dd:ee:02',
          ),
          point(id: 'c', rssi: -52, room: 'Biuro', bssid: 'aa:bb:cc:dd:ff:09'),
        ],
      );
      expect(nodes, hasLength(3));
      final strongest = nodes.first;
      expect(strongest.bssid, 'aa:bb:cc:dd:ee:02');
      expect(strongest.suffix, '…:EE:02');
      expect(strongest.suggestedRoom, 'Salon');
      expect(strongest.pointCount, 2);
      expect(strongest.bands, contains('5 GHz'));
      // BSSID tylko z punktu (poza skanem) tez jest wezlem widoku.
      expect(nodes.map((n) => n.bssid), contains('aa:bb:cc:dd:ff:09'));
    });

    test('bez SSID brak wezlow', () {
      expect(
        groupMeshNodes(ssid: null, nearby: const [], points: const []),
        isEmpty,
      );
    });
  });

  group('sasiednie sieci i kanaly', () {
    test('zabezpieczenia z capabilities', () {
      expect(securityFromCapabilities('[WPA2-PSK-CCMP][ESS]'), 'WPA2');
      expect(securityFromCapabilities('[WPA3-SAE-CCMP][ESS]'), 'WPA3');
      expect(
        securityFromCapabilities('[WPA2-PSK-CCMP][WPA3-SAE-CCMP][ESS]'),
        'WPA2/WPA3',
      );
      expect(securityFromCapabilities('[WEP][ESS]'), 'WEP');
      expect(securityFromCapabilities('[ESS]'), 'Otwarta');
      expect(securityFromCapabilities(null), isNull);
    });

    test('skladnik kanalow bez skanu to brak pomiaru', () {
      expect(
        channelScore(
          nearby: const [],
          ownSsid: 'Klient',
          ownFrequencyMhz: 2437,
        ),
        isNull,
      );
      expect(
        channelScore(
          nearby: [nearby()],
          ownSsid: 'Klient',
          ownFrequencyMhz: null,
        ),
        isNull,
      );
    });

    test('silny sasiad na tym samym kanale obniza skladnik', () {
      final clean = channelScore(
        nearby: [nearby(freq: 2462, rssi: -50)], // kanal 11
        ownSsid: 'Klient',
        ownFrequencyMhz: 2412, // kanal 1
      )!;
      final crowded = channelScore(
        nearby: [nearby(freq: 2412, rssi: -50)],
        ownSsid: 'Klient',
        ownFrequencyMhz: 2412,
      )!;
      expect(clean, 100);
      expect(crowded, lessThan(70));
    });

    test('wlasna SSID nie jest sasiadem', () {
      final score = channelScore(
        nearby: [nearby(ssid: 'Klient', freq: 2412, rssi: -40)],
        ownSsid: 'Klient',
        ownFrequencyMhz: 2412,
      )!;
      expect(score, 100);
    });

    test('rekomendacja 2,4 GHz omija zajete 1 i 6, wybiera 11', () {
      final rec = recommendChannel(
        nearby: [
          nearby(bssid: 'aa:bb:cc:dd:ee:01', freq: 2412, rssi: -45),
          nearby(bssid: 'aa:bb:cc:dd:ee:02', freq: 2437, rssi: -50),
        ],
        ownSsid: 'Klient',
        ownFrequencyMhz: 2412,
      )!;
      expect(rec.channel, 11);
      expect(rec.currentChannel, 1);
      expect(rec.improves, isTrue);
      expect(rec.text, contains('Wnioskowana rekomendacja'));
    });

    test('rekomendacja 5 GHz: czysty kanal bez DFS przy remisie', () {
      final rec = recommendChannel(
        nearby: [nearby(freq: 5180, rssi: -45)], // kanal 36 zajety
        ownSsid: 'Klient',
        ownFrequencyMhz: 5180,
      )!;
      expect(rec.channel, 40);
      expect(rec.improves, isTrue);
    });

    test('dobry biezacy kanal nie wymusza zmiany', () {
      final rec = recommendChannel(
        nearby: [nearby(freq: 2412, rssi: -80)],
        ownSsid: 'Klient',
        ownFrequencyMhz: 2462, // kanal 11, czysty
      )!;
      expect(rec.channel, 11);
      expect(rec.improves, isFalse);
    });
  });

  group('ocena pelna i wstepna', () {
    ScoreComponent comp(String id, int w, int? s) => ScoreComponent(
      id: id,
      name: id,
      description: '',
      weightPercent: w,
      score: s,
    );

    test('punkty bez bramy/DNS nadal wstepna bez liczby', () {
      final score = NetworkScore(
        isIos: false,
        components: [comp('coverage', 35, 80), comp('quality', 20, 90)],
      );
      expect(score.isPreliminary, isTrue);
      expect(score.total, isNull);
    });

    test('punkty i brama/DNS daja pelna ocene', () {
      final score = NetworkScore(
        isIos: false,
        components: [
          comp('coverage', 35, 80),
          comp('quality', 20, 90),
          comp('gatewayDns', 15, 100),
        ],
      );
      expect(score.isPreliminary, isFalse);
      expect(score.total, isNotNull);
    });
  });

  test('pomiar JSON roundtrip: pokoje, punkty, skan, wezly', () {
    final survey = Survey(
      id: 's1',
      client: 'Kowalski',
      address: 'ul. Testowa 1',
      note: 'dom',
      createdAt: DateTime(2026, 12, 30, 19, 30),
      planKind: PlanKind.drawn,
      meshView: true,
      rooms: const [
        Room(
          id: 'r1',
          name: 'Salon',
          x: 0.1,
          y: 0.1,
          w: 0.4,
          h: 0.5,
          vertices: [
            RoomVertex(0.1, 0.1),
            RoomVertex(0.5, 0.1),
            RoomVertex(0.5, 0.35),
            RoomVertex(0.3, 0.35),
            RoomVertex(0.3, 0.6),
            RoomVertex(0.1, 0.6),
          ],
        ),
      ],
      points: [point(id: 'p1', x: 0.2, y: 0.3, rssi: -52, room: 'Salon')],
      nearby: [nearby()],
      nearbyScannedAt: DateTime(2026, 12, 30, 20),
      meshNodeRooms: {'aa:bb:cc:dd:ee:01': 'Salon'},
    );
    final restored = Survey.fromJson(
      jsonDecode(jsonEncode(survey.toJson())) as Map<String, dynamic>,
    );
    expect(restored.title, 'Kowalski');
    expect(restored.planKind, PlanKind.drawn);
    expect(restored.meshView, isTrue);
    expect(restored.rooms.single.name, 'Salon');
    expect(restored.rooms.single.shapeVertices, hasLength(6));
    expect(restored.rooms.single.contains(0.2, 0.5), isTrue);
    expect(restored.rooms.single.contains(0.45, 0.5), isFalse);
    expect(restored.points.single.rssiDbm, -52);
    expect(restored.points.single.x, 0.2);
    expect(restored.nearby.single.ssid, 'Sasiad');
    expect(restored.meshNodeRooms['aa:bb:cc:dd:ee:01'], 'Salon');
  });

  test('stary zapis ze zdjeciem planu wczytuje sie jako rysunek', () {
    final restored = Survey.fromJson({
      'id': 'old',
      'createdAt': '2026-12-30T20:00:00',
      'planKind': 'photo',
      'photoPath': '/plany/plan-old.jpg',
      'rooms': [
        {'id': 'r', 'name': 'Salon', 'x': 0.1, 'y': 0.1, 'w': 0.4, 'h': 0.3},
      ],
      'points': [],
    });
    expect(restored.planKind, PlanKind.drawn);
    expect(restored.rooms.single.shapeVertices, hasLength(4));
    expect(restored.toJson().containsKey('photoPath'), isFalse);
  });

  group('mapka: prostokaty i narozniki', () {
    const rect = Room(id: 'r', name: 'Salon', x: 0.2, y: 0.2, w: 0.4, h: 0.3);

    test('prostokat: przesuwanie, poszerzanie i zwezanie uchwytem', () {
      expect(rect.shapeVertices, hasLength(4));
      expect(rect.contains(0.4, 0.35), isTrue);
      expect(rect.contains(0.7, 0.35), isFalse);
      final moved = rect.movedBy(0.1, 0.05);
      expect(moved.left, closeTo(0.3, 0.001));
      expect(moved.top, closeTo(0.25, 0.001));
      // Uchwyt prawego dolnego narożnika poszerza prostokąt.
      final wider = rect.withVertexMoved(2, 0.8, 0.65);
      expect(wider.right, closeTo(0.8, 0.001));
      expect(wider.bottom, closeTo(0.65, 0.001));
      expect(wider.shapeVertices[1].x, closeTo(0.8, 0.001));
      expect(wider.shapeVertices[3].y, closeTo(0.65, 0.001));
      expect(wider.area, greaterThan(rect.area));
      // Ten sam uchwyt do środka zwęża prostokąt.
      final narrower = rect.withVertexMoved(2, 0.45, 0.4);
      expect(narrower.area, lessThan(rect.area));
      // Przesunięcie nie wychodzi poza mapkę.
      expect(rect.movedBy(2, 2).right, closeTo(1, 0.001));
    });

    test('dodanie naroznika i ksztalt L', () {
      final withCorner = rect.withVertexAddedOnLongestEdge();
      expect(withCorner.shapeVertices, hasLength(5));
      final onEdge = rect.withVertexAddedAt(0.6, 0.35);
      expect(onEdge.shapeVertices, hasLength(5));
      // Kształt L: wycięty prawy dolny róg prostokąta.
      const lShape = Room(
        id: 'l',
        name: 'Salon',
        vertices: [
          RoomVertex(0.1, 0.1),
          RoomVertex(0.7, 0.1),
          RoomVertex(0.7, 0.35),
          RoomVertex(0.4, 0.35),
          RoomVertex(0.4, 0.7),
          RoomVertex(0.1, 0.7),
        ],
      );
      expect(lShape.contains(0.55, 0.2), isTrue);
      expect(lShape.contains(0.25, 0.55), isTrue);
      expect(lShape.contains(0.55, 0.55), isFalse);
      expect(lShape.area, lessThan(0.6 * 0.6));
      // Przesunięcie jednego narożnika L nie rusza pozostałych.
      final bent = lShape.withVertexMoved(3, 0.45, 0.4);
      expect(bent.shapeVertices[3].x, closeTo(0.45, 0.001));
      expect(bent.shapeVertices[2].x, closeTo(0.7, 0.001));
      // Usuwanie narożnika, minimum trójkąt.
      expect(withCorner.withoutVertex(4).shapeVertices, hasLength(4));
      const triangle = Room(
        id: 't',
        name: 'Hol',
        vertices: [
          RoomVertex(0.1, 0.1),
          RoomVertex(0.5, 0.1),
          RoomVertex(0.3, 0.5),
        ],
      );
      expect(triangle.withoutVertex(0).shapeVertices, hasLength(3));
    });
  });

  testWidgets('historia pomiarow: pusty stan i nowy pomiar', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('pl.montersieci/network'),
          (call) async => null,
        );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SurveyPage(
            surveys: const [],
            network: null,
            onSurveysChanged: (_) {},
            onRefreshNetwork: () async {},
            onShowScore: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Pomiar zasięgu'), findsOneWidget);
    expect(find.text('Nowy pomiar'), findsOneWidget);
    expect(find.text('Historia pomiarów'), findsOneWidget);
    expect(find.textContaining('Brak pomiarów'), findsOneWidget);
    await tester.tap(find.text('Nowy pomiar'));
    await tester.pumpAndSettle();
    expect(find.text('Klient / obiekt (opcjonalnie)'), findsOneWidget);
    // Radar bez rysowania pomieszczeń: nowy pomiar nie pyta o plan.
    expect(find.text('Rysunek pomieszczeń'), findsNothing);
    expect(find.text('Plan pomieszczeń:'), findsNothing);
  });

  testWidgets('nazwa pomieszczenia: dodanie, edycja i anulowanie bez bledu', (
    tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('pl.montersieci/network'),
          (call) async => null,
        );
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final survey = Survey(
      id: 's-room',
      client: 'Test',
      createdAt: DateTime(2026, 12, 31),
      planKind: PlanKind.list,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SurveyDetailPage(
          survey: survey,
          network: null,
          onChanged: (_) {},
          onRefreshNetwork: () async {},
          onShowScore: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.textContaining('Opcjonalnie: mapka'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.textContaining('Opcjonalnie: mapka'));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.scrollUntilVisible(
      find.text('Dodaj pomieszczenie'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Dodaj pomieszczenie'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Dodaj pomieszczenie'));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.enterText(find.byType(TextField).last, 'Salon');
    await tester.tap(find.text('Zapisz'));
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.takeException(), isNull);
    expect(survey.rooms.single.name, 'Salon');
    expect(find.text('Salon'), findsWidgets);

    // Anulowanie nie dodaje pomieszczenia i nie rzuca wyjątku.
    await tester.ensureVisible(find.text('Dodaj pomieszczenie'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Dodaj pomieszczenie'));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.enterText(find.byType(TextField).last, 'Kuchnia');
    await tester.tap(find.text('Anuluj'));
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.takeException(), isNull);
    expect(survey.rooms.length, 1);

    // Edycja nazwy przez opcje pomieszczenia.
    await tester.tap(find.byTooltip('Opcje pomieszczenia').first);
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('Zmień nazwę'));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.enterText(find.byType(TextField).last, 'Pokój dzienny');
    await tester.tap(find.text('Zapisz'));
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.takeException(), isNull);
    expect(survey.rooms.single.name, 'Pokój dzienny');
    await tester.pumpWidget(const SizedBox());
  });

  group('radar odczytow', () {
    test('jakosc slownie i pasek -90..-30', () {
      expect(signalQualityLabel(-50), 'dobry zasięg');
      expect(signalQualityLabel(-70), 'średni zasięg');
      expect(signalQualityLabel(-80), 'martwa strefa');
      expect(signalBarFraction(-90), 0);
      expect(signalBarFraction(-60), closeTo(0.5, 0.001));
      expect(signalBarFraction(-30), 1);
      expect(signalBarFraction(-20), 1);
    });

    test('podsumowanie: najsilniejszy, najslabszy, martwe strefy', () {
      final points = [
        point(id: 'a', rssi: -48, note: 'salon przy TV'),
        point(id: 'b', rssi: -82, note: 'sypialnia'),
        point(id: 'c', rssi: -70, room: 'Kuchnia'),
        point(id: 'd'),
      ];
      final summary = summarizeReadings(points);
      expect(summary.count, 4);
      expect(summary.strongest!.placeLabel, 'salon przy TV');
      expect(summary.weakest!.placeLabel, 'sypialnia');
      expect(summary.dead.single.id, 'b');
      final coverage = coverageFromPoints(points)!;
      expect(coverage.weakestRoom, 'sypialnia');
      expect(coverage.detail, contains('Odczyty: 3'));
    });

    test('komentarz miejsca wygrywa ze stara nazwa pokoju', () {
      expect(point(room: 'Salon', note: 'przy TV').placeLabel, 'przy TV');
      expect(point(room: 'Salon').placeLabel, 'Salon');
      expect(point().placeLabel, 'Bez komentarza');
      expect(
        placeOptions,
        containsAll(<String>[
          'Salon',
          'Salon przy TV',
          'Kuchnia',
          'Jadalnia',
          'Sypialnia',
          'Pokój dziecięcy',
          'Łazienka',
          'Toaleta',
          'Przedpokój',
          'Hol',
          'Korytarz',
          'Schody',
          'Garderoba',
          'Spiżarnia',
          'Pralnia',
          'Kotłownia',
          'Garaż',
          'Piwnica',
          'Strych',
          'Poddasze',
          'Biuro',
          'Gabinet',
          'Pokój gościnny',
          'Taras',
          'Balkon',
          'Ogród',
          'Wejście',
          'Przy routerze',
          'Przy TV',
          'Przy komputerze',
          'Magazyn',
          'Warsztat',
          'Sala konferencyjna',
          'Recepcja',
          'Sklep',
          'Zaplecze',
        ]),
      );
      expect(
        combinePlaceComment('Salon przy TV', 'za ścianą'),
        'Salon przy TV, za ścianą',
      );
      expect(combinePlaceComment('Kuchnia', ''), 'Kuchnia');
      expect(combinePlaceComment(null, 'przy oknie'), 'przy oknie');
      final split = splitPlaceComment('Salon przy TV, za ścianą');
      expect(split.place, 'Salon przy TV');
      expect(split.comment, 'za ścianą');
    });
  });

  testWidgets('mapka: prostokat, naroznik, bez zdjecia planu', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('pl.montersieci/network'),
          (call) async => null,
        );
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final survey = Survey(
      id: 's-map',
      client: 'Test',
      createdAt: DateTime(2027, 1, 2),
      planKind: PlanKind.drawn,
      points: [point(id: 'p1', rssi: -82, note: 'Salon')],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SurveyDetailPage(
          survey: survey,
          network: null,
          onChanged: (_) {},
          onRefreshNetwork: () async {},
          onShowScore: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.textContaining('Opcjonalnie: mapka'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.textContaining('Opcjonalnie: mapka'));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.scrollUntilVisible(
      find.text('Dodaj prostokąt'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    // Zdjęcia planu nie ma: brak segmentu i przycisków aparatu/galerii.
    expect(find.text('Zdjęcie'), findsNothing);
    expect(find.text('Aparat'), findsNothing);
    expect(find.text('Galeria'), findsNothing);
    expect(find.text('Mapka pomieszczeń'), findsWidgets);
    await tester.ensureVisible(find.text('Dodaj prostokąt'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Dodaj prostokąt'));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.enterText(find.byType(TextField).last, 'Salon');
    await tester.tap(find.text('Zapisz'));
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.takeException(), isNull);
    expect(survey.rooms.single.name, 'Salon');
    expect(survey.rooms.single.shapeVertices, hasLength(4));
    expect(find.textContaining('Zaznaczone: Salon'), findsOneWidget);
    await tester.ensureVisible(find.text('Dodaj narożnik'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Dodaj narożnik'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(survey.rooms.single.shapeVertices, hasLength(5));
    await tester.tap(find.text('Usuń narożnik'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(survey.rooms.single.shapeVertices, hasLength(4));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'radar: lista pomieszczen, zapis z komentarzem, bez ping/utraty',
    (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('pl.montersieci/network'),
            (call) async => <String, Object?>{
              'ssid': 'Klient',
              'bssid': 'aa:bb:cc:dd:ee:01',
              'rssiDbm': -58,
              'frequencyMhz': 5180,
              'linkSpeedMbps': 866,
              'pingMs': 4.0,
              'jitterMs': 1.0,
              'lossPercent': 0.0,
              'gateway': '192.168.1.1',
              'dnsServers': ['192.168.1.1'],
            },
          );
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final survey = Survey(
        id: 's-radar',
        client: 'Test',
        createdAt: DateTime(2027, 1, 2),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: SurveyDetailPage(
            survey: survey,
            network: null,
            onChanged: (_) {},
            onRefreshNetwork: () async {},
            onShowScore: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Radar zasięgu'), findsOneWidget);
      expect(find.textContaining('-58'), findsWidgets);
      expect(find.text('Zapisz odczyt'), findsOneWidget);
      // Pod paskiem nie ma ping ani utraty (zostają w zapisanym odczycie).
      expect(find.textContaining('ping '), findsNothing);
      expect(find.textContaining('utrata'), findsNothing);
      expect(find.textContaining('jitter'), findsNothing);
      // Lista rozwijalna pomieszczeń: wybór jednym dotknięciem.
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salon przy TV').last);
      await tester.pumpAndSettle();
      expect(find.text('Salon przy TV'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'za ścianą');
      await tester.tap(find.text('Zapisz odczyt'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(survey.points.single.rssiDbm, -58);
      expect(survey.points.single.placeLabel, 'Salon przy TV, za ścianą');
      expect(survey.points.single.pingMs, 4);
      expect(survey.points.single.band, '5 GHz');
      expect(survey.points.single.channel, 36);
      expect(find.textContaining('Zapisane odczyty (1)'), findsOneWidget);
      expect(find.textContaining('Salon przy TV, za ścianą'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
