import 'dart:math' as math;

import 'score.dart';

// Pomiar zasięgu: radar, odczyty i opcjonalna mapka pomieszczeń
// rysowana prostokątami z dokładanymi narożnikami. Modele i czysta
// logika (mapa cieplna IDW, składnik zasięgu, grupowanie BSSID węzłów
// mesh, rekomendacja kanału). Dane pomiarów zostają tylko na
// telefonie (JSON w LocalStore). Zdjęcia planu nie ma — było zbyt
// nieprecyzyjne; kształt pomieszczenia monter rysuje sam.

/// Sposób opisania pomieszczeń obiektu. Starszy zapis ze zdjęciem
/// planu wczytuje się jako rysunek — zdjęcia planu już nie ma.
enum PlanKind {
  drawn('Mapka pomieszczeń'),
  list('Lista pomieszczeń');

  const PlanKind(this.label);
  final String label;

  static PlanKind fromName(String? name) =>
      name == PlanKind.list.name ? PlanKind.list : PlanKind.drawn;
}

/// Narożnik kształtu pomieszczenia; współrzędne znormalizowane 0..1.
class RoomVertex {
  const RoomVertex(this.x, this.y);

  final double x;
  final double y;

  Map<String, Object?> toJson() => {'x': x, 'y': y};

  factory RoomVertex.fromJson(Map<String, dynamic> j) => RoomVertex(
    ((j['x'] as num?)?.toDouble() ?? 0).clamp(0, 1).toDouble(),
    ((j['y'] as num?)?.toDouble() ?? 0).clamp(0, 1).toDouble(),
  );
}

/// Pomieszczenie na mapce: prostokąt, który monter przesuwa,
/// poszerza i zwęża uchwytami narożników, oraz może dokładac
/// kolejne narożniki na krawędziach, żeby uzyskać precyzyjny
/// kształt, np. w literę L. Kształt zamyka się automatycznie
/// (ostatni narożnik łączy się z pierwszym). Dla listy pomieszczeń
/// bez rysunku kształt jest pusty. Starsze prostokąty x/y/w/h
/// wczytują się jako cztery narożniki.
class Room {
  const Room({
    required this.id,
    required this.name,
    this.x = 0,
    this.y = 0,
    this.w = 0,
    this.h = 0,
    this.vertices = const [],
  });

  final String id;
  final String name;
  final double x;
  final double y;
  final double w;
  final double h;
  final List<RoomVertex> vertices;

  bool get hasRect => w > 0 && h > 0;

  /// Narożniki kształtu: zapisane albo rogi starszego prostokąta.
  List<RoomVertex> get shapeVertices {
    if (vertices.length >= 3) return vertices;
    if (!hasRect) return const [];
    return [
      RoomVertex(x, y),
      RoomVertex(x + w, y),
      RoomVertex(x + w, y + h),
      RoomVertex(x, y + h),
    ];
  }

  bool get hasShape => shapeVertices.length >= 3;

  double get left =>
      hasShape ? shapeVertices.map((v) => v.x).reduce(math.min) : x;
  double get top =>
      hasShape ? shapeVertices.map((v) => v.y).reduce(math.min) : y;
  double get right =>
      hasShape ? shapeVertices.map((v) => v.x).reduce(math.max) : x + w;
  double get bottom =>
      hasShape ? shapeVertices.map((v) => v.y).reduce(math.max) : y + h;
  double get centerX => (left + right) / 2;
  double get centerY => (top + bottom) / 2;

  /// Czy punkt (0..1) leży w kształcie pomieszczenia (też w L).
  bool contains(double px, double py) {
    final pts = shapeVertices;
    if (pts.length < 3) return false;
    var inside = false;
    for (var i = 0, j = pts.length - 1; i < pts.length; j = i++) {
      final xi = pts[i].x, yi = pts[i].y;
      final xj = pts[j].x, yj = pts[j].y;
      if ((yi > py) != (yj > py) &&
          px < (xj - xi) * (py - yi) / (yj - yi) + xi) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// Pole kształtu (shoelace); kształt L ma mniejsze pole niż
  /// prostokąt o tych samych wymiarach zewnętrznych.
  double get area {
    final pts = shapeVertices;
    if (pts.length < 3) return 0;
    var sum = 0.0;
    for (var i = 0; i < pts.length; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      sum += a.x * b.y - b.x * a.y;
    }
    return sum.abs() / 2;
  }

  bool get _isRectangle {
    final pts = shapeVertices;
    if (pts.length != 4) return false;
    for (var i = 0; i < 4; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % 4];
      if ((a.x - b.x).abs() > 0.001 && (a.y - b.y).abs() > 0.001) {
        return false;
      }
    }
    return area > 0.0001;
  }

  Room _withVertices(List<RoomVertex> pts, {String? name}) {
    if (pts.length < 3) {
      return Room(id: id, name: name ?? this.name);
    }
    final minX = pts.map((v) => v.x).reduce(math.min);
    final minY = pts.map((v) => v.y).reduce(math.min);
    final maxX = pts.map((v) => v.x).reduce(math.max);
    final maxY = pts.map((v) => v.y).reduce(math.max);
    return Room(
      id: id,
      name: name ?? this.name,
      x: minX,
      y: minY,
      w: maxX - minX,
      h: maxY - minY,
      vertices: pts,
    );
  }

  Room copyWith({
    String? name,
    double? x,
    double? y,
    double? w,
    double? h,
    List<RoomVertex>? vertices,
  }) {
    if (vertices != null) return _withVertices(vertices, name: name);
    if (hasShape && x == null && y == null && w == null && h == null) {
      return _withVertices(shapeVertices, name: name);
    }
    return Room(
      id: id,
      name: name ?? this.name,
      x: x ?? this.x,
      y: y ?? this.y,
      w: w ?? this.w,
      h: h ?? this.h,
      vertices: this.vertices,
    );
  }

  /// Przesunięcie całego kształtu; kształt nie wychodzi poza mapkę.
  Room movedBy(double dx, double dy) {
    final pts = shapeVertices;
    if (pts.length < 3) return this;
    final shiftX = dx.clamp(-left, 1 - right).toDouble();
    final shiftY = dy.clamp(-top, 1 - bottom).toDouble();
    return _withVertices([
      for (final v in pts) RoomVertex(v.x + shiftX, v.y + shiftY),
    ]);
  }

  /// Przesunięcie narożnika palcem. Dla prostokąta narożnik
  /// poszerza/zwęża prostokąt (sąsiednie narożniki idą za nim),
  /// dla kształtu z dokładanymi narożnikami przesuwa się tylko
  /// ten jeden punkt.
  Room withVertexMoved(int index, double nx, double ny) {
    final pts = [...shapeVertices];
    if (index < 0 || index >= pts.length) return this;
    final cx = nx.clamp(0.0, 1.0).toDouble();
    final cy = ny.clamp(0.0, 1.0).toDouble();
    if (_isRectangle) {
      final old = pts[index];
      for (var i = 0; i < pts.length; i++) {
        pts[i] = RoomVertex(
          (pts[i].x - old.x).abs() < 0.001 ? cx : pts[i].x,
          (pts[i].y - old.y).abs() < 0.001 ? cy : pts[i].y,
        );
      }
    } else {
      pts[index] = RoomVertex(cx, cy);
    }
    return _withVertices(pts);
  }

  /// Dokłada narożnik na najbliższej krawędzi, w miejscu
  /// dotknięcia rzutowanym na tę krawędź.
  Room withVertexAddedAt(double px, double py) {
    final pts = shapeVertices;
    if (pts.length < 3) return this;
    var bestEdge = 0;
    var bestDist = double.infinity;
    var bestPoint = pts.first;
    for (var i = 0; i < pts.length; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final lenSq = dx * dx + dy * dy;
      final t = lenSq == 0
          ? 0.0
          : (((px - a.x) * dx + (py - a.y) * dy) / lenSq)
                .clamp(0.05, 0.95)
                .toDouble();
      final q = RoomVertex(a.x + dx * t, a.y + dy * t);
      final dist = (px - q.x) * (px - q.x) + (py - q.y) * (py - q.y);
      if (dist < bestDist) {
        bestDist = dist;
        bestEdge = i;
        bestPoint = q;
      }
    }
    final next = [...pts]..insert(bestEdge + 1, bestPoint);
    return _withVertices(next);
  }

  /// Dokłada narożnik na środku najdłuższej krawędzi — przycisk
  /// „Dodaj narożnik”, potem monter przeciąga go palcem.
  Room withVertexAddedOnLongestEdge() {
    final pts = shapeVertices;
    if (pts.length < 3) return this;
    var bestEdge = 0;
    var bestLen = -1.0;
    for (var i = 0; i < pts.length; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      final len = (b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y);
      if (len > bestLen) {
        bestLen = len;
        bestEdge = i;
      }
    }
    final a = pts[bestEdge];
    final b = pts[(bestEdge + 1) % pts.length];
    final next = [...pts]
      ..insert(bestEdge + 1, RoomVertex((a.x + b.x) / 2, (a.y + b.y) / 2));
    return _withVertices(next);
  }

  /// Usuwa narożnik; kształt musi zostać co najmniej trójkątem.
  Room withoutVertex(int index) {
    final pts = [...shapeVertices];
    if (pts.length <= 3 || index < 0 || index >= pts.length) return this;
    pts.removeAt(index);
    return _withVertices(pts);
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'x': left,
    'y': top,
    'w': right - left,
    'h': bottom - top,
    'vertices': shapeVertices.map((v) => v.toJson()).toList(),
  };

  factory Room.fromJson(Map<String, dynamic> j) {
    final rawVertices = (j['vertices'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(RoomVertex.fromJson)
        .toList();
    return Room(
      id: j['id'] as String? ?? '',
      name: j['name'] as String? ?? 'Pomieszczenie',
      x: (j['x'] as num?)?.toDouble() ?? 0,
      y: (j['y'] as num?)?.toDouble() ?? 0,
      w: (j['w'] as num?)?.toDouble() ?? 0,
      h: (j['h'] as num?)?.toDouble() ?? 0,
      vertices: rawVertices.length >= 3 ? rawVertices : const [],
    );
  }
}

/// Punkt pomiarowy: bieżący odczyt sieci zapisany w konkretnym miejscu.
/// Na Androidzie z RSSI w dBm, na iOS bez RSSI (system go nie udostępnia)
/// — wtedy punkt niesie jakość połączenia (ping/jitter/utrata), o ile
/// udało się ją zmierzyć.
class MeasurePoint {
  const MeasurePoint({
    required this.id,
    required this.time,
    this.roomId,
    this.roomName,
    this.x,
    this.y,
    this.note,
    this.ssid,
    this.bssid,
    this.rssiDbm,
    this.frequencyMhz,
    this.linkSpeedMbps,
    this.pingMs,
    this.jitterMs,
    this.lossPercent,
    this.gateway,
    this.dnsServers = const [],
    this.security,
    this.source = DataSource.measured,
  });

  final String id;
  final DateTime time;
  final String? roomId;
  final String? roomName;

  /// Pozycja na planie 0..1; null przy liście pomieszczeń bez rysunku.
  final double? x;
  final double? y;
  final String? note;
  final String? ssid;
  final String? bssid;
  final int? rssiDbm;
  final int? frequencyMhz;
  final int? linkSpeedMbps;
  final double? pingMs;
  final double? jitterMs;
  final double? lossPercent;
  final String? gateway;
  final List<String> dnsServers;
  final String? security;
  final DataSource source;

  String? get band => wifiBand(frequencyMhz);
  int? get channel => wifiChannel(frequencyMhz);
  bool get hasPosition => x != null && y != null;

  /// Miejsce/komentarz odczytu radaru; starsze punkty mają nazwę pokoju.
  String get placeLabel {
    final comment = note?.trim() ?? '';
    if (comment.isNotEmpty) return comment;
    final room = roomName?.trim() ?? '';
    return room.isEmpty ? 'Bez komentarza' : room;
  }

  MeasurePoint copyWith({
    String? note,
    String? roomId,
    String? roomName,
    bool clearNote = false,
    bool clearRoom = false,
    double? x,
    double? y,
  }) => MeasurePoint(
    id: id,
    time: time,
    roomId: clearRoom ? null : roomId ?? this.roomId,
    roomName: roomName ?? this.roomName,
    x: x ?? this.x,
    y: y ?? this.y,
    note: clearNote ? null : note ?? this.note,
    ssid: ssid,
    bssid: bssid,
    rssiDbm: rssiDbm,
    frequencyMhz: frequencyMhz,
    linkSpeedMbps: linkSpeedMbps,
    pingMs: pingMs,
    jitterMs: jitterMs,
    lossPercent: lossPercent,
    gateway: gateway,
    dnsServers: dnsServers,
    security: security,
    source: source,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'time': time.toIso8601String(),
    'roomId': roomId,
    'roomName': roomName,
    'x': x,
    'y': y,
    'note': note,
    'ssid': ssid,
    'bssid': bssid,
    'rssiDbm': rssiDbm,
    'frequencyMhz': frequencyMhz,
    'linkSpeedMbps': linkSpeedMbps,
    'pingMs': pingMs,
    'jitterMs': jitterMs,
    'lossPercent': lossPercent,
    'gateway': gateway,
    'dnsServers': dnsServers,
    'security': security,
    'source': source.name,
  };

  factory MeasurePoint.fromJson(Map<String, dynamic> j) => MeasurePoint(
    id: j['id'] as String? ?? '',
    time: DateTime.tryParse(j['time'] as String? ?? '') ?? DateTime.now(),
    roomId: j['roomId'] as String?,
    roomName: j['roomName'] as String?,
    x: (j['x'] as num?)?.toDouble(),
    y: (j['y'] as num?)?.toDouble(),
    note: j['note'] as String?,
    ssid: j['ssid'] as String?,
    bssid: j['bssid'] as String?,
    rssiDbm: (j['rssiDbm'] as num?)?.toInt(),
    frequencyMhz: (j['frequencyMhz'] as num?)?.toInt(),
    linkSpeedMbps: (j['linkSpeedMbps'] as num?)?.toInt(),
    pingMs: (j['pingMs'] as num?)?.toDouble(),
    jitterMs: (j['jitterMs'] as num?)?.toDouble(),
    lossPercent: (j['lossPercent'] as num?)?.toDouble(),
    gateway: j['gateway'] as String?,
    dnsServers: (j['dnsServers'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(),
    security: j['security'] as String?,
    source: DataSource.values.firstWhere(
      (s) => s.name == j['source'],
      orElse: () => DataSource.measured,
    ),
  );
}

/// Sieć z skanowania sąsiednich sieci (Android WifiManager scanResults).
class NearbyNetwork {
  const NearbyNetwork({
    this.ssid,
    required this.bssid,
    required this.frequencyMhz,
    required this.rssiDbm,
    this.capabilities,
    this.channelWidthMhz,
    this.wifiStandard,
  });

  final String? ssid;
  final String bssid;
  final int frequencyMhz;
  final int rssiDbm;
  final String? capabilities;
  final int? channelWidthMhz;
  final int? wifiStandard;

  String? get band => wifiBand(frequencyMhz);
  int? get channel => wifiChannel(frequencyMhz);
  String? get generation =>
      wifiGeneration(wifiStandard: wifiStandard, frequencyMhz: frequencyMhz);
  String? get security => securityFromCapabilities(capabilities);

  Map<String, Object?> toJson() => {
    'ssid': ssid,
    'bssid': bssid,
    'frequencyMhz': frequencyMhz,
    'rssiDbm': rssiDbm,
    'capabilities': capabilities,
    'channelWidthMhz': channelWidthMhz,
    'wifiStandard': wifiStandard,
  };

  factory NearbyNetwork.fromJson(Map<String, dynamic> j) => NearbyNetwork(
    ssid: j['ssid'] as String?,
    bssid: j['bssid'] as String? ?? '',
    frequencyMhz: (j['frequencyMhz'] as num?)?.toInt() ?? 0,
    rssiDbm: (j['rssiDbm'] as num?)?.toInt() ?? -127,
    capabilities: j['capabilities'] as String?,
    channelWidthMhz: (j['channelWidthMhz'] as num?)?.toInt(),
    wifiStandard: (j['wifiStandard'] as num?)?.toInt(),
  );

  factory NearbyNetwork.fromMap(Map<dynamic, dynamic> m) => NearbyNetwork(
    ssid: (m['ssid'] as String?)?.trim().isEmpty ?? true
        ? null
        : m['ssid'] as String,
    bssid: m['bssid'] as String? ?? '',
    frequencyMhz: (m['frequencyMhz'] as num?)?.toInt() ?? 0,
    rssiDbm: (m['rssiDbm'] as num?)?.toInt() ?? -127,
    capabilities: m['capabilities'] as String?,
    channelWidthMhz: (m['channelWidthMhz'] as num?)?.toInt(),
    wifiStandard: (m['wifiStandard'] as num?)?.toInt(),
  );
}

/// Zabezpieczenia z pola capabilities skanu, np. [WPA2-PSK-CCMP][ESS].
String? securityFromCapabilities(String? capabilities) {
  if (capabilities == null || capabilities.isEmpty) return null;
  final c = capabilities.toUpperCase();
  final wpa3 = c.contains('WPA3') || c.contains('SAE');
  final wpa2 = c.contains('WPA2') || c.contains('RSN');
  if (wpa3 && wpa2) return 'WPA2/WPA3';
  if (wpa3) return 'WPA3';
  if (wpa2) return 'WPA2';
  if (c.contains('WPA')) return 'WPA';
  if (c.contains('WEP')) return 'WEP';
  if (c.contains('OWE')) return 'OWE';
  return 'Otwarta';
}

/// Jeden pomiar obiektu. Osobny wpis w historii (nazwa + data),
/// pod raport z etapu 4 — bez przełącznika Przed/Po na ekranie Pomiar.
class Survey {
  Survey({
    required this.id,
    this.client = '',
    this.address = '',
    this.note = '',
    required this.createdAt,
    DateTime? updatedAt,
    this.planKind = PlanKind.drawn,
    this.meshView = false,
    List<Room>? rooms,
    List<MeasurePoint>? points,
    List<NearbyNetwork>? nearby,
    this.nearbyScannedAt,
    Map<String, String>? meshNodeRooms,
  }) : updatedAt = updatedAt ?? createdAt,
       rooms = rooms ?? [],
       points = points ?? [],
       nearby = nearby ?? [],
       meshNodeRooms = meshNodeRooms ?? {};

  final String id;
  String client;
  String address;
  String note;
  final DateTime createdAt;
  DateTime updatedAt;
  PlanKind planKind;

  /// Widok mesh bez połączenia z systemem mesh (MVP).
  bool meshView;
  final List<Room> rooms;
  final List<MeasurePoint> points;

  /// Ostatni skan sąsiednich sieci (Android) zapisany przy pomiarze.
  List<NearbyNetwork> nearby;
  DateTime? nearbyScannedAt;

  /// Zatwierdzone przez montera pomieszczenie węzła: BSSID -> nazwa.
  final Map<String, String> meshNodeRooms;

  String get title => client.trim().isEmpty ? 'Pomiar bez nazwy' : client;

  /// SSID pomiaru: z punktów albo ze skanu (najczęstszy).
  String? get ssid {
    for (final p in points.reversed) {
      if (p.ssid != null) return p.ssid;
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'client': client,
    'address': address,
    'note': note,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'planKind': planKind.name,
    'meshView': meshView,
    'rooms': rooms.map((r) => r.toJson()).toList(),
    'points': points.map((p) => p.toJson()).toList(),
    'nearby': nearby.map((n) => n.toJson()).toList(),
    'nearbyScannedAt': nearbyScannedAt?.toIso8601String(),
    'meshNodeRooms': meshNodeRooms,
  };

  factory Survey.fromJson(Map<String, dynamic> j) => Survey(
    id: j['id'] as String? ?? '',
    client: j['client'] as String? ?? '',
    address: j['address'] as String? ?? '',
    note: j['note'] as String? ?? '',
    createdAt:
        DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime.now(),
    updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
    planKind: PlanKind.fromName(j['planKind'] as String?),
    meshView: j['meshView'] as bool? ?? false,
    rooms: (j['rooms'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(Room.fromJson)
        .toList(),
    points: (j['points'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(MeasurePoint.fromJson)
        .toList(),
    nearby: (j['nearby'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(NearbyNetwork.fromJson)
        .toList(),
    nearbyScannedAt: DateTime.tryParse(j['nearbyScannedAt'] as String? ?? ''),
    meshNodeRooms: (j['meshNodeRooms'] as Map<String, dynamic>? ?? const {})
        .map((k, v) => MapEntry(k, v.toString())),
  );
}

// --- Progi zasięgu i mapa cieplna IDW ---

/// Progi legendy: zielony dobry, żółty średni, czerwony martwa strefa.
const goodRssiDbm = -60;
const deadRssiDbm = -75;

enum RssiClass { good, medium, dead }

RssiClass rssiClass(int rssiDbm) => rssiDbm >= goodRssiDbm
    ? RssiClass.good
    : rssiDbm >= deadRssiDbm
    ? RssiClass.medium
    : RssiClass.dead;

String rssiClassLabel(RssiClass c) => switch (c) {
  RssiClass.good => 'dobry',
  RssiClass.medium => 'średni',
  RssiClass.dead => 'martwa strefa',
};

/// Interpolacja IDW (inverse distance weighting, potęga 2) siły sygnału
/// w punkcie planu (x, y) na podstawie punktów z pozycją i RSSI.
/// Null, gdy nie ma żadnego takiego punktu — mapa nie udaje pomiaru.
double? idwRssi(List<MeasurePoint> points, double x, double y) {
  var weightSum = 0.0;
  var valueSum = 0.0;
  for (final p in points) {
    if (!p.hasPosition || p.rssiDbm == null) continue;
    final dx = p.x! - x;
    final dy = p.y! - y;
    final distSq = dx * dx + dy * dy;
    if (distSq < 1e-9) return p.rssiDbm!.toDouble();
    final w = 1 / distSq;
    weightSum += w;
    valueSum += w * p.rssiDbm!;
  }
  if (weightSum == 0) return null;
  return valueSum / weightSum;
}

// --- Składnik zasięgu (35%) ---

class CoverageResult {
  const CoverageResult({
    required this.score,
    required this.pointCount,
    required this.good,
    required this.medium,
    required this.dead,
    this.weakestDbm,
    this.weakestRoom,
    required this.basis,
  });

  final int score;
  final int pointCount;
  final int good;
  final int medium;
  final int dead;
  final int? weakestDbm;
  final String? weakestRoom;

  /// 'rssi' (Android) albo 'jakosc' (iOS, bez RSSI).
  final String basis;

  String get detail {
    if (basis == 'jakosc') {
      return 'Z $pointCount odczytów jakości połączenia (iOS nie udostępnia '
          'RSSI, więc zasięg oceniony z ping/jitter/utraty w punktach).';
    }
    final parts = <String>[
      'Odczyty: $pointCount, dobre $good, średnie $medium, '
          'martwe strefy $dead',
    ];
    if (weakestDbm != null) {
      parts.add(
        'najsłabszy $weakestDbm dBm'
        '${weakestRoom != null ? ' ($weakestRoom)' : ''}',
      );
    }
    return '${parts.join(', ')}.';
  }
}

/// Składnik zasięgu z punktów: udział dobrych/średnich/martwych
/// (dobry 100, średni 55, martwy 10) z karą za bardzo słaby najsłabszy
/// punkt. Bez punktów z RSSI, ale z jakością połączenia (iOS): średnia
/// jakości punktów. Bez punktów: null (brak pomiaru).
CoverageResult? coverageFromPoints(List<MeasurePoint> points) {
  final withRssi = points.where((p) => p.rssiDbm != null).toList();
  if (withRssi.isNotEmpty) {
    var good = 0, medium = 0, dead = 0;
    MeasurePoint? weakest;
    for (final p in withRssi) {
      switch (rssiClass(p.rssiDbm!)) {
        case RssiClass.good:
          good++;
        case RssiClass.medium:
          medium++;
        case RssiClass.dead:
          dead++;
      }
      if (weakest == null || p.rssiDbm! < weakest.rssiDbm!) weakest = p;
    }
    final n = withRssi.length;
    var score = (good * 100 + medium * 55 + dead * 10) / n;
    if (weakest!.rssiDbm! < -85) {
      score -= 10;
    } else if (weakest.rssiDbm! < -80) {
      score -= 5;
    }
    return CoverageResult(
      score: score.clamp(0, 100).round(),
      pointCount: n,
      good: good,
      medium: medium,
      dead: dead,
      weakestDbm: weakest.rssiDbm,
      weakestRoom: weakest.placeLabel,
      basis: 'rssi',
    );
  }
  final qualities = <int>[];
  for (final p in points) {
    final q = qualityScore(
      pingMs: p.pingMs,
      jitterMs: p.jitterMs,
      lossPercent: p.lossPercent,
    );
    if (q != null) qualities.add(q);
  }
  if (qualities.isEmpty) return null;
  final avg = qualities.reduce((a, b) => a + b) / qualities.length;
  return CoverageResult(
    score: avg.clamp(0, 100).round(),
    pointCount: qualities.length,
    good: 0,
    medium: 0,
    dead: 0,
    basis: 'jakosc',
  );
}

/// Najsłabsze punkty (rosnąco po RSSI), do listy martwych stref.
List<MeasurePoint> weakestPoints(List<MeasurePoint> points, {int limit = 5}) {
  final withRssi = points.where((p) => p.rssiDbm != null).toList()
    ..sort((a, b) => a.rssiDbm!.compareTo(b.rssiDbm!));
  return withRssi.take(limit).toList();
}

/// Wnioskowane zalecenie dodatkowego AP/węzła na podstawie martwych
/// i średnich punktów. Null, gdy wszystkie punkty dobre albo brak RSSI.
String? apRecommendation(List<MeasurePoint> points) {
  final weak =
      points
          .where((p) => p.rssiDbm != null && p.rssiDbm! < goodRssiDbm)
          .toList()
        ..sort((a, b) => a.rssiDbm!.compareTo(b.rssiDbm!));
  if (weak.isEmpty) return null;
  final worst = weak.first;
  final deadCount = weak.where((p) => p.rssiDbm! < deadRssiDbm).length;
  final where = 'w miejscu „${worst.placeLabel}”';
  final reason = deadCount > 0
      ? 'martwa strefa (najsłabszy odczyt ${worst.rssiDbm} dBm)'
      : 'średni zasięg (najsłabszy odczyt ${worst.rssiDbm} dBm)';
  return 'Rozważ dodatkowy punkt dostępowy albo węzeł mesh $where: $reason. '
      'Po montażu wykonaj ponowny pomiar w tych samych miejscach.';
}

/// Wynik pomieszczenia z jego punktów (lista pomieszczeń i plan).
class RoomResult {
  const RoomResult({
    required this.roomName,
    required this.pointCount,
    this.bestDbm,
    this.weakestDbm,
    this.avgPingMs,
  });

  final String roomName;
  final int pointCount;
  final int? bestDbm;
  final int? weakestDbm;
  final double? avgPingMs;

  String get label {
    if (pointCount == 0) return 'brak punktów';
    if (weakestDbm != null) {
      return weakestDbm == bestDbm
          ? '$weakestDbm dBm · ${rssiClassLabel(rssiClass(weakestDbm!))}'
          : 'od $weakestDbm do $bestDbm dBm';
    }
    if (avgPingMs != null) {
      return 'ping śr. ${avgPingMs!.toStringAsFixed(0)} ms (bez RSSI)';
    }
    return '$pointCount pkt bez RSSI';
  }
}

RoomResult roomResult(String roomName, List<MeasurePoint> points) {
  final mine = points.where((p) => p.roomName == roomName).toList();
  final rssis = mine.map((p) => p.rssiDbm).whereType<int>().toList();
  final pings = mine.map((p) => p.pingMs).whereType<double>().toList();
  return RoomResult(
    roomName: roomName,
    pointCount: mine.length,
    bestDbm: rssis.isEmpty ? null : rssis.reduce(math.max),
    weakestDbm: rssis.isEmpty ? null : rssis.reduce(math.min),
    avgPingMs: pings.isEmpty
        ? null
        : pings.reduce((a, b) => a + b) / pings.length,
  );
}

// --- Radar zasięgu: odczyty z komentarzem miejsca ---

/// Wszystkie typowe pomieszczenia i miejsca do wyboru z listy
/// rozwijalnej przy zapisie odczytu radaru. Własny komentarz monter
/// może dopisać obok, np. „za ścianą”.
const placeOptions = <String>[
  'Salon',
  'Salon przy TV',
  'Kuchnia',
  'Jadalnia',
  'Sypialnia',
  'Pokój dziecięcy',
  'Pokój gościnny',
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
  'Najdalszy kąt',
  'Inne miejsce',
];

/// Łączy pomieszczenie z listy rozwijalnej z własnym komentarzem,
/// np. „Salon przy TV” + „za ścianą” → „Salon przy TV, za ścianą”.
/// Komentarz, który już zawiera wybrane miejsce, zostaje bez zmian.
String? combinePlaceComment(String? place, String? comment) {
  final selected = place?.trim();
  final own = comment?.trim();
  final hasPlace = selected != null && selected.isNotEmpty;
  final hasComment = own != null && own.isNotEmpty;
  if (!hasPlace) return hasComment ? own : null;
  if (!hasComment) return selected;
  if (own.toLowerCase().startsWith(selected.toLowerCase())) return own;
  return '$selected, $own';
}

/// Rozdziela zapisane miejsce na pomieszczenie z listy i własny
/// komentarz, żeby edycja odczytu pokazała oba pola tak, jak przy
/// zapisie. Najdłuższe pasujące pomieszczenie wygrywa (np. „Salon
/// przy TV” przed „Salon”).
({String? place, String comment}) splitPlaceComment(String? saved) {
  final text = saved?.trim() ?? '';
  if (text.isEmpty) return (place: null, comment: '');
  final options = [...placeOptions]
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final option in options) {
    if (text == option) return (place: option, comment: '');
    if (text.startsWith('$option, ')) {
      return (place: option, comment: text.substring(option.length + 2));
    }
  }
  return (place: null, comment: text);
}

/// Jakość słownie dla radaru (progi jak legenda: -60/-75 dBm).
String signalQualityLabel(int rssiDbm) => switch (rssiClass(rssiDbm)) {
  RssiClass.good => 'dobry zasięg',
  RssiClass.medium => 'średni zasięg',
  RssiClass.dead => 'martwa strefa',
};

/// Wypełnienie paska radaru: -90 dBm pusty, -30 dBm pełny.
double signalBarFraction(int rssiDbm) =>
    ((rssiDbm + 90) / 60).clamp(0, 1).toDouble();

/// Podsumowanie zapisanych odczytów bieżącego pomiaru.
class ReadingsSummary {
  const ReadingsSummary({
    required this.count,
    this.strongest,
    this.weakest,
    required this.dead,
  });

  final int count;
  final MeasurePoint? strongest;
  final MeasurePoint? weakest;

  /// Odczyty poniżej progu martwej strefy (< -75 dBm), najsłabsze pierwsze.
  final List<MeasurePoint> dead;

  bool get isEmpty => count == 0;
}

ReadingsSummary summarizeReadings(List<MeasurePoint> points) {
  MeasurePoint? strongest;
  MeasurePoint? weakest;
  final dead = <MeasurePoint>[];
  for (final p in points) {
    final rssi = p.rssiDbm;
    if (rssi == null) continue;
    if (strongest == null || rssi > strongest.rssiDbm!) strongest = p;
    if (weakest == null || rssi < weakest.rssiDbm!) weakest = p;
    if (rssi < deadRssiDbm) dead.add(p);
  }
  dead.sort((a, b) => a.rssiDbm!.compareTo(b.rssiDbm!));
  return ReadingsSummary(
    count: points.length,
    strongest: strongest,
    weakest: weakest,
    dead: dead,
  );
}

// --- Widok mesh bez połączenia: grupowanie BSSID ---

/// Końcówka BSSID do rozpoznania węzła, np. „…:3F:9A”.
String bssidSuffix(String bssid) {
  final parts = bssid.split(':');
  if (parts.length >= 2) {
    return '…:${parts[parts.length - 2]}:${parts.last}'.toUpperCase();
  }
  return bssid.toUpperCase();
}

class MeshNodeInfo {
  const MeshNodeInfo({
    required this.bssid,
    this.strongestRssiDbm,
    this.bands = const [],
    this.channels = const [],
    this.suggestedRoom,
    this.pointCount = 0,
    this.seenInScan = false,
  });

  final String bssid;
  final int? strongestRssiDbm;
  final List<String> bands;
  final List<int> channels;

  /// Pomieszczenie najsilniejszego punktu z tym BSSID — propozycja
  /// do zatwierdzenia przez montera, nie fakt.
  final String? suggestedRoom;
  final int pointCount;
  final bool seenInScan;

  String get suffix => bssidSuffix(bssid);
}

/// Grupuje BSSID tej samej SSID ze skanu i punktów pomiarowych.
/// Kilka BSSID tej samej nazwy NIE dowodzi mesh — jeden router też ma
/// osobne BSSID dla pasm 2,4/5/6 GHz; UI mówi to wprost.
List<MeshNodeInfo> groupMeshNodes({
  required String? ssid,
  required List<NearbyNetwork> nearby,
  required List<MeasurePoint> points,
}) {
  if (ssid == null || ssid.isEmpty) return const [];
  final byBssid = <String, _NodeAcc>{};
  _NodeAcc acc(String bssid) =>
      byBssid.putIfAbsent(bssid.toLowerCase(), () => _NodeAcc(bssid));
  for (final n in nearby) {
    if (n.ssid != ssid || n.bssid.isEmpty) continue;
    final a = acc(n.bssid);
    a.seenInScan = true;
    a.addRssi(n.rssiDbm);
    if (n.band != null) a.bands.add(n.band!);
    if (n.channel != null) a.channels.add(n.channel!);
  }
  for (final p in points) {
    if (p.ssid != ssid || p.bssid == null || p.bssid!.isEmpty) continue;
    final a = acc(p.bssid!);
    a.pointCount++;
    if (p.rssiDbm != null) {
      a.addRssi(p.rssiDbm!);
      if (a.strongestPointRssi == null || p.rssiDbm! > a.strongestPointRssi!) {
        a.strongestPointRssi = p.rssiDbm;
        a.suggestedRoom = p.roomName;
      }
    }
    if (p.band != null) a.bands.add(p.band!);
    if (p.channel != null) a.channels.add(p.channel!);
  }
  final nodes = byBssid.values
      .map(
        (a) => MeshNodeInfo(
          bssid: a.bssid,
          strongestRssiDbm: a.strongestRssi,
          bands: a.bands.toList()..sort(),
          channels: a.channels.toList()..sort(),
          suggestedRoom: a.suggestedRoom,
          pointCount: a.pointCount,
          seenInScan: a.seenInScan,
        ),
      )
      .toList();
  nodes.sort(
    (a, b) =>
        (b.strongestRssiDbm ?? -127).compareTo(a.strongestRssiDbm ?? -127),
  );
  return nodes;
}

class _NodeAcc {
  _NodeAcc(this.bssid);
  final String bssid;
  int? strongestRssi;
  int? strongestPointRssi;
  String? suggestedRoom;
  int pointCount = 0;
  bool seenInScan = false;
  final bands = <String>{};
  final channels = <int>{};

  void addRssi(int rssi) {
    if (strongestRssi == null || rssi > strongestRssi!) strongestRssi = rssi;
  }
}

// --- Sąsiednie sieci: zakłócenia i rekomendacja kanału ---

/// Waga zakłócenia sąsiada zależna od jego siły sygnału.
double _neighborWeight(int rssiDbm) {
  if (rssiDbm >= -60) return 1;
  if (rssiDbm >= -70) return 0.7;
  if (rssiDbm >= -80) return 0.4;
  return 0.15;
}

/// Nakładanie kanałów 0..1. W paśmie 2,4 GHz kanały zachodzą na siebie
/// (pełny odstęp to 5 kanałów), w 5/6 GHz liczy się wspólna szerokość.
double channelOverlap({
  required int freqA,
  required int? widthA,
  required int freqB,
  required int? widthB,
}) {
  final bandA = wifiBand(freqA);
  if (bandA == null || bandA != wifiBand(freqB)) return 0;
  if (bandA == '2,4 GHz') {
    final chA = wifiChannel(freqA);
    final chB = wifiChannel(freqB);
    if (chA == null || chB == null) return 0;
    final diff = (chA - chB).abs();
    return diff >= 5 ? 0 : 1 - diff / 5;
  }
  final halfA = (widthA ?? 20) / 2;
  final halfB = (widthB ?? 20) / 2;
  final dist = (freqA - freqB).abs().toDouble();
  if (dist >= halfA + halfB) return 0;
  return 1 - dist / (halfA + halfB);
}

/// Suma zakłóceń na danym kanale/częstotliwości od obcych sieci
/// (własna SSID pomijana — węzły mesh i pasma własnego routera
/// nie są „sąsiadami”).
double interferenceAt({
  required List<NearbyNetwork> nearby,
  required String? ownSsid,
  required int frequencyMhz,
  int? widthMhz,
}) {
  var sum = 0.0;
  for (final n in nearby) {
    if (ownSsid != null && n.ssid == ownSsid) continue;
    final overlap = channelOverlap(
      freqA: frequencyMhz,
      widthA: widthMhz,
      freqB: n.frequencyMhz,
      widthB: n.channelWidthMhz,
    );
    if (overlap > 0) sum += overlap * _neighborWeight(n.rssiDbm);
  }
  return sum;
}

/// Składnik zakłóceń i doboru kanału (10%, tylko Android po skanie).
/// Bez skanu albo bez znanej własnej częstotliwości: null (brak pomiaru).
int? channelScore({
  required List<NearbyNetwork> nearby,
  required String? ownSsid,
  required int? ownFrequencyMhz,
}) {
  if (nearby.isEmpty || ownFrequencyMhz == null) return null;
  final interference = interferenceAt(
    nearby: nearby,
    ownSsid: ownSsid,
    frequencyMhz: ownFrequencyMhz,
  );
  return (100 - math.min(90, interference * 35)).clamp(0, 100).round();
}

class ChannelRecommendation {
  const ChannelRecommendation({
    required this.band,
    required this.channel,
    required this.currentChannel,
    required this.improves,
    required this.text,
  });

  final String band;
  final int channel;
  final int? currentChannel;

  /// Czy zalecany kanał jest wyraźnie mniej zakłócony od bieżącego.
  final bool improves;
  final String text;
}

/// Wnioskowana rekomendacja kanału dla pasma bieżącej sieci:
/// 2,4 GHz tylko 1/6/11, 5 GHz kanały 20 MHz z preferencją nie-DFS
/// przy remisie. Null bez skanu albo bez pasma.
ChannelRecommendation? recommendChannel({
  required List<NearbyNetwork> nearby,
  required String? ownSsid,
  required int? ownFrequencyMhz,
}) {
  if (nearby.isEmpty || ownFrequencyMhz == null) return null;
  final band = wifiBand(ownFrequencyMhz);
  if (band == null) return null;
  final currentChannel = wifiChannel(ownFrequencyMhz);
  final candidates = switch (band) {
    '2,4 GHz' => const [1, 6, 11],
    '5 GHz' => const [
      36,
      40,
      44,
      48,
      52,
      56,
      60,
      64,
      100,
      104,
      108,
      112,
      116,
      120,
      124,
      128,
      132,
      136,
      140,
    ],
    _ => const [1, 5, 9, 13, 17, 21, 25, 29],
  };
  int freqOf(int channel) => switch (band) {
    '2,4 GHz' => 2407 + channel * 5,
    '5 GHz' => 5000 + channel * 5,
    _ => 5950 + channel * 5,
  };
  bool isDfs(int channel) => band == '5 GHz' && channel >= 52 && channel <= 140;
  int? best;
  var bestInterference = double.infinity;
  for (final ch in candidates) {
    var interference = interferenceAt(
      nearby: nearby,
      ownSsid: ownSsid,
      frequencyMhz: freqOf(ch),
    );
    // Przy remisie wolimy kanał bez DFS (radar) i niższy numer.
    if (isDfs(ch)) interference += 0.05;
    if (interference < bestInterference - 1e-9) {
      bestInterference = interference;
      best = ch;
    }
  }
  final currentInterference = interferenceAt(
    nearby: nearby,
    ownSsid: ownSsid,
    frequencyMhz: ownFrequencyMhz,
  );
  // Przy remisie zostajemy na bieżącym kanale, zamiast kazać zmieniać
  // na równie dobry.
  if (currentChannel != null &&
      candidates.contains(currentChannel) &&
      currentInterference <= bestInterference + 0.05) {
    best = currentChannel;
    bestInterference = currentInterference;
  }
  final improves =
      best != currentChannel && currentInterference - bestInterference > 0.3;
  final text = improves
      ? 'Wnioskowana rekomendacja: kanał $best w paśmie $band jest mniej '
            'zakłócony przez sąsiednie sieci niż bieżący kanał '
            '$currentChannel. Zmiana kanału to decyzja montera/klienta.'
      : 'Bieżący kanał $currentChannel w paśmie $band jest dobrym wyborem '
            'wobec sąsiednich sieci (najmniej zakłócony: $best).';
  return ChannelRecommendation(
    band: band,
    channel: best!,
    currentChannel: currentChannel,
    improves: improves,
    text: text,
  );
}
