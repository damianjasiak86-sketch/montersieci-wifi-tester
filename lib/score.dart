// Zasady oceny sieci 0-100 (plan budowy, 2026-12-20).
// Ocena nie może udawać pomiaru, którego jeszcze nie było:
// bez punktów zasięgu wynik całkowity jest null (ocena wstępna).

enum DataSource {
  measured('zmierzone'),
  detected('wykryte'),
  inferred('wnioskowane'),
  manual('wpisane ręcznie'),
  unavailable('niedostępne na tej platformie'),
  noMeasurement('brak pomiaru');

  const DataSource(this.label);
  final String label;
}

class ScoreComponent {
  const ScoreComponent({
    required this.id,
    required this.name,
    required this.description,
    required this.weightPercent,
    this.score,
    this.source = DataSource.noMeasurement,
    this.detail,
    this.recommendation,
  });

  final String id;
  final String name;
  final String description;
  final int weightPercent;

  /// 0-100 albo null = brak pomiaru tego składnika.
  final int? score;
  final DataSource source;
  final String? detail;
  final String? recommendation;
}

class NetworkScore {
  const NetworkScore({required this.components, required this.isIos});

  final List<ScoreComponent> components;
  final bool isIos;

  /// Pełna ocena dopiero po punktach zasięgu i teście bramy/DNS.
  /// Bez punktów albo bez bramy/DNS ocena jest wstępna i bez liczby.
  bool get isPreliminary {
    int? scoreOf(String id) {
      for (final c in components) {
        if (c.id == id) return c.score;
      }
      return null;
    }

    return scoreOf('coverage') == null || scoreOf('gatewayDns') == null;
  }

  /// Średnia ważona; null przy ocenie wstępnej (nie pokazujemy liczby).
  int? get total {
    if (isPreliminary) return null;
    var sum = 0.0;
    var weight = 0;
    for (final c in components) {
      if (c.score != null) {
        sum += c.score! * c.weightPercent;
        weight += c.weightPercent;
      }
    }
    if (weight == 0) return null;
    return (sum / weight).round();
  }

  String get totalLabel {
    final t = total;
    if (t == null) return 'Ocena wstępna';
    if (t >= 90) return 'Bardzo dobra';
    if (t >= 75) return 'Dobra';
    if (t >= 60) return 'Średnia';
    return 'Słaba';
  }
}

/// Wagi składników; na iOS 10% kanałów przechodzi na jakość połączenia.
Map<String, int> scoreWeights({required bool isIos}) => {
  'coverage': 35,
  'quality': isIos ? 30 : 20,
  'gatewayDns': 15,
  'channel': isIos ? 0 : 10,
  'security': 10,
  'devices': 10,
};

int? qualityScore({double? pingMs, double? jitterMs, double? lossPercent}) {
  if (pingMs == null && lossPercent == null) return null;
  var score = 100.0;
  if (pingMs != null) {
    if (pingMs > 5) score -= (pingMs - 5) * 0.8;
  } else {
    score -= 40;
  }
  if (jitterMs != null && jitterMs > 5) score -= (jitterMs - 5) * 1.5;
  if (lossPercent != null) score -= lossPercent * 4;
  return score.clamp(0, 100).round();
}

int? securityScore(String? security) {
  if (security == null) return null;
  final s = security.toUpperCase();
  if (s.contains('WPA3')) return 100;
  if (s.contains('WPA2')) return 85;
  if (s.contains('WPA')) return 60;
  if (s.contains('WEP')) return 20;
  if (s.contains('OPEN') || s.contains('OTWARTA')) return 0;
  return null;
}

int? gatewayDnsScore({
  required bool gatewayKnown,
  required bool dnsKnown,
  double? pingMs,
}) {
  if (!gatewayKnown && !dnsKnown) return null;
  var score = 0;
  if (gatewayKnown) score += 40;
  if (dnsKnown) score += 30;
  if (pingMs != null) score += pingMs <= 20 ? 30 : 15;
  return score.clamp(0, 100);
}

/// Generacja WiFi ze standardu 802.11 (Android WifiInfo.wifiStandard)
/// i częstotliwości (6E = ax w paśmie 6 GHz).
String? wifiGeneration({int? wifiStandard, int? frequencyMhz}) {
  switch (wifiStandard) {
    case 8: // 11be
      return 'WiFi 7';
    case 6: // 11ax
      return (frequencyMhz != null && frequencyMhz >= 5925)
          ? 'WiFi 6E'
          : 'WiFi 6';
    case 5: // 11ac
      return 'WiFi 5';
    case 4: // 11n
      return 'WiFi 4';
    default:
      return null;
  }
}

String? wifiBand(int? frequencyMhz) {
  if (frequencyMhz == null) return null;
  if (frequencyMhz >= 5925) return '6 GHz';
  if (frequencyMhz >= 4900) return '5 GHz';
  if (frequencyMhz >= 2400) return '2,4 GHz';
  return null;
}

int? wifiChannel(int? frequencyMhz) {
  if (frequencyMhz == null) return null;
  if (frequencyMhz == 2484) return 14;
  if (frequencyMhz >= 2412 && frequencyMhz <= 2472) {
    return (frequencyMhz - 2407) ~/ 5;
  }
  if (frequencyMhz >= 5000 && frequencyMhz < 5925) {
    return (frequencyMhz - 5000) ~/ 5;
  }
  if (frequencyMhz >= 5955) return (frequencyMhz - 5950) ~/ 5;
  return null;
}
