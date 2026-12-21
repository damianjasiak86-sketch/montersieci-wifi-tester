import 'package:flutter_test/flutter_test.dart';
import 'package:montersieci_wifi_tester/score.dart';

void main() {
  test('wagi sumuja sie do 100 na Androidzie i iOS', () {
    for (final isIos in [false, true]) {
      final sum = scoreWeights(isIos: isIos).values.fold(0, (a, b) => a + b);
      expect(sum, 100);
    }
    expect(scoreWeights(isIos: true)['quality'], 30);
    expect(scoreWeights(isIos: true)['channel'], 0);
  });

  test('bez punktow zasiegu ocena jest wstepna i bez liczby', () {
    final score = NetworkScore(
      isIos: false,
      components: [
        ScoreComponent(
          id: 'coverage',
          name: 'Zasieg',
          description: '',
          weightPercent: 35,
        ),
        ScoreComponent(
          id: 'quality',
          name: 'Jakosc',
          description: '',
          weightPercent: 20,
          score: 90,
        ),
      ],
    );
    expect(score.isPreliminary, isTrue);
    expect(score.total, isNull);
  });

  test('przyklad z prototypu daje 82/100', () {
    ScoreComponent c(String id, int w, int s) => ScoreComponent(
      id: id,
      name: id,
      description: '',
      weightPercent: w,
      score: s,
    );
    final score = NetworkScore(
      isIos: false,
      components: [
        c('coverage', 35, 68),
        c('quality', 20, 88),
        c('gatewayDns', 15, 95),
        c('channel', 10, 80),
        c('security', 10, 100),
        c('devices', 10, 86),
      ],
    );
    expect(score.total, 82);
    expect(score.totalLabel, 'Dobra');
  });

  test('generacja WiFi ze standardu i pasma', () {
    expect(wifiGeneration(wifiStandard: 4, frequencyMhz: 2437), 'WiFi 4');
    expect(wifiGeneration(wifiStandard: 5, frequencyMhz: 5180), 'WiFi 5');
    expect(wifiGeneration(wifiStandard: 6, frequencyMhz: 5180), 'WiFi 6');
    expect(wifiGeneration(wifiStandard: 6, frequencyMhz: 6105), 'WiFi 6E');
    expect(wifiGeneration(wifiStandard: 8, frequencyMhz: 6105), 'WiFi 7');
    expect(wifiGeneration(wifiStandard: null), isNull);
  });

  test('kanal i pasmo z czestotliwosci', () {
    expect(wifiChannel(2437), 6);
    expect(wifiChannel(5220), 44);
    expect(wifiBand(2437), '2,4 GHz');
    expect(wifiBand(5220), '5 GHz');
    expect(wifiBand(6105), '6 GHz');
  });

  test('jakosc i bezpieczenstwo', () {
    expect(qualityScore(pingMs: 2, jitterMs: 1, lossPercent: 0), 100);
    expect(qualityScore(pingMs: null, lossPercent: 100), 0);
    expect(securityScore('WPA3'), 100);
    expect(securityScore('WPA2'), 85);
    expect(securityScore('Otwarta'), 0);
    expect(securityScore(null), isNull);
  });
}
