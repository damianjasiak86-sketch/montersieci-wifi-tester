import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import 'score.dart';
import 'survey.dart';

/// Dane bieżącej sieci odczytane natywnie:
/// Android: WifiManager + ConnectivityManager (LinkProperties),
/// iOS: NEHotspotNetwork (SSID/BSSID) + interfejs en0 + resolv.conf.
/// Czego system nie udostępnia, zostaje null i UI pokazuje to wprost.
class CurrentNetwork {
  const CurrentNetwork({
    this.ssid,
    this.bssid,
    this.rssiDbm,
    this.frequencyMhz,
    this.linkSpeedMbps,
    this.wifiStandard,
    this.security,
    this.ipAddress,
    this.prefixLength,
    this.gateway,
    this.dnsServers = const [],
    this.pingMs,
    this.jitterMs,
    this.lossPercent,
    this.locationPermissionGranted,
    this.error,
  });

  final String? ssid;
  final String? bssid;
  final int? rssiDbm;
  final int? frequencyMhz;
  final int? linkSpeedMbps;
  final int? wifiStandard;
  final String? security;
  final String? ipAddress;
  final int? prefixLength;
  final String? gateway;
  final List<String> dnsServers;
  final double? pingMs;
  final double? jitterMs;
  final double? lossPercent;
  final bool? locationPermissionGranted;
  final String? error;

  bool get isIos => Platform.isIOS;
  String? get generation =>
      wifiGeneration(wifiStandard: wifiStandard, frequencyMhz: frequencyMhz);
  String? get band => wifiBand(frequencyMhz);
  int? get channel => wifiChannel(frequencyMhz);

  factory CurrentNetwork.fromMap(Map<dynamic, dynamic> m) {
    double? asDouble(Object? v) => v is num ? v.toDouble() : null;
    int? asInt(Object? v) => v is num ? v.toInt() : null;
    return CurrentNetwork(
      ssid: m['ssid'] as String?,
      bssid: m['bssid'] as String?,
      rssiDbm: asInt(m['rssiDbm']),
      frequencyMhz: asInt(m['frequencyMhz']),
      linkSpeedMbps: asInt(m['linkSpeedMbps']),
      wifiStandard: asInt(m['wifiStandard']),
      security: m['security'] as String?,
      ipAddress: m['ipAddress'] as String?,
      prefixLength: asInt(m['prefixLength']),
      gateway: m['gateway'] as String?,
      dnsServers: (m['dnsServers'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      pingMs: asDouble(m['pingMs']),
      jitterMs: asDouble(m['jitterMs']),
      lossPercent: asDouble(m['lossPercent']),
      locationPermissionGranted: m['locationPermissionGranted'] as bool?,
      error: m['error'] as String?,
    );
  }

  NetworkScore buildScore({
    int? devicesScore,
    String? devicesDetail,
    int? coverageScore,
    String? coverageDetail,
    String? coverageRecommendation,
    int? channelScoreValue,
    String? channelDetail,
    String? channelRecommendation,
  }) {
    final w = scoreWeights(isIos: isIos);
    final quality = qualityScore(
      pingMs: pingMs,
      jitterMs: jitterMs,
      lossPercent: lossPercent,
    );
    final gwDns = gatewayDnsScore(
      gatewayKnown: gateway != null,
      dnsKnown: dnsServers.isNotEmpty,
      pingMs: pingMs,
    );
    final sec = securityScore(security);
    return NetworkScore(
      isIos: isIos,
      components: [
        ScoreComponent(
          id: 'coverage',
          name: 'Zasięg i pokrycie pomieszczeń',
          description:
              'Czy WiFi dociera do każdego pomieszczenia i gdzie są martwe strefy. '
              'Najważniejszy składnik, bo to on decyduje, czy klient ma zasięg tam, gdzie go potrzebuje.',
          weightPercent: w['coverage']!,
          score: coverageScore,
          source: coverageScore == null
              ? DataSource.noMeasurement
              : DataSource.measured,
          detail:
              coverageDetail ??
              'Brak punktów pomiarowych. Dodaj punkty w zakładce Pomiar.',
          recommendation:
              coverageRecommendation ??
              'Przejdź obiekt i postaw punkty pomiarowe.',
        ),
        ScoreComponent(
          id: 'quality',
          name: 'Jakość połączenia',
          description:
              'Ping do bramy, jego wahania (jitter) i utrata pakietów. '
              'Decyduje o płynności rozmów, wideokonferencji i gier.',
          weightPercent: w['quality']!,
          score: quality,
          source: quality == null
              ? DataSource.noMeasurement
              : DataSource.measured,
          detail: pingMs == null
              ? 'Nie udało się zmierzyć ping do bramy.'
              : 'Ping do bramy ${pingMs!.toStringAsFixed(0)} ms'
                    '${jitterMs != null ? ', jitter ${jitterMs!.toStringAsFixed(0)} ms' : ''}'
                    '${lossPercent != null ? ', utrata ${lossPercent!.toStringAsFixed(0)}%' : ''}.',
        ),
        ScoreComponent(
          id: 'gatewayDns',
          name: 'Brama, DNS i internet',
          description:
              'Czy brama odpowiada, czy DNS przydzielony przez DHCP działa i jak szybko '
              'zamienia nazwy na adresy. Wolny DNS wygląda dla klienta jak wolny internet.',
          weightPercent: w['gatewayDns']!,
          score: gwDns,
          source: gwDns == null
              ? DataSource.noMeasurement
              : DataSource.detected,
          detail:
              'Brama: ${gateway ?? 'nieznana'}, DNS: ${dnsServers.isEmpty ? 'nieznany' : dnsServers.join(', ')}.',
        ),
        if (!isIos)
          ScoreComponent(
            id: 'channel',
            name: 'Zakłócenia i dobór kanału',
            description:
                'Czy sąsiednie sieci nie pracują na tym samym kanale i czy kanał '
                'oraz jego szerokość są dobrze dobrane.',
            weightPercent: w['channel']!,
            score: channelScoreValue,
            source: channelScoreValue == null
                ? DataSource.noMeasurement
                : DataSource.inferred,
            detail:
                channelDetail ??
                'Brak skanu sąsiednich sieci. Uruchom skan w zakładce Pomiar.',
            recommendation: channelRecommendation,
          ),
        ScoreComponent(
          id: 'security',
          name: 'Bezpieczeństwo',
          description:
              'Sposób zabezpieczenia sieci: WPA3 jest najlepsze, WPA2 dobre, '
              'otwarta sieć albo WEP to ryzyko dla klienta.',
          weightPercent: w['security']!,
          score: sec,
          source: sec == null
              ? (isIos ? DataSource.unavailable : DataSource.noMeasurement)
              : DataSource.detected,
          detail: security == null
              ? (isIos
                    ? 'iOS nie udostępnia zabezpieczeń bieżącej sieci.'
                    : 'Nie udało się odczytać zabezpieczeń sieci.')
              : 'Zabezpieczenia: $security.',
          recommendation: (sec != null && sec < 85)
              ? 'Zalecane WPA3 albo WPA2/WPA3.'
              : null,
        ),
        ScoreComponent(
          id: 'devices',
          name: 'Osiągalność urządzeń',
          description:
              'Czy wykryte w sieci urządzenia (kamery, drukarka, rejestrator) '
              'odpowiadają z telefonu montera.',
          weightPercent: w['devices']!,
          score: devicesScore,
          source: devicesScore == null
              ? DataSource.noMeasurement
              : DataSource.detected,
          detail:
              devicesDetail ??
              'Brak skanu urządzeń. Uruchom skan w zakładce Urządzenia.',
        ),
      ],
    );
  }
}

/// Wynik skanu sąsiednich sieci (Android). Na iOS skan jest niedostępny
/// systemowo i UI pokazuje to wprost, bez wywoływania kanału.
class WifiScanResult {
  const WifiScanResult({
    this.networks = const [],
    this.throttled = false,
    this.locationGranted = true,
    this.wifiEnabled = true,
    this.error,
  });

  final List<NearbyNetwork> networks;

  /// Android ogranicza częstość skanów; wtedy wyniki mogą być z cache.
  final bool throttled;
  final bool locationGranted;
  final bool wifiEnabled;
  final String? error;
}

class NetworkService {
  static const _channel = MethodChannel('pl.montersieci/network');

  Future<CurrentNetwork> fetch() async {
    try {
      final map = await _channel
          .invokeMapMethod<dynamic, dynamic>('getNetworkInfo')
          .timeout(const Duration(seconds: 15));
      if (map == null) {
        return const CurrentNetwork(error: 'Brak danych z systemu.');
      }
      return CurrentNetwork.fromMap(map);
    } on PlatformException catch (e) {
      return CurrentNetwork(error: e.message ?? e.code);
    } catch (e) {
      return CurrentNetwork(error: 'Nie udało się odczytać sieci: $e');
    }
  }

  /// Skan sąsiednich sieci przez WifiManager (tylko Android, wymaga
  /// zgody na lokalizację i włączonej lokalizacji w systemie).
  Future<WifiScanResult> scanWifi() async {
    try {
      final map = await _channel
          .invokeMapMethod<dynamic, dynamic>('scanWifi')
          .timeout(const Duration(seconds: 25));
      if (map == null) {
        return const WifiScanResult(error: 'Brak wyników skanu z systemu.');
      }
      final raw = map['results'] as List<dynamic>? ?? const [];
      final networks =
          raw
              .whereType<Map<dynamic, dynamic>>()
              .map(NearbyNetwork.fromMap)
              .where((n) => n.bssid.isNotEmpty && n.frequencyMhz > 0)
              .toList()
            ..sort((a, b) => b.rssiDbm.compareTo(a.rssiDbm));
      return WifiScanResult(
        networks: networks,
        throttled: map['throttled'] as bool? ?? false,
        locationGranted: map['locationGranted'] as bool? ?? true,
        wifiEnabled: map['wifiEnabled'] as bool? ?? true,
        error: map['error'] as String?,
      );
    } on PlatformException catch (e) {
      return WifiScanResult(error: e.message ?? e.code);
    } catch (e) {
      return WifiScanResult(error: 'Nie udało się wykonać skanu: $e');
    }
  }

  /// Kopiuje plik (zdjęcie planu) do pamięci aplikacji i zwraca nową
  /// ścieżkę. Dane zostają na telefonie.
  Future<String?> copyToAppStorage(String sourcePath, String name) async {
    try {
      return await _channel.invokeMethod<String>('copyToAppStorage', {
        'sourcePath': sourcePath,
        'name': name,
      });
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteAppFile(String path) async {
    try {
      await _channel.invokeMethod<void>('deleteAppFile', {'path': path});
    } catch (_) {}
  }

  /// true tylko przy pierwszym uruchomieniu (komunikat iOS).
  Future<bool> consumeFirstRun() async {
    try {
      return await _channel.invokeMethod<bool>('consumeFirstRun') ?? false;
    } catch (_) {
      return false;
    }
  }
}
