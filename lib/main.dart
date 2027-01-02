import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import 'devices.dart';
import 'hardware_db.dart';
import 'help_header.dart';
import 'hardware_db_update.dart';
import 'network_info.dart';
import 'online_spec.dart';
import 'router_identity.dart';
import 'settings_page.dart';
import 'survey.dart';
import 'survey_page.dart';

import 'package:url_launcher/url_launcher.dart';

import 'score.dart';

const navy = Color(0xFF081A3D);
const navyCard = Color(0xFF0D2147);
const navyBorder = Color(0xFF1D3A6E);
const cyan = Color(0xFF22D3EE);
const green = Color(0xFF22C55E);
const orange = Color(0xFFF59E0B);
const muted = Color(0xFF9DB8D8);

void main() => runApp(const MonterSieciApp());

class MonterSieciApp extends StatelessWidget {
  const MonterSieciApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MonterSieci: WiFi Tester',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF06122B),
        colorScheme: const ColorScheme.dark(
          primary: cyan,
          secondary: green,
          surface: navyCard,
        ),
        cardTheme: CardThemeData(
          color: navyCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
            side: const BorderSide(color: navyBorder),
          ),
        ),
      ),
      home: const HomeShell(),
    );
  }
}

/// Ekran ładowania pokazywany od startu Fluttera do pierwszego odczytu sieci.
/// Ten sam granat co natywny splash Androida/iOS, żeby przejście nie migało.
/// Pasek ładowania rośnie do 90% podczas odczytu sieci i domyka się
/// do 100%, gdy dane są gotowe, tuż przed przejściem na ekran Start.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key, this.ready = false, this.onFinished});

  /// true, gdy pierwszy odczyt sieci się zakończył.
  final bool ready;
  final VoidCallback? onFinished;

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  // Pasek NIE jest liczony z czasu ściennego. Na słabym telefonie
  // (Huawei DRA-L21, Android 8.1, build debug) silnik Fluttera startuje
  // długo, a natywny launch screen Androida przykrywa pierwsze klatki.
  // AnimationController liczył procent z upływu czasu, więc gdy ekran
  // wreszcie się pokazał, pasek był już przy ok. 90% — także po starcie
  // animacji w post-frame callbacku, bo pierwsza klatka frameworka nie
  // znaczy jeszcze, że powierzchnia jest widoczna dla użytkownika.
  // Teraz procent rośnie o stały krok przy każdym dostarczonym ticku
  // timera: jeśli telefon jest wolny i ticki przychodzą rzadziej, splash
  // trwa dłużej, ale monter zawsze widzi wzrost od niskiego procentu.
  int _percent = 0;
  Timer? _timer;
  bool _started = false;

  static const _tick = Duration(milliseconds: 70);
  static const _step =
      2; // 0->90% w 45 tickach, ok. 3,2 s przy płynnych klatkach

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Krótka pauza po pierwszej klatce: natywny splash zdąży zejść,
      // a pasek rusza dopiero, gdy ekran jest faktycznie widoczny.
      Future<void>.delayed(const Duration(milliseconds: 350), _start);
    });
  }

  void _start() {
    if (!mounted || _started) return;
    _started = true;
    _timer = Timer.periodic(_tick, (_) {
      if (!mounted) return;
      final target = widget.ready ? 100 : 90;
      if (_percent >= target) {
        if (widget.ready && _percent >= 100) {
          _timer?.cancel();
          widget.onFinished?.call();
        }
        return;
      }
      setState(() => _percent = (_percent + _step).clamp(0, target));
      if (widget.ready && _percent >= 100) {
        _timer?.cancel();
        // 100% ma chwilę zostać na ekranie, zanim wejdzie Start.
        Future<void>.delayed(const Duration(milliseconds: 250), () {
          if (mounted) widget.onFinished?.call();
        });
      }
    });
  }

  @override
  void didUpdateWidget(SplashPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ready && !oldWidget.ready && !_started) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _stage(int percent) {
    if (percent >= 100) return 'Gotowe';
    if (percent >= 75) return 'Sprawdzam bramę i DNS…';
    if (percent >= 45) return 'Odczytuję sieć WiFi…';
    if (percent >= 15) return 'Przygotowuję pomiar…';
    return 'Ładowanie…';
  }

  @override
  Widget build(BuildContext context) {
    final value = _percent / 100;
    return Scaffold(
      backgroundColor: const Color(0xFF061257),
      body: Center(
        child: FractionallySizedBox(
          widthFactor: 0.78,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Image(
                image: AssetImage('assets/splash-icon.png'),
                width: 144,
                height: 144,
              ),
              const SizedBox(height: 24),
              const Text(
                'MonterSieci: WiFi Tester',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 36),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: value,
                  minHeight: 12,
                  backgroundColor: const Color(0xFF1D3A6E),
                  valueColor: const AlwaysStoppedAnimation<Color>(green),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _stage(_percent),
                    style: const TextStyle(color: muted, fontSize: 15),
                  ),
                  Text(
                    '$_percent%',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  CurrentNetwork? _network;
  bool _loading = true;
  bool _initialLoading = true;
  bool _splashFinished = false;
  ScanResult? _scanResult;
  List<Survey> _surveys = [];
  final _service = NetworkService();

  @override
  void initState() {
    super.initState();
    _refresh();
    _maybeShowIosNotice();
    SurveyStore.load().then((surveys) {
      if (mounted) setState(() => _surveys = surveys);
    });
  }

  Future<void> _maybeShowIosNotice() async {
    final first = await _service.consumeFirstRun();
    if (!mounted || !first || !Platform.isIOS) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pomiar na iPhonie'),
        content: const Text(
          'Na iPhonie iOS nie pozwala aplikacji skanować sąsiednich sieci WiFi '
          'ani odczytywać ich kanałów i siły sygnału. Pomiar skupi się na sieci '
          'klienta, do której jesteś podłączony. Pełną analizę kanałów i zakłóceń '
          'wykonasz w wersji na Androida.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Rozumiem'),
          ),
        ],
      ),
    );
  }

  Future<void> _refresh({bool autoRetry = true}) async {
    setState(() => _loading = true);
    final net = await _service.fetch();
    if (!mounted) return;
    // Zmiana sieci/routera unieważnia wynik skanu z poprzedniej sieci:
    // ten sam adres bramy u innego klienta to inny router.
    final identityChanged = scanNetworkKeyOf(_network) != scanNetworkKeyOf(net);
    setState(() {
      _network = net;
      _loading = false;
      _initialLoading = false;
      if (identityChanged) _scanResult = null;
    });
    // Android potrafi przy pierwszym odczycie po starcie zwrócić brak RSSI
    // (wartość wartownicza -127), mimo że telefon jest podłączony do WiFi.
    // Jeśli widać sieć, a brakuje siły sygnału, ponów odczyt raz po chwili,
    // zamiast zostawiać „niedostępna” do ręcznego odświeżenia.
    if (autoRetry &&
        !Platform.isIOS &&
        net.rssiDbm == null &&
        (net.ssid != null || net.frequencyMhz != null)) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (mounted) await _refresh(autoRetry: false);
    }
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: navy,
          appBar: AppBar(
            backgroundColor: navy,
            title: const Text('Ustawienia'),
          ),
          body: const SettingsPage(active: true),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_splashFinished) {
      return SplashPage(
        ready: !_initialLoading,
        onFinished: () {
          if (mounted) setState(() => _splashFinished = true);
        },
      );
    }
    final pages = [
      StartPage(
        network: _network,
        loading: _loading,
        scanResult: _scanResult,
        surveys: _surveys,
        onRefresh: _refresh,
        onNewSurvey: () => setState(() => _tab = 1),
      ),
      SurveyPage(
        surveys: _surveys,
        network: _network,
        onSurveysChanged: (surveys) {
          setState(() => _surveys = surveys);
          SurveyStore.save(surveys);
        },
        onRefreshNetwork: _refresh,
        onShowScore: (score) => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ScoreDetailPage(score: score)),
        ),
      ),
      DevicesPage(
        network: _network,
        scanResult: _scanResult,
        onScanResult: (result) => setState(() => _scanResult = result),
        onRefreshNetwork: _refresh,
      ),
      HardwarePage(
        network: _network,
        scanResult: _scanResult,
        onOpenSettings: _openSettings,
      ),
      const ReportPage(),
    ];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: navy,
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFF0A1E4D),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: navyBorder),
              ),
              child: const Icon(Icons.home, color: cyan, size: 21),
            ),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'Monter',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                      TextSpan(
                        text: 'Sieci',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                          color: cyan,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  'WiFi Tester · dom klienta',
                  style: TextStyle(fontSize: 11, color: muted),
                ),
              ],
            ),
            const Spacer(),
            IconButton(
              icon: const Icon(Icons.settings_outlined, color: cyan),
              tooltip: 'Ustawienia',
              onPressed: _openSettings,
            ),
            if (_network?.generation != null)
              Chip(
                label: Text(_network!.generation!),
                backgroundColor: const Color(0xFF16A34A),
                labelStyle: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
                side: BorderSide.none,
              ),
          ],
        ),
      ),
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: NavigationBar(
        backgroundColor: navy,
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          setState(() => _tab = i);
          // Monter przełącza się między routerami przy otwartej aplikacji.
          // Wejście na Urządzenia/Sprzęt odczytuje sieć od nowa, żeby
          // rozpoznanie dotyczyło bieżącego routera, a nie poprzedniego.
          if (i == 1 || i == 2 || i == 3) _refresh();
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            label: 'Start',
          ),
          NavigationDestination(
            icon: Icon(Icons.wifi_tethering),
            label: 'Pomiar',
          ),
          NavigationDestination(
            icon: Icon(Icons.devices_other),
            label: 'Urządzenia',
          ),
          NavigationDestination(icon: Icon(Icons.router), label: 'Sprzęt'),
          NavigationDestination(
            icon: Icon(Icons.description_outlined),
            label: 'Raport',
          ),
        ],
      ),
    );
  }
}

/// Tożsamość bieżącej sieci do wiązania rozpoznania routera i skanu.
RouterNetworkIdentity routerIdentityOf(CurrentNetwork? net) =>
    RouterNetworkIdentity.fromNetwork(
      ssid: net?.ssid,
      bssid: net?.bssid,
      gateway: net?.gateway,
    );

/// Klucz sieci dla wyniku skanu urządzeń. Celowo bez BSSID: w sieci mesh
/// telefon przełącza się między węzłami (BSSID zmienia się w trakcie
/// skanu), a przy pierwszym odczycie BSSID bywa jeszcze nieznany — wynik
/// skanu tej samej sieci (SSID + brama) nie może przez to znikać z listy.
String scanNetworkKeyOf(CurrentNetwork? net) {
  final id = routerIdentityOf(net);
  if (id.ssid != null || id.gateway != null) {
    return 'scan:ssid:${id.ssid ?? ''}|gw:${id.gateway ?? ''}';
  }
  return 'scan:${id.fingerprint}';
}

/// Sekcja zwijana: nagłówek ze strzałką, treść dopiero po dotknięciu.
/// Źródła, podstawy i diagnostyka na ekranie Sprzęt są domyślnie
/// zwinięte, żeby nie zalewały ekranu tekstem.
class CollapsibleSection extends StatelessWidget {
  const CollapsibleSection({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        title: Text(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle!,
                style: const TextStyle(color: muted, fontSize: 13),
              ),
        children: children,
      ),
    );
  }
}

Widget sourceChip(DataSource source) =>
    Text(source.label, style: const TextStyle(color: cyan, fontSize: 11));

class DataRow extends StatelessWidget {
  const DataRow({
    super.key,
    required this.label,
    required this.value,
    required this.source,
    this.detail,
  });

  final String label;
  final String value;
  final DataSource source;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Stałe proporcje kolumn: długa wartość (pasma/prędkości,
          // porty, adres strony producenta) zawija się w swojej
          // kolumnie i nie rozpycha wiersza ani nie ściska etykiety.
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(color: muted, fontSize: 13)),
                if (detail != null)
                  Text(
                    detail!,
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  value,
                  textAlign: TextAlign.right,
                  softWrap: true,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    height: 1.3,
                  ),
                ),
                sourceChip(source),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Wiersz karty Sprzęt: etykieta po lewej, wartość po prawej w jednej
/// linii (jak karta IP/brama/DNS na Starcie), a źródło i wyjaśnienie
/// pełną szerokością pod wierszem, żeby długi napis nie ściskał tekstu.
class HardwareRow extends StatelessWidget {
  const HardwareRow({
    super.key,
    required this.label,
    required this.value,
    required this.source,
    this.detail,
  });

  final String label;
  final String value;
  final DataSource source;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(label, style: const TextStyle(color: muted, fontSize: 15)),
              const SizedBox(width: 12),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    value,
                    softWrap: false,
                    maxLines: 1,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          sourceChip(source),
          if (detail != null) ...[
            const SizedBox(height: 4),
            Text(
              detail!,
              style: const TextStyle(color: muted, fontSize: 13, height: 1.35),
            ),
          ],
        ],
      ),
    );
  }
}

class StartPage extends StatelessWidget {
  const StartPage({
    super.key,
    required this.network,
    required this.loading,
    required this.scanResult,
    required this.surveys,
    required this.onRefresh,
    required this.onNewSurvey,
  });

  final CurrentNetwork? network;
  final bool loading;
  final ScanResult? scanResult;

  /// Pomiary zasięgu z zakładki Pomiar; najnowszy z punktami dla
  /// bieżącej sieci zasila składnik zasięgu (i kanałów po skanie).
  final List<Survey> surveys;
  final Future<void> Function() onRefresh;
  final VoidCallback onNewSurvey;

  /// Ocena z punktami najnowszego pomiaru tej sieci (etap 3).
  /// Bez punktów zasięgu ocena jest wstępna i bez liczby.
  NetworkScore? _scoreFor(CurrentNetwork? net) {
    if (net == null) return null;
    Survey? survey;
    for (final candidate in surveys) {
      if (candidate.points.isEmpty) continue;
      if (net.ssid != null &&
          candidate.ssid != null &&
          candidate.ssid != net.ssid) {
        continue;
      }
      survey = candidate;
      break;
    }
    final coverage = survey == null ? null : coverageFromPoints(survey.points);
    final channel = (survey == null || Platform.isIOS)
        ? null
        : channelScore(
            nearby: survey.nearby,
            ownSsid: net.ssid,
            ownFrequencyMhz: net.frequencyMhz,
          );
    final recommendation = survey == null
        ? null
        : recommendChannel(
            nearby: survey.nearby,
            ownSsid: net.ssid,
            ownFrequencyMhz: net.frequencyMhz,
          );
    return net.buildScore(
      devicesScore: scanResult?.reachabilityScore,
      devicesDetail: scanResult == null
          ? null
          : 'Skan urządzeń: znaleziono '
                '${scanResult!.devices.length}, '
                'odpowiada '
                '${scanResult!.devices.where((d) => d.responds).length}. '
                'Lista z telefonu montera; uśpione '
                'albo w innej podsieci/VLAN mogą '
                'się nie pokazać.',
      coverageScore: coverage?.score,
      coverageDetail: coverage == null
          ? null
          : '${coverage.detail} Pomiar: ${survey!.title} '
                '(${formatDateTime(survey.createdAt)}).',
      coverageRecommendation: survey == null
          ? null
          : apRecommendation(survey.points),
      channelScoreValue: channel,
      channelDetail: channel == null
          ? null
          : 'Skan sąsiednich sieci z pomiaru „${survey!.title}” '
                '(${survey.nearby.length} sieci, wnioskowane).',
      channelRecommendation: recommendation?.improves == true
          ? recommendation!.text
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final net = network;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(
                child: HelpHeader(
                  title: 'SSID sieci:',
                  fontSize: 14,
                  helpTitle: 'Ekran Start',
                  helpText:
                      'Wartości są oznaczone źródłem: zmierzone, wykryte, '
                      'wnioskowane albo niedostępne na tym telefonie. '
                      'DNS innych urządzeń jest wnioskowane z DHCP — telefon '
                      'bezpośrednio ich nie widzi. Starszy Android i iOS '
                      'mogą nie udostępniać generacji WiFi, zabezpieczeń, '
                      'kanału ani siły sygnału; aplikacja wtedy pisze to '
                      'wprost i nie zgaduje. Pełna ocena sieci powstaje '
                      'dopiero po punktach pomiaru zasięgu.',
                ),
              ),
              if (loading)
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                IconButton(
                  tooltip: 'Odczytaj sieć ponownie',
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh, color: cyan),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          Text(
            net?.ssid ?? 'Nie odczytano nazwy sieci',
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
          ),
          if (net?.ssid == null && !loading)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                Platform.isIOS
                    ? 'iOS pokazuje SSID tylko po zgodzie na lokalizację '
                          'i z uprawnieniem WiFi Information. Sprawdź też, czy '
                          'telefon jest podłączony do WiFi klienta.'
                    : 'Android pokazuje SSID tylko po zgodzie na lokalizację '
                          'i przy włączonej lokalizacji. Sprawdź też, czy telefon '
                          'jest podłączony do WiFi klienta.',
                style: const TextStyle(color: orange, fontSize: 14),
              ),
            ),
          const SizedBox(height: 20),
          if (net == null)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Row(
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        'Odczytuję bieżącą sieć…',
                        style: TextStyle(fontSize: 17),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            _signalSection(net, _scoreFor(net)),
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.45,
              children: [
                _MetricTile(
                  label: 'Pasmo',
                  value: net.band ?? 'niedostępne',
                  source: net.band != null
                      ? DataSource.measured
                      : DataSource.unavailable,
                ),
                _MetricTile(
                  label: 'Kanał',
                  value: net.channel?.toString() ?? 'niedostępny',
                  source: net.channel != null
                      ? DataSource.measured
                      : DataSource.unavailable,
                ),
                _MetricTile(
                  label: 'Transfer łącza',
                  value: net.linkSpeedMbps != null
                      ? '${net.linkSpeedMbps} Mb/s'
                      : 'nieznany',
                  source: net.linkSpeedMbps != null
                      ? DataSource.measured
                      : DataSource.unavailable,
                ),
                _MetricTile(
                  label: 'Ping do bramy',
                  value: net.pingMs != null
                      ? '${net.pingMs!.toStringAsFixed(0)} ms'
                      : (Platform.isIOS ? 'niedostępny' : 'brak odpowiedzi'),
                  source: net.pingMs != null
                      ? DataSource.measured
                      : (Platform.isIOS
                            ? DataSource.unavailable
                            : DataSource.noMeasurement),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Column(
                  children: [
                    _AddressRow(
                      label: 'Adres IP telefonu',
                      value: net.ipAddress == null
                          ? 'nieznany'
                          : '${net.ipAddress}${net.prefixLength != null ? '/${net.prefixLength}' : ''}',
                      source: net.ipAddress != null
                          ? DataSource.detected
                          : DataSource.noMeasurement,
                      labelFontSize: 15,
                      valueFontSize: 16,
                    ),
                    const Divider(height: 1, color: navyBorder),
                    _AddressRow(
                      label: 'Brama',
                      value: net.gateway ?? 'nieznana',
                      source: net.gateway != null
                          ? DataSource.detected
                          : DataSource.unavailable,
                      labelFontSize: 15,
                      valueFontSize: 16,
                    ),
                    const Divider(height: 1, color: navyBorder),
                    _AddressRow(
                      label: 'DNS',
                      values: net.dnsServers.isEmpty
                          ? const ['nieznany']
                          : net.dnsServers,
                      source: net.dnsServers.isNotEmpty
                          ? DataSource.detected
                          : DataSource.noMeasurement,
                      labelFontSize: 15,
                      valueFontSize: 16,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            _generationSecuritySection(net),
            if (net.error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF2A1A08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: orange),
                ),
                child: Text(
                  net.error!,
                  style: const TextStyle(color: orange, fontSize: 15),
                ),
              ),
            ],
          ],
          const SizedBox(height: 8),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: net == null
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ScoreDetailPage(score: _scoreFor(net)!),
                    ),
                  ),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Zobacz poszczególne wyniki oceny',
                      style: TextStyle(
                        color: cyan,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right, color: cyan),
                ],
              ),
            ),
          ),
          FilledButton(
            onPressed: onNewSurvey,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(58),
              backgroundColor: cyan,
              foregroundColor: const Color(0xFF04263B),
              textStyle: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text('Nowy pomiar'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: loading ? null : onRefresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Odczytaj sieć ponownie'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              textStyle: const TextStyle(fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _signalSection(CurrentNetwork net, NetworkScore? score) {
    final rssi = net.rssiDbm;
    final fraction = rssi == null
        ? 0.0
        : ((rssi + 90) / 60).clamp(0.0, 1.0).toDouble();
    final color = rssi == null
        ? muted
        : rssi >= -60
        ? green
        : rssi >= -75
        ? const Color(0xFFFACC15)
        : const Color(0xFFEF4444);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Siła sygnału',
                    style: TextStyle(color: muted, fontSize: 14),
                  ),
                  if (rssi != null)
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$rssi ',
                            style: TextStyle(
                              color: color,
                              fontSize: 44,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          TextSpan(
                            text: 'dBm',
                            style: TextStyle(
                              color: color,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    const Text(
                      'niedostępna',
                      style: TextStyle(
                        color: muted,
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  sourceChip(
                    rssi != null ? DataSource.measured : DataSource.unavailable,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    score?.total != null ? 'Ocena sieci' : 'Ocena wstępna',
                    style: const TextStyle(color: muted, fontSize: 14),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    score?.total != null
                        ? '${score!.total}/100 · ${score.totalLabel}'
                        : 'brak punktów pomiaru',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: score?.total != null ? 22 : 16,
                      fontWeight: FontWeight.w800,
                      color: score?.total != null ? green : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 11,
            backgroundColor: const Color(0xFF223A5E),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  Widget _generationSecuritySection(CurrentNetwork net) {
    final generationKnown = net.generation != null;
    final securityKnown = net.security != null;
    return Column(
      children: [
        if (generationKnown || securityKnown)
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  if (generationKnown)
                    _AddressRow(
                      label: 'Generacja WiFi',
                      value: net.generation!,
                      source: DataSource.measured,
                    ),
                  if (generationKnown && securityKnown)
                    const Divider(height: 1, color: navyBorder),
                  if (securityKnown)
                    _AddressRow(
                      label: 'Zabezpieczenia',
                      value: net.security!,
                      source: DataSource.detected,
                    ),
                ],
              ),
            ),
          ),
        if (generationKnown || securityKnown)
          if (!generationKnown || !securityKnown) const SizedBox(height: 10),
        if (!generationKnown || !securityKnown)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF2A2410),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF8A6D1F)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  !generationKnown && !securityKnown
                      ? 'Generacja WiFi i zabezpieczenia: nieznane na tym telefonie'
                      : !generationKnown
                      ? 'Generacja WiFi: nieznana na tym telefonie'
                      : 'Zabezpieczenia: nieznane na tym telefonie',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  Platform.isIOS
                      ? 'iOS nie udostępnia aplikacji tych danych bieżącej sieci. '
                            'Generację dopiszesz ręcznie z tabliczki routera.'
                      : 'Starszy Android nie udostępnia aplikacji tych danych. '
                            'Generacja pokaże się automatycznie na Androidzie 11+, '
                            'a zabezpieczenia na Androidzie 12+.',
                  style: const TextStyle(color: muted, fontSize: 14),
                ),
                const SizedBox(height: 4),
                sourceChip(DataSource.unavailable),
              ],
            ),
          ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.source,
  });

  final String label;
  final String value;
  final DataSource source;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(label, style: const TextStyle(color: muted, fontSize: 13)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 2),
            sourceChip(source),
          ],
        ),
      ),
    );
  }
}

class _AddressRow extends StatelessWidget {
  const _AddressRow({
    required this.label,
    this.value,
    this.values,
    required this.source,
    this.labelFontSize = 16,
    this.valueFontSize = 18,
  }) : assert(value != null || values != null);

  final String label;

  /// Pojedyncza wartość albo lista wartości, każda w osobnej linii
  /// (np. serwery DNS jeden pod drugim).
  final String? value;
  final List<String>? values;
  final DataSource source;
  final double labelFontSize;
  final double valueFontSize;

  @override
  Widget build(BuildContext context) {
    final lines = values ?? [value!];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: muted, fontSize: labelFontSize),
            ),
          ),
          const SizedBox(width: 16),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final line in lines)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      line,
                      softWrap: false,
                      maxLines: 1,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: valueFontSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                sourceChip(source),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ScoreDetailPage extends StatelessWidget {
  const ScoreDetailPage({super.key, required this.score});

  final NetworkScore score;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: navy,
        title: const Text('Szczegóły oceny sieci'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    score.total == null
                        ? 'Ocena wstępna · brak pełnego pomiaru'
                        : 'Ocena średnia: ${score.total}/100 · ${score.totalLabel}',
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    score.isIos
                        ? 'Skala 0-100. Na iPhonie składnik kanałów jest niedostępny '
                              'systemowo, więc jego 10% przechodzi na jakość połączenia (30%). '
                              'Brak danych z iOS nie obniża wyniku.'
                        : 'Skala 0-100. Pełna ocena powstanie po punktach zasięgu '
                              'i testach bramy/DNS. Składniki bez pomiaru nie są liczone '
                              'po cichu do innych.',
                    style: const TextStyle(color: muted),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          for (final c in score.components) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        Text(
                          c.score == null ? 'brak pomiaru' : '${c.score}/100',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: c.score == null ? orange : green,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'Waga: ${c.weightPercent}% · ${c.source.label}',
                      style: const TextStyle(color: cyan, fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                    Text(c.description),
                    if (c.detail != null) ...[
                      const SizedBox(height: 6),
                      Text(c.detail!, style: const TextStyle(color: muted)),
                    ],
                    if (c.recommendation != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Zalecenie: ${c.recommendation}',
                        style: const TextStyle(color: green),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class StageNote extends StatelessWidget {
  const StageNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1E42),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: navyBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: cyan, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: const TextStyle(color: muted)),
          ),
        ],
      ),
    );
  }
}

IconData deviceTypeIcon(DeviceType type) => switch (type) {
  DeviceType.router => Icons.router,
  DeviceType.camera => Icons.videocam_outlined,
  DeviceType.recorder => Icons.dvr_outlined,
  DeviceType.printer => Icons.print_outlined,
  DeviceType.tv => Icons.tv_outlined,
  DeviceType.nas => Icons.storage_outlined,
  DeviceType.computer => Icons.computer_outlined,
  DeviceType.phone => Icons.smartphone_outlined,
  DeviceType.iot => Icons.sensors_outlined,
  DeviceType.webPanel => Icons.language_outlined,
  DeviceType.unknown => Icons.device_unknown_outlined,
};

class DevicesPage extends StatefulWidget {
  const DevicesPage({
    super.key,
    required this.network,
    required this.scanResult,
    required this.onScanResult,
    required this.onRefreshNetwork,
  });

  final CurrentNetwork? network;
  final ScanResult? scanResult;
  final void Function(ScanResult) onScanResult;
  final Future<void> Function() onRefreshNetwork;

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  final _scanner = DeviceScanner();
  final _searchController = TextEditingController();
  bool _scanning = false;
  ScanProgress? _progress;
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String? _scanError;

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _progress = null;
      _scanError = null;
      _query = '';
      _searchController.clear();
    });
    try {
      // Świeży odczyt sieci przed skanem: zakładka mogła trzymać dane
      // sprzed przełączenia routera albo bez adresu IP telefonu.
      await widget.onRefreshNetwork();
      if (!mounted) return;
      final net = widget.network;
      final result = await _scanner.scan(
        phoneIp: net?.ipAddress,
        prefixLength: net?.prefixLength,
        gatewayIp: net?.gateway,
        networkFingerprint: scanNetworkKeyOf(net),
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );
      if (!mounted) return;
      widget.onScanResult(result);
    } catch (e) {
      if (mounted) {
        setState(() => _scanError = 'Skan nie powiódł się: $e');
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  /// Skan tylko z bieżącej sieci; wynik z poprzedniego routera chowamy.
  ScanResult? get _currentScan {
    final scan = widget.scanResult;
    if (scan == null) return null;
    if (scan.networkFingerprint != null &&
        scan.networkFingerprint != scanNetworkKeyOf(widget.network)) {
      return null;
    }
    return scan;
  }

  List<NetworkDevice> get _filtered {
    final devices = _currentScan?.devices ?? const <NetworkDevice>[];
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return devices;
    return devices.where((d) {
      return d.displayName.toLowerCase().contains(q) ||
          d.ip.contains(q) ||
          d.classification.type.label.toLowerCase().contains(q) ||
          (d.hostname?.toLowerCase().contains(q) ?? false) ||
          (d.manufacturer?.toLowerCase().contains(q) ?? false) ||
          (d.modelName?.toLowerCase().contains(q) ?? false) ||
          (d.friendlyName?.toLowerCase().contains(q) ?? false) ||
          (d.netbiosName?.toLowerCase().contains(q) ?? false) ||
          (d.customName?.toLowerCase().contains(q) ?? false) ||
          (d.macAddress?.toLowerCase().contains(q) ?? false) ||
          d.detectionBasis.any((b) => b.toLowerCase().contains(q)) ||
          d.services.any((b) => b.toLowerCase().contains(q)) ||
          d.openPorts.any((port) => '$port'.contains(q));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final result = _currentScan;
    final devices = _filtered;
    return RefreshIndicator(
      onRefresh: _scan,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(14),
        children: [
          const HelpHeader(
            title: 'Urządzenia w sieci',
            helpTitle: 'Jak działa skan urządzeń',
            helpText:
                'Skan widzi urządzenia z podsieci telefonu. Sprawdza ping, '
                'tabelę ARP, NetBIOS, SSDP/UPnP, mDNS, WS-Discovery, UDP, '
                'LLMNR i porty TCP, z drugą wolniejszą próbą. Komputer bez '
                'otwartych portów też powinien pokazać się jako obecny.\n\n'
                'Ograniczenia: uśpione urządzenia, firewall, izolacja '
                'klientów, sieć gościnna albo inna podsieć/VLAN mogą ukryć '
                'urządzenie. Brak na liście nie dowodzi, że go nie ma. '
                'Bez logowania do urządzeń, nic nie wychodzi do chmury.',
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _scanning ? null : _scan,
            icon: _scanning
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.radar),
            label: Text(
              _scanning ? 'Skanuję urządzenia…' : 'Skanuj urządzenia',
            ),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(58),
              backgroundColor: cyan,
              foregroundColor: const Color(0xFF04263B),
              textStyle: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          if (_scanning) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: _progress == null || _progress!.total == 0
                  ? null
                  : _progress!.checked / _progress!.total,
              minHeight: 10,
              backgroundColor: const Color(0xFF223A5E),
              valueColor: const AlwaysStoppedAnimation<Color>(green),
            ),
            const SizedBox(height: 8),
            Text(
              _progress == null
                  ? 'Sprawdzam adresy w podsieci, usługi SSDP i mDNS…'
                  : '${_progress!.stage}: '
                        'sprawdzone adresy ${_progress!.checked}/${_progress!.total} '
                        '· znalezione urządzenia: ${_progress!.found}',
              style: const TextStyle(color: muted, fontSize: 15),
            ),
          ],
          if (_scanError != null && !_scanning) ...[
            const SizedBox(height: 12),
            StageNote(_scanError!),
          ],
          if (result != null && !_scanning) ...[
            const SizedBox(height: 12),
            Text(
              '${result.diagnostics.summary} ${result.subnetDescription}',
              style: const TextStyle(color: muted, fontSize: 14),
            ),
            const SizedBox(height: 6),
            // Diagnostyka zwijana: szczegóły i kopiowanie dopiero po
            // dotknięciu, żeby ekran trzymał wynik i listę urządzeń.
            Card(
              margin: EdgeInsets.zero,
              child: ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                title: const Text(
                  'Diagnostyka skanu',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Dotknij, aby rozwinąć i skopiować',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(
                      result.diagnostics.copyText,
                      style: const TextStyle(
                        color: muted,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: result.diagnostics.copyText),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Skopiowano diagnostykę skanu.'),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy_outlined),
                      label: const Text('Kopiuj diagnostykę skanu'),
                    ),
                  ),
                ],
              ),
            ),
            if (result.devices.length <= 2)
              const StageNote(
                'Znaleziono tylko bramę i telefon. Sprawdź sieć gościnną, '
                'izolację klientów i VLAN. Szczegóły pod ? u góry.',
              ),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _searchController,
            onChanged: (value) => setState(() => _query = value),
            decoration: InputDecoration(
              hintText: 'Szukaj: nazwa, adres IP, typ, np. kamera',
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (result == null && !_scanning)
            const StageNote(
              'Jeszcze nie skanowano. Podłącz telefon do WiFi klienta '
              'i dotknij „Skanuj urządzenia”.',
            )
          else if (devices.isEmpty && !_scanning)
            const StageNote('Nic nie znaleziono dla tego zapytania.')
          else
            for (final device in devices) ...[
              _DeviceTile(
                device: device,
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => DeviceDetailPage(
                        device: device,
                        dnsServers: widget.network?.dnsServers ?? const [],
                      ),
                    ),
                  );
                  if (mounted) setState(() {});
                },
              ),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({required this.device, required this.onTap});

  final NetworkDevice device;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final classification = device.classification;
    final services = device.serviceLabels;
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(17),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFF0A1E4D),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: navyBorder),
                ),
                child: Icon(
                  deviceTypeIcon(classification.type),
                  color: cyan,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.displayName,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${device.ip} · ${classification.type.label}',
                      style: const TextStyle(color: muted, fontSize: 15),
                    ),
                    if (device.manufacturer != null || device.modelName != null)
                      Text(
                        [
                          device.manufacturer,
                          device.modelName,
                        ].whereType<String>().join(' '),
                        style: const TextStyle(color: muted, fontSize: 14),
                      ),
                    if (services.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final service in services.take(6))
                            Chip(
                              label: Text(
                                service,
                                style: const TextStyle(fontSize: 12),
                              ),
                              visualDensity: VisualDensity.compact,
                              backgroundColor: const Color(0xFF0A1E42),
                              side: const BorderSide(color: navyBorder),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          device.responds
                              ? Icons.check_circle
                              : Icons.help_outline,
                          color: device.responds ? green : orange,
                          size: 16,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          device.responds ? 'odpowiada' : 'nie odpowiada',
                          style: TextStyle(
                            color: device.responds ? green : orange,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        sourceChip(DataSource.detected),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      device.detectionLabel,
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

class DeviceDetailPage extends StatefulWidget {
  const DeviceDetailPage({
    super.key,
    required this.device,
    required this.dnsServers,
  });

  final NetworkDevice device;
  final List<String> dnsServers;

  @override
  State<DeviceDetailPage> createState() => _DeviceDetailPageState();
}

class _DeviceDetailPageState extends State<DeviceDetailPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _noteController;
  double? _pingMs;
  bool _pinging = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.device.customName ?? '',
    );
    _noteController = TextEditingController(text: widget.device.note ?? '');
    _pingMs = widget.device.tcpPingMs;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final device = widget.device;
    device.customName = _nameController.text.trim().isEmpty
        ? null
        : _nameController.text.trim();
    device.note = _noteController.text.trim().isEmpty
        ? null
        : _noteController.text.trim();
    await LocalStore.set(
      'device:${device.storageKey}',
      '{"name":${_jsonString(device.customName)},"note":${_jsonString(device.note)}}',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Zapisano na telefonie.')));
    setState(() {});
  }

  String _jsonString(String? value) => value == null
      ? 'null'
      : '"${value.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll('\n', '\\n')}"';

  Future<void> _measurePing() async {
    setState(() => _pinging = true);
    final ms = await tcpPing(widget.device);
    if (!mounted) return;
    setState(() {
      _pinging = false;
      _pingMs = ms ?? _pingMs;
    });
  }

  @override
  Widget build(BuildContext context) {
    final device = widget.device;
    final classification = device.classification;
    return Scaffold(
      appBar: AppBar(backgroundColor: navy, title: const Text('Urządzenie')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              Icon(deviceTypeIcon(classification.type), color: cyan, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.displayName,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${classification.type.label} · '
                      '${device.responds ? 'odpowiada' : 'nie odpowiada'}',
                      style: const TextStyle(color: muted, fontSize: 15),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
                children: [
                  DataRow(
                    label: 'Adres IP',
                    value: device.ip,
                    source: DataSource.detected,
                  ),
                  const Divider(height: 1, color: navyBorder),
                  DataRow(
                    label: 'Nazwa w sieci (hostname)',
                    value: device.hostname ?? device.friendlyName ?? 'nieznana',
                    source:
                        device.hostname != null || device.friendlyName != null
                        ? DataSource.detected
                        : DataSource.noMeasurement,
                  ),
                  const Divider(height: 1, color: navyBorder),
                  DataRow(
                    label: 'Typ urządzenia',
                    value: classification.type.label,
                    source: DataSource.inferred,
                    detail: classification.basis,
                  ),
                  if (device.manufacturer != null ||
                      device.modelName != null) ...[
                    const Divider(height: 1, color: navyBorder),
                    DataRow(
                      label: 'Producent / model',
                      value: [
                        device.manufacturer,
                        device.modelName,
                      ].whereType<String>().join(' '),
                      source: DataSource.detected,
                      detail: 'z opisu UPnP urządzenia, bez logowania',
                    ),
                  ],
                  const Divider(height: 1, color: navyBorder),
                  DataRow(
                    label: 'Usługi i porty',
                    value: device.serviceLabels.isEmpty
                        ? 'nie wykryto'
                        : device.serviceLabels.join(', '),
                    source: device.serviceLabels.isEmpty
                        ? DataSource.noMeasurement
                        : DataSource.detected,
                  ),
                  const Divider(height: 1, color: navyBorder),
                  DataRow(
                    label: 'Wykrycie w sieci',
                    value: device.detectionLabel,
                    source: DataSource.detected,
                    detail: device.classification.type == DeviceType.unknown
                        ? 'obecne w sieci, typ nieznany (brak otwartych usług)'
                        : null,
                  ),
                  const Divider(height: 1, color: navyBorder),
                  DataRow(
                    label: 'Ping z telefonu',
                    value: device.icmpPingMs != null
                        ? '${device.icmpPingMs!.toStringAsFixed(0)} ms'
                        : _pingMs == null
                        ? 'brak pomiaru'
                        : '${_pingMs!.toStringAsFixed(0)} ms',
                    source: device.icmpPingMs != null || _pingMs != null
                        ? DataSource.measured
                        : DataSource.noMeasurement,
                    detail: device.icmpPingMs != null
                        ? 'metoda: ping ICMP'
                        : 'metoda: czas nawiązania połączenia TCP',
                  ),
                  const Divider(height: 1, color: navyBorder),
                  DataRow(
                    label: 'DNS urządzenia',
                    value: widget.dnsServers.isEmpty
                        ? 'nieznany'
                        : widget.dnsServers.join(', '),
                    source: DataSource.inferred,
                    detail:
                        'wnioskowane z DHCP telefonu; telefon bezpośrednio '
                        'nie widzi DNS innych urządzeń',
                  ),
                  const Divider(height: 1, color: navyBorder),
                  DataRow(
                    label: 'Adres MAC',
                    value: device.macAddress ?? 'ukryty przez system',
                    source: device.macAddress != null
                        ? DataSource.detected
                        : DataSource.unavailable,
                    detail: device.macAddress != null
                        ? 'z tabeli ARP telefonu po skanie'
                        : 'Android/iOS zwykle nie udostępniają MAC innych '
                              'urządzeń aplikacji',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pinging ? null : _measurePing,
            icon: const Icon(Icons.speed_outlined),
            label: Text(_pinging ? 'Mierzę…' : 'Zmierz ping (TCP)'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Nazwa własna montera',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              hintText: 'np. Kamera wejście, Drukarka biuro',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Notatka',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _noteController,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              hintText: 'np. zasilanie PoE z switcha w szafie, port 3',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Nazwa i notatka zapisują się tylko na tym telefonie '
            '(wpisane ręcznie). Zdjęcie i pinezka na planie wejdą w etapie 3.',
            style: TextStyle(color: muted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Zapisz nazwę i notatkę'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: cyan,
              foregroundColor: const Color(0xFF04263B),
              textStyle: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class HardwarePage extends StatefulWidget {
  const HardwarePage({
    super.key,
    required this.network,
    required this.scanResult,
    this.onOpenSettings,
  });

  final CurrentNetwork? network;
  final ScanResult? scanResult;

  /// Baza sprzętu (eksport/import, wspólna baza) jest w Ustawieniach;
  /// na ekranie Sprzęt zostaje tylko krótki skrót.
  final VoidCallback? onOpenSettings;

  @override
  State<HardwarePage> createState() => _HardwarePageState();
}

class _HardwarePageState extends State<HardwarePage> {
  GatewayInfo? _gatewayInfo;
  PanelInfo? get _panelInfo => _gatewayInfo?.panel;
  bool _checking = false;
  bool _checked = false;
  String? _checkedGateway;
  HardwareSpec? _manualSpec;
  String _manualQuery = '';
  final _manualSearchCtrl = TextEditingController();
  bool _searchSubmitted = false;
  final _manualManufacturerCtrl = TextEditingController();
  final _manualModelCtrl = TextEditingController();
  String _manualManufacturer = '';
  String _manualModelText = '';
  RouterLoginResult? _loginResult;
  String? _loginError;
  bool _loggingIn = false;

  /// Odcisk sieci, dla której trzymamy bieżący stan rozpoznania.
  /// Zmiana odcisku (inny router) kasuje cały stan i ładuje zapis
  /// przypisany do nowej sieci — nigdy model z poprzedniego routera.
  String? _identityFingerprint;
  String? _gatewayMac;
  String? _savedSource;
  RouterNetworkIdentity? _savedIdentity;

  /// Po rozpoczęciu logowania zapisany model nie wraca jako „wynik”:
  /// przy błędzie logowania albo nieznanym modelu pokazujemy to wprost.
  bool _hideSavedRouter = false;
  int _panelGeneration = 0;
  int _loginGeneration = 0;
  int _loadGeneration = 0;
  OnlineSpec? _onlineSpec;
  bool _onlineBusy = false;
  String? _onlineForKey;
  String? _onlineStatus;
  String? _onlineDiagnostic;
  bool _ocrBusy = false;
  String? _dbMessage;
  String? _nameplateSource;

  /// Surowy odczyt do diagnostyki: próby logowania i tekst OCR tabliczki.
  /// Bez hasła; monter może skopiować i podesłać, gdy rozpoznanie padnie.
  String? _loginDiagnostic;
  String? _ocrDiagnostic;

  /// Tożsamość bieżącej sieci z MAC bramy, gdy znany (skan/ARP).
  RouterNetworkIdentity get _identity =>
      routerIdentityOf(widget.network)
          .withGatewayMac(_gatewayMac ?? _gatewayDevice?.macAddress);

  NetworkDevice? get _gatewayDevice {
    final scan = widget.scanResult;
    // Skan z innej sieci (poprzedni router) nie zasila rozpoznania.
    if (scan == null) return null;
    if (scan.networkFingerprint != null &&
        scan.networkFingerprint != scanNetworkKeyOf(widget.network)) {
      return null;
    }
    for (final d in scan.devices) {
      if (d.isGateway) return d;
    }
    return null;
  }

  @override
  void dispose() {
    _manualManufacturerCtrl.dispose();
    _manualModelCtrl.dispose();
    _manualSearchCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _identityFingerprint = routerIdentityOf(widget.network).fingerprint;
    _loadSavedRouter();
    // Baza sprzętu: najpierw ostatnia pobrana z cache, potem sprawdzenie
    // aktualizacji z internetu co najwyżej raz na dobę. Bez internetu
    // aplikacja działa dalej na bazie z cache albo wbudowanej.
    loadUserHardwareDb()
        .then((_) {
          if (mounted) setState(() {});
          return loadCachedHardwareDb();
        })
        .then((_) {
          if (mounted) setState(() {});
          return maybeUpdateHardwareDb();
        })
        .then((result) {
          if (!mounted || result == null) return;
          setState(() => _dbMessage = result.message);
        });
    // Rozpoznanie bramy od razu po wejściu na ekran, bez dodatkowego
    // dotknięcia: panel WWW (z przekierowaniami) + baner SSH.
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkPanel());
  }

  @override
  void didUpdateWidget(HardwarePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final identity = routerIdentityOf(widget.network);
    if (identity.fingerprint != _identityFingerprint) {
      // Inna sieć/router niż poprzednio (np. wieczorny test na innym
      // routerze o tym samym adresie bramy): kasujemy rozpoznanie,
      // wynik logowania i zapis ręczny z poprzedniej sieci, ładujemy
      // zapis przypisany do nowej sieci i rozpoznajemy od nowa.
      _identityFingerprint = identity.fingerprint;
      _panelGeneration++;
      _loginGeneration++;
      setState(() {
        _gatewayInfo = null;
        _checking = false;
        _checked = false;
        _checkedGateway = null;
        _gatewayMac = null;
        _manualSpec = null;
        _manualManufacturer = '';
        _manualModelText = '';
        _manualManufacturerCtrl.text = '';
        _manualModelCtrl.text = '';
        _loginResult = null;
        _loginError = null;
        _loggingIn = false;
        _hideSavedRouter = false;
        _savedSource = null;
        _savedIdentity = null;
        _nameplateSource = null;
        _loginDiagnostic = null;
        _ocrDiagnostic = null;
        _onlineSpec = null;
        _onlineForKey = null;
        _onlineDiagnostic = null;
      });
      _loadSavedRouter();
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkPanel());
      return;
    }
    // Ekran Sprzęt powstaje razem z aplikacją (IndexedStack), zwykle zanim
    // odczyt sieci poda adres bramy. Gdy brama się pojawi, rozpoznaj panel
    // automatycznie, także bez skanu urządzeń.
    final gateway = widget.network?.gateway;
    if (gateway != null && gateway != _checkedGateway && !_checking) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkPanel());
    }
    // MAC bramy ze skanu bieżącej sieci: jeśli przeczy zapisanemu
    // rozpoznaniu, zapis dotyczył innego routera o tym samym SSID/bramie.
    final scanMac = normalizeMacAddress(_gatewayDevice?.macAddress);
    if (scanMac != null && scanMac != _gatewayMac) {
      _gatewayMac = scanMac;
      _dropSavedIfConflicts();
    }
  }

  /// Ładuje zapisane rozpoznanie wyłącznie dla bieżącej sieci.
  /// Stary globalny zapis (hardware:manual*) sprzed tej poprawki nie był
  /// wiązany z siecią, więc go ignorujemy i kasujemy — to on pokazywał
  /// router z porannych testów na wieczornym routerze.
  Future<void> _loadSavedRouter() async {
    final identity = _identity;
    final generation = ++_loadGeneration;
    await LocalStore.set('hardware:manualModel', '');
    await LocalStore.set('hardware:manualManufacturer', '');
    await LocalStore.set('hardware:manualModelText', '');
    await LocalStore.set('hardware:modelSource', '');
    if (!identity.hasIdentity) return;
    for (final key in identity.storageKeys) {
      final raw = await LocalStore.get(key);
      if (!mounted || generation != _loadGeneration) return;
      if (raw == null || raw.isEmpty) continue;
      try {
        final record = jsonDecode(raw) as Map<String, dynamic>;
        final savedIdentity = RouterNetworkIdentity.fromJson(
          (record['identity'] as Map?) ?? const {},
        );
        if (identity.conflictsWith(savedIdentity)) continue;
        setState(() {
          _manualSpec = exactHardwareMatch(
            record['manualModel'] as String? ?? '',
          );
          _manualManufacturer = record['manufacturer'] as String? ?? '';
          _manualModelText = record['model'] as String? ?? '';
          _manualManufacturerCtrl.text = _manualManufacturer;
          _manualModelCtrl.text = _manualModelText;
          _savedSource = record['source'] as String?;
          _savedIdentity = savedIdentity;
        });
        return;
      } catch (_) {
        continue;
      }
    }
  }

  /// Zapisuje rozpoznanie pod tożsamością bieżącej sieci (bez hasła).
  Future<void> _saveRouterRecord({required String source}) async {
    final identity = _identity;
    final key = identity.primaryStorageKey;
    if (key == null) return;
    _savedSource = source;
    _savedIdentity = identity;
    await LocalStore.set(
      key,
      jsonEncode({
        'manufacturer': _manualManufacturer,
        'model': _manualModelText,
        'manualModel': _manualSpec?.displayName ?? '',
        'source': source,
        'identity': identity.toJson(),
      }),
    );
  }

  /// Zapisane rozpoznanie o tożsamości sprzecznej z bieżącą (np. inny
  /// MAC bramy przy tym samym SSID i adresie) znika z ekranu.
  void _dropSavedIfConflicts() {
    final saved = _savedIdentity;
    if (saved == null || !_identity.conflictsWith(saved)) return;
    setState(() {
      _manualSpec = null;
      _manualManufacturer = '';
      _manualModelText = '';
      _manualManufacturerCtrl.text = '';
      _manualModelCtrl.text = '';
      _savedSource = null;
      _savedIdentity = null;
      _onlineSpec = null;
      _onlineForKey = null;
      _onlineDiagnostic = null;
    });
  }

  Future<void> _saveManualText() async {
    setState(() {
      _manualManufacturer = _manualManufacturerCtrl.text.trim();
      _manualModelText = _manualModelCtrl.text.trim();
      // Model spoza bazy też ma się pokazać na karcie sprzętu:
      // poprzedni wybór z bazy nie może go przykrywać.
      // Tylko dokładny model z bazy; podobny model nie zastępuje wpisanego.
      _manualSpec = exactHardwareMatch(
        '$_manualManufacturer $_manualModelText',
      );
      _hideSavedRouter = false;
      _loginError = null;
      _onlineSpec = null;
      _onlineForKey = null;
      _onlineDiagnostic = null;
    });
    await _saveRouterRecord(source: 'wpisane ręcznie przez montera');
  }

  Future<void> _checkPanel() async {
    final gateway = widget.network?.gateway;
    if (gateway == null) return;
    final identity = routerIdentityOf(widget.network);
    if (_checking && _checkedGateway == gateway) return;
    final generation = ++_panelGeneration;
    _checkedGateway = gateway;
    setState(() => _checking = true);
    final results = await Future.wait<Object?>([
      fetchGatewayInfo(gateway),
      LocalStore.readArpTable(),
    ]);
    if (!mounted) return;
    // Sieć zmieniła się w trakcie sprawdzania: wynik dotyczy poprzedniego
    // routera, odrzucamy go i sprawdzamy bieżący.
    if (generation != _panelGeneration ||
        identity.fingerprint != routerIdentityOf(widget.network).fingerprint) {
      if (generation == _panelGeneration) {
        setState(() => _checking = false);
        WidgetsBinding.instance.addPostFrameCallback((_) => _checkPanel());
      }
      return;
    }
    final arpMac = gatewayMacFromArp(
      results[1] as List<Map<dynamic, dynamic>>,
      gateway,
    );
    setState(() {
      _gatewayInfo = results[0] as GatewayInfo;
      _checking = false;
      _checked = true;
      if (arpMac != null) _gatewayMac = arpMac;
    });
    // Poznany MAC bramy waliduje zapis: inny MAC = inny router.
    if (arpMac != null) _dropSavedIfConflicts();
  }

  Future<void> _loginDialog() async {
    // Kontrolery należą do dialogu (StatefulWidget) i są zwalniane
    // w jego dispose(), nie w trakcie animacji zamykania.
    final credentials =
        await showDialog<({String gateway, String username, String password})>(
          context: context,
          builder: (_) =>
              _RouterLoginDialog(initialGateway: widget.network?.gateway ?? ''),
        );
    if (credentials == null || !mounted) return;
    final gateway = credentials.gateway;
    final username = credentials.username;
    final password = credentials.password;
    final identity = _identity;
    final generation = ++_loginGeneration;
    // Zawsze czytaj bieżący router od nowa: poprzedni wynik logowania
    // i zapisany model znikają z ekranu na czas logowania i nie wracają
    // jako wynik, gdy logowanie się nie powiedzie albo model będzie
    // nieznany.
    setState(() {
      _loggingIn = true;
      _loginResult = null;
      _loginError = null;
      _loginDiagnostic = null;
      _hideSavedRouter = true;
      _onlineSpec = null;
      _onlineForKey = null;
      _onlineDiagnostic = null;
    });
    final result = await loginToRouter(
      gateway: gateway,
      username: username,
      password: password,
    );
    if (!mounted) return;
    // Sieć zmieniła się w trakcie logowania albo wpisany adres nie jest
    // bramą bieżącej sieci: wynik nie opisuje bieżącego routera.
    final stale =
        generation != _loginGeneration ||
        identity.fingerprint != routerIdentityOf(widget.network).fingerprint;
    final otherGateway =
        widget.network?.gateway != null && gateway != widget.network!.gateway;
    if (stale || otherGateway) {
      setState(() {
        _loggingIn = false;
        _loginError = otherGateway
            ? 'Zalogowano pod adres $gateway, który nie jest bramą '
                  'bieżącej sieci (${widget.network!.gateway}), więc '
                  'wyniku nie pokazuję jako bieżącego routera.'
            : 'Sieć zmieniła się w trakcie logowania. '
                  'Zaloguj się ponownie do bieżącego routera.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_loginError!),
          duration: const Duration(seconds: 6),
        ),
      );
      return;
    }
    _loginDiagnostic = result.diagnostic;
    if (result.ok) {
      setState(() {
        _loggingIn = false;
        _loginResult = result;
        _loginError = result.model == null
            ? 'Zalogowano do bieżącego routera, ale model sprzętu '
                  'pozostał nieznany. Nie pokazuję modelu z wcześniejszego '
                  'rozpoznania.'
            : null;
        // Wynik z bieżącego routera nadpisuje zapis dla tej sieci,
        // także pustym modelem, żeby stary model nie wrócił po restarcie.
        _manualManufacturer = result.manufacturer ?? '';
        _manualModelText = result.model ?? '';
        _manualManufacturerCtrl.text = _manualManufacturer;
        _manualModelCtrl.text = _manualModelText;
        _manualSpec =
            exactHardwareMatch(
              '${result.manufacturer ?? ''} ${result.model ?? ''}',
            ) ??
            (result.model == null
                ? matchHardware(result.boardName ?? '')
                : null);
      });
      await _saveRouterRecord(
        source: 'odczytane po zalogowaniu do routera, tylko odczyt',
      );
    } else {
      setState(() {
        _loggingIn = false;
        _loginResult = null;
        _loginError =
            result.error ?? 'Nie udało się odczytać sprzętu z routera.';
      });
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.ok
              ? (result.model == null
                    ? 'Zalogowano, ale model routera pozostał nieznany.'
                    : 'Odczytano sprzęt: '
                              '${result.manufacturer ?? ''} ${result.model ?? ''}'
                          .trim())
              : _loginError!,
        ),
        duration: const Duration(seconds: 6),
      ),
    );
  }

  Future<void> _nameplatePhoto(ImageSource source) async {
    if (_ocrBusy) return;
    setState(() => _ocrBusy = true);
    String? error;
    String ocrText = '';
    String? photoPath;
    try {
      // Skalowanie już przy wyborze: pełne zdjęcie z galerii/aparatu
      // na słabym telefonie (Huawei DRA-L21, Android 8.1) potrafiło
      // zabić aplikację przy kopiowaniu/OCR (OOM, reset aktywności).
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );
      if (picked == null) {
        if (mounted) setState(() => _ocrBusy = false);
        return;
      }
      photoPath = picked.path;
      // OCR na telefonie (ML Kit), zdjęcie nie jest wysyłane do chmury.
      final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      try {
        final result = await recognizer.processImage(
          InputImage.fromFilePath(picked.path),
        );
        ocrText = result.text.trim();
      } finally {
        await recognizer.close();
      }
    } catch (e) {
      error =
          'Nie udało się użyć aparatu/galerii albo odczytać zdjęcia. '
          'Sprawdź zgodę na aparat i zdjęcia w ustawieniach telefonu. '
          'Aplikacja działa dalej bez zdjęcia tabliczki.';
    }
    if (!mounted) return;
    setState(() => _ocrBusy = false);
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), duration: const Duration(seconds: 6)),
      );
      return;
    }
    if (photoPath != null) {
      await LocalStore.set('hardware:nameplatePhoto', photoPath);
    }
    final candidates = ocrCandidates(ocrText);
    final extracted = extractModelFromText(ocrText);
    if (!mounted) return;
    setState(() => _ocrDiagnostic = ocrText.isEmpty ? null : ocrText);
    final chosen = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tabliczka znamionowa',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Tekst odczytany ze zdjęcia (OCR na telefonie):',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: navyCard,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: navyBorder),
                  ),
                  child: Text(
                    ocrText.isEmpty ? 'Nie odczytano tekstu.' : ocrText,
                    style: const TextStyle(fontSize: 14, height: 1.35),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: ocrText.isEmpty
                      ? null
                      : () async {
                          final messenger = ScaffoldMessenger.of(context);
                          await Clipboard.setData(ClipboardData(text: ocrText));
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('Skopiowano tekst z tabliczki.'),
                            ),
                          );
                        },
                  icon: const Icon(Icons.copy_outlined),
                  label: const Text('Kopiuj odczytany tekst'),
                ),
                const SizedBox(height: 14),
                if (candidates.isEmpty && extracted == null)
                  const Text(
                    'Nie dopasowano modelu do bazy sprzętu. Zrób zdjęcie '
                    'jeszcze raz: tabliczka ostra, bez odblasków, napis '
                    'z modelem wypełnia większość kadru. Tekst ze zdjęcia '
                    'jest zapisany w sekcji „Diagnostyka rozpoznania” na '
                    'ekranie Sprzęt — skopiuj go i podeślij Mario, albo '
                    'wpisz model ręcznie i dotknij Szukaj.',
                    style: TextStyle(fontSize: 15, height: 1.35),
                  )
                else ...[
                  if (extracted != null) ...[
                    const Text(
                      'Model odczytany z tabliczki (może być spoza bazy):',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.router_outlined, color: cyan),
                      title: Text(extracted.displayName),
                      subtitle: Text(
                        '${extracted.basis}. Po zatwierdzeniu pokaże się '
                        'jako model routera z przyciskiem pobrania '
                        'specyfikacji online.',
                      ),
                      trailing: const Icon(Icons.check_circle_outline),
                      onTap: () => Navigator.pop(context, extracted),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const Text(
                    'Dopasowane modele — dotknij, aby zatwierdzić:',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  for (final c in candidates)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.router_outlined, color: cyan),
                      title: Text(c.spec.displayName),
                      subtitle: Text('pewność ${c.confidence}: ${c.basis}'),
                      trailing: const Icon(Icons.check_circle_outline),
                      onTap: () => Navigator.pop(context, c.spec),
                    ),
                ],
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Anuluj / poprawię ręcznie'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    if (chosen is ExtractedModel) {
      // Model spoza bazy offline: zapisujemy odczytany producent/model,
      // ekran pokaże go jako model z przyciskiem specyfikacji online.
      setState(() {
        _manualSpec = exactHardwareMatch(chosen.displayName);
        _manualManufacturer = chosen.manufacturer ?? '';
        _manualModelText = chosen.model;
        _manualManufacturerCtrl.text = _manualManufacturer;
        _manualModelCtrl.text = _manualModelText;
        _hideSavedRouter = false;
        _loginError = null;
        _onlineSpec = null;
        _onlineForKey = null;
        _onlineDiagnostic = null;
        _nameplateSource =
            'rozpoznane ze zdjęcia tabliczki, zatwierdzone przez montera';
      });
      await _saveRouterRecord(
        source: 'rozpoznane ze zdjęcia tabliczki, zatwierdzone przez montera',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Zatwierdzono model: ${chosen.displayName}')),
      );
      return;
    }
    final spec = chosen as HardwareSpec;
    await _chooseManual(
      spec,
      source: 'rozpoznane ze zdjęcia tabliczki, zatwierdzone przez montera',
    );
    if (!mounted) return;
    setState(
      () => _nameplateSource =
          'rozpoznane ze zdjęcia tabliczki, zatwierdzone przez montera',
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Zatwierdzono model: ${chosen.displayName}')),
    );
  }

  Future<void> _chooseManual(
    HardwareSpec? spec, {
    String source = 'wybrane ręcznie przez montera',
  }) async {
    setState(() {
      _manualSpec = spec;
      _hideSavedRouter = false;
      _loginError = null;
      _onlineSpec = null;
      _onlineForKey = null;
      _onlineDiagnostic = null;
    });
    await _saveRouterRecord(source: source);
  }

  Widget _modelTile(HardwareSpec candidate, {bool exact = false}) {
    final selected = _manualSpec?.displayName == candidate.displayName;
    return ListTile(
      dense: true,
      leading: Icon(
        selected ? Icons.check_circle : Icons.router_outlined,
        color: selected ? green : muted,
      ),
      title: Text(
        exact
            ? 'Dokładny model: ${candidate.displayName}'
            : candidate.displayName,
      ),
      subtitle: Text(
        '${candidate.wifiGeneration} · ${candidate.bandsAndSpeeds}',
      ),
      onTap: () => _chooseManual(candidate),
    );
  }

  /// Wpisany model spoza bazy: wynik ręczny z online producenta i zapisem.
  /// Podobne modele z bazy są osobną listą do wyboru i nie zastępują go.
  Widget _manualModelCard(String query, {required bool hasSimilar}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Wpisany model: „$query”',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasSimilar
                  ? 'Dokładnie tego modelu nie ma w bazie sprzętu '
                        '(${activeHardwareDb.length} modeli). Podobne modele '
                        'poniżej są tylko do wyboru — nie zastępują wpisanego.'
                  : 'Modelu „$query” nie ma w bazie sprzętu '
                        '(${activeHardwareDb.length} modeli).',
              style: const TextStyle(color: muted, height: 1.35),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _onlineBusy
                  ? null
                  : () async {
                      await _saveSearchedModel(query);
                      if (!mounted) return;
                      await _fetchOnline(_manualManufacturer, _manualModelText);
                    },
              icon: const Icon(Icons.cloud_download_outlined),
              label: const Text('Pobierz specyfikację online'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: cyan,
                foregroundColor: const Color(0xFF04263B),
              ),
            ),
            if (_onlineStatus != null) ...[
              const SizedBox(height: 8),
              Text(
                _onlineBusy
                    ? 'Pobieram specyfikację… $_onlineStatus'
                    : _onlineStatus!,
                style: const TextStyle(fontSize: 15, height: 1.35),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _saveSearchedModel(query),
              icon: const Icon(Icons.save_outlined),
              label: const Text('Zapisz ten model ręcznie bez specyfikacji'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Przycisk „Szukaj” przy ręcznym wpisywaniu modelu: uaktywnia
  /// szukanie w bazie (działa też na żywo podczas pisania) i chowa
  /// klawiaturę, żeby wyniki było widać.
  void _submitModelSearch() {
    setState(() {
      _manualQuery = _manualSearchCtrl.text.trim();
      _searchSubmitted = true;
    });
    FocusScope.of(context).unfocus();
  }

  /// Zapisuje wpisany model spoza bazy jako model routera, bez
  /// specyfikacji. Model pokazuje się na karcie sprzętu i zostaje
  /// zapisany dla bieżącej sieci.
  Future<void> _saveSearchedModel(String query) async {
    final manufacturer = _manualManufacturerCtrl.text.trim().isNotEmpty
        ? _manualManufacturerCtrl.text.trim()
        : (matchManufacturer(query) ?? '');
    var model = _manualModelCtrl.text.trim();
    if (model.isEmpty) {
      model = query;
      if (manufacturer.isNotEmpty &&
          model.toLowerCase().startsWith(manufacturer.toLowerCase())) {
        model = model.substring(manufacturer.length).trim();
      }
    }
    setState(() {
      _manualManufacturer = manufacturer;
      _manualModelText = model;
      _manualManufacturerCtrl.text = manufacturer;
      _manualModelCtrl.text = model;
      _manualSpec = exactHardwareMatch('$manufacturer $model');
      _hideSavedRouter = false;
      _loginError = null;
      _onlineSpec = null;
      _onlineForKey = null;
      _onlineDiagnostic = null;
    });
    await _saveRouterRecord(
      source: 'wpisane ręcznie przez montera, model spoza bazy sprzętu',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Zapisano model: ${[manufacturer, model].where((e) => e.isNotEmpty).join(' ')}',
        ),
      ),
    );
  }

  Future<void> _loadOnlineCache(String manufacturer, String model) async {
    final key = onlineSpecCacheKey(manufacturer, model);
    if (_onlineForKey == key) return;
    _onlineForKey = key;
    final raw = await LocalStore.get(key);
    if (!mounted || _onlineForKey != key || raw == null || raw.isEmpty) {
      return;
    }
    try {
      final cached = OnlineSpec.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      final spec = validatedOnlineSpec(cached);
      if (spec == null) {
        // Stary, błędnie pobrany cache (np. śmietnik z ogólnej strony
        // producenta) unieważniamy, żeby nie wracał na ekran.
        await LocalStore.set(key, '');
        return;
      }
      if (spec.fields.length != cached.fields.length) {
        await LocalStore.set(key, jsonEncode(spec.toJson()));
      }
      if (mounted) {
        setState(() {
          _onlineSpec = spec;
          if (spec.searchDiagnostic.isNotEmpty) {
            _onlineDiagnostic = spec.searchDiagnostic;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _fetchOnline(String manufacturer, String model) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pobrać specyfikację online?'),
        content: Text(
          'Nazwa modelu „$manufacturer $model” zostanie wysłana do '
          'wyszukiwarki, a potem pobrana zostanie strona i PDF '
          '(datasheet/instrukcja) producenta. '
          'Potrzebny jest internet. Dane klienta ani hasła nie są wysyłane. '
          'Pobrana specyfikacja zapisze się na telefonie i będzie działać offline.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Pobierz specyfikację online'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _onlineBusy = true;
      _onlineStatus = 'Pobieram specyfikację online…';
    });
    final result = await fetchOnlineSpec(
      manufacturer: manufacturer,
      model: model,
      onStage: (stage) {
        if (mounted) setState(() => _onlineStatus = stage);
      },
    );
    if (!mounted) return;
    setState(() {
      _onlineBusy = false;
      _onlineStatus = result.message;
      _onlineDiagnostic = result.diagnostic.isEmpty
          ? result.spec?.searchDiagnostic
          : result.diagnostic;
    });
    final spec = result.spec;
    if (spec == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          duration: const Duration(seconds: 8),
        ),
      );
      return;
    }
    await LocalStore.set(
      onlineSpecCacheKey(manufacturer, model),
      jsonEncode(spec.toJson()),
    );
    if (mounted) {
      setState(() {
        _onlineSpec = spec;
        _onlineForKey = onlineSpecCacheKey(manufacturer, model);
      });
    }
  }

  Future<void> _addOnlineToUserDb(
    OnlineSpec online, [
    HardwareSpec? fallback,
  ]) async {
    final entry = hardwareSpecFromOnlineSpec(
      online,
      addedAt: DateTime.now().toIso8601String().substring(0, 10),
      fallback: fallback,
    );
    if (entry == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Nie można dodać do bazy: brak producenta albo modelu '
            'ze strony producenta.',
          ),
        ),
      );
      return;
    }
    await addUserHardwareSpec(entry);
    if (!mounted) return;
    setState(() {
      _manualSpec = entry;
      _manualManufacturer = entry.manufacturer;
      _manualModelText = entry.model;
      _manualManufacturerCtrl.text = entry.manufacturer;
      _manualModelCtrl.text = entry.model;
      _hideSavedRouter = false;
      _savedSource = entry.sourceNote;
    });
    await _saveRouterRecord(source: entry.sourceNote!);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Dodano do bazy danych: ${entry.displayName}. '
          '${entry.sourceNote}.',
        ),
        duration: const Duration(seconds: 6),
      ),
    );
  }

  Future<void> _deleteUserDbEntry(String manufacturer, String model) async {
    final removed = await deleteUserHardwareSpec(manufacturer, model);
    if (!mounted) return;
    setState(() {
      if (_manualSpec?.userAdded == true &&
          _manualSpec!.manufacturer == manufacturer &&
          _manualSpec!.model == model) {
        _manualSpec = exactHardwareMatch('$manufacturer $model');
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          removed
              ? 'Usunięto z lokalnej bazy: $manufacturer $model.'
              : 'Nie znaleziono wpisu użytkownika: $manufacturer $model.',
        ),
      ),
    );
  }

  /// Jedna tabela wyników dla bazy offline i specyfikacji online.
  /// Wcześniej pola online renderowały się tylko, gdy modelu nie było
  /// w bazie; po dopasowaniu do bazy pobrana specyfikacja znikała
  /// z ekranu. Teraz online wypełnia tę samą tabelę zawsze.
  Widget _specTable({
    required HardwareSpec? spec,
    required String? manufacturer,
    required String? model,
    required OnlineSpec? online,
    required String firmwareValue,
    required DataSource firmwareSource,
  }) {
    final displayManufacturer = spec?.manufacturer ?? manufacturer;
    final displayModel = spec?.model ?? model;
    if (displayModel == null) {
      return const StageNote(
        'Specyfikacja pojawi się po rozpoznaniu modelu: zaloguj się do '
        'routera, zrób zdjęcie tabliczki znamionowej albo wybierz model '
        'ręcznie z bazy poniżej.',
      );
    }
    final onlineFields = online?.fields ?? const <String, String>{};
    final hasOnlineFields = onlineFields.isNotEmpty;
    String value(String onlineKey, String? specValue) {
      final onlineValue = onlineFields[onlineKey];
      if (onlineValue != null && onlineValue.isNotEmpty) return onlineValue;
      if (specValue != null && specValue.isNotEmpty) return specValue;
      return hasOnlineFields
          ? 'nie podano u producenta (strona ani PDF)'
          : 'brak danych';
    }

    final onlineSplit = onlineFields['Porty'] == null
        ? null
        : splitPorts(onlineFields['Porty']!);
    final lanPortsValue =
        onlineFields['Porty LAN'] ??
        (onlineSplit != null && onlineSplit.lan != 'nie podano'
            ? onlineSplit.lan
            : spec?.lanPorts ??
                  (hasOnlineFields
                      ? 'nie podano u producenta (strona ani PDF)'
                      : 'brak danych'));
    final wanPortsValue =
        onlineFields['Porty WAN'] ??
        (onlineSplit != null && onlineSplit.wan != 'nie podano'
            ? onlineSplit.wan
            : spec?.wanPorts ??
                  (hasOnlineFields
                      ? 'nie podano u producenta (strona ani PDF)'
                      : 'brak danych'));
    final rows = <(String, String)>[
      ('Producent', displayManufacturer ?? 'nie wykryto'),
      ('Model', displayModel),
      ('Oprogramowanie', firmwareValue),
      if (spec != null || hasOnlineFields) ...[
        ('Generacja WiFi', value('Generacja WiFi', spec?.wifiGeneration)),
        ('Pasma i prędkości', value('Pasma i prędkości', spec?.bandsAndSpeeds)),
        ('Porty LAN', lanPortsValue),
        ('Porty WAN', wanPortsValue),
        ('PoE', value('PoE', spec?.poe)),
        ('Zasilanie', value('Zasilanie', spec?.power)),
        ('Wymiary', value('Wymiary', spec?.dimensions)),
        if (onlineFields['Anteny'] != null || spec?.antennas != null)
          ('Anteny', value('Anteny', spec?.antennas)),
        if (onlineFields['Waga'] != null || spec?.weight != null)
          ('Waga', value('Waga', spec?.weight)),
        if (onlineFields['Temperatura pracy'] != null ||
            spec?.operatingTemperature != null)
          (
            'Temperatura pracy',
            value('Temperatura pracy', spec?.operatingTemperature),
          ),
        (
          'Domyślny adres panelu',
          value('Domyślny adres panelu', spec?.defaultPanel),
        ),
      ],
    ];
    final alreadyInUserDb =
        displayManufacturer != null &&
        isUserHardwareSpec(displayManufacturer, displayModel);
    final canAdd = online != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              DataRow(
                label: rows[i].$1,
                value: rows[i].$2,
                source: rows[i].$1 == 'Oprogramowanie'
                    ? firmwareSource
                    : rows[i].$1 == 'Producent' || rows[i].$1 == 'Model'
                    ? DataSource.detected
                    : DataSource.inferred,
                detail: rows[i].$1 == 'Model'
                    ? _loginResult?.boardName == null
                          ? null
                          : 'płyta/board: ${_loginResult!.boardName}'
                    : null,
              ),
              if (i != rows.length - 1)
                const Divider(height: 1, color: navyBorder),
            ],
            if (spec?.userAdded == true && spec?.sourceNote != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  spec!.sourceNote!,
                  style: const TextStyle(color: cyan, fontSize: 13),
                ),
              ),
            if (spec == null && !hasOnlineFields)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  'Pełnej specyfikacji tego modelu nie ma jeszcze w bazie '
                  'offline. Możesz pobrać specyfikację online ze strony '
                  'producenta — specyfikacji nie zgadujemy.',
                  style: TextStyle(fontSize: 15, height: 1.35),
                ),
              ),
            if (_onlineStatus != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_onlineBusy)
                      const Padding(
                        padding: EdgeInsets.only(right: 10, top: 2),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    Expanded(
                      child: Text(
                        _onlineStatus!,
                        style: const TextStyle(fontSize: 15, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            if (online != null) ...[
              const Divider(height: 1, color: navyBorder),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  online.pdfUrl.isNotEmpty
                      ? 'Pobrane online ze strony i PDF producenta, ${online.fetchedAt}'
                      : 'Pobrane online ze strony producenta, ${online.fetchedAt}',
                  style: const TextStyle(
                    color: cyan,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (!hasOnlineFields)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Specyfikacji nie udało się odczytać automatycznie ze '
                    'strony ani PDF producenta. Otwórz stronę producenta poniżej.',
                    style: TextStyle(fontSize: 15, height: 1.35),
                  ),
                ),
              InkWell(
                onTap: () => _openUrl(online.sourceUrl),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    'Źródło: ${online.sourceName}\n${online.sourceUrl}',
                    style: const TextStyle(
                      color: cyan,
                      fontSize: 14,
                      decoration: TextDecoration.underline,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
              if (online.pdfUrl.isNotEmpty)
                InkWell(
                  onTap: () => _openUrl(online.pdfUrl),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      'PDF producenta (datasheet/instrukcja):\n${online.pdfUrl}',
                      style: const TextStyle(
                        color: cyan,
                        fontSize: 14,
                        decoration: TextDecoration.underline,
                        height: 1.35,
                      ),
                    ),
                  ),
                ),
              if (canAdd)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (alreadyInUserDb)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text(
                            'W Twojej bazie danych',
                            style: TextStyle(
                              color: green,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      FilledButton.icon(
                        onPressed: () => _addOnlineToUserDb(online, spec),
                        icon: const Icon(Icons.library_add_outlined),
                        label: Text(
                          alreadyInUserDb
                              ? 'Aktualizuj wpis w bazie danych'
                              : 'Dodaj do bazy danych',
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          backgroundColor: green,
                          foregroundColor: const Color(0xFF04263B),
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              CollapsibleSection(
                title: 'Źródło specyfikacji online',
                subtitle: 'Dotknij, aby rozwinąć',
                children: [
                  for (final link in online.links.where(
                    (l) => l != online.sourceUrl && isManufacturerUrl(l),
                  ))
                    InkWell(
                      onTap: () => _openUrl(link),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          link,
                          style: const TextStyle(
                            color: cyan,
                            fontSize: 13,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                  if (_onlineDiagnostic != null &&
                      _onlineDiagnostic!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SelectableText(
                          'Wyszukiwanie online:\n$_onlineDiagnostic',
                          style: const TextStyle(
                            color: muted,
                            fontSize: 13,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _onlineBusy
                        ? null
                        : () => _fetchOnline(
                            displayManufacturer ?? '',
                            displayModel,
                          ),
                    icon: _onlineBusy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cloud_download_outlined),
                    label: Text(
                      _onlineBusy
                          ? 'Pobieram specyfikację…'
                          : online == null
                          ? 'Pobierz specyfikację online'
                          : 'Odśwież online',
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(220, 52),
                      backgroundColor: cyan,
                      foregroundColor: const Color(0xFF04263B),
                      textStyle: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (online != null)
                    OutlinedButton.icon(
                      onPressed: () => _deleteOnline(
                        displayManufacturer ?? '',
                        displayModel,
                      ),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Usuń pobraną'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(180, 52),
                      ),
                    ),
                  if (alreadyInUserDb)
                    OutlinedButton.icon(
                      onPressed: () =>
                          _deleteUserDbEntry(displayManufacturer, displayModel),
                      icon: const Icon(Icons.library_books_outlined),
                      label: const Text('Usuń z bazy danych'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(220, 52),
                      ),
                    ),
                ],
              ),
            ),
            if (spec != null && online == null)
              CollapsibleSection(
                title: 'Źródło specyfikacji',
                subtitle: 'Dotknij, aby rozwinąć',
                children: [
                  DataRow(
                    label: 'Strona producenta',
                    value: spec.manufacturerUrl,
                    source: DataSource.inferred,
                    detail: spec.userAdded
                        ? spec.sourceNote
                        : 'dane producentów, $activeHardwareDbDescription',
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteOnline(String manufacturer, String model) async {
    await LocalStore.set(onlineSpecCacheKey(manufacturer, model), '');
    if (mounted) setState(() => _onlineSpec = null);
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Nie udało się otworzyć strony: $url')),
      );
    }
  }

  String _recognitionDiagnostic({
    required RouterIdentification ident,
    required String? manufacturer,
    required String? model,
    required HardwareSpec? spec,
    required NetworkDevice? gatewayDevice,
  }) {
    final net = widget.network;
    String v(Object? value) =>
        value == null || '$value'.trim().isEmpty ? 'brak' : '$value';
    return [
      'SSID: ${v(net?.ssid)}',
      'BSSID: ${v(net?.bssid)}',
      'brama: ${v(net?.gateway)}',
      'MAC bramy: ${v(_gatewayMac ?? gatewayDevice?.macAddress)}',
      'UPnP producent: ${v(gatewayDevice?.manufacturer)}',
      'UPnP model: ${v(gatewayDevice?.modelName)}',
      'UPnP nazwa: ${v(gatewayDevice?.friendlyName)}',
      'hostname: ${v(gatewayDevice?.hostname)}',
      'typ UPnP: ${v(gatewayDevice?.upnpDeviceType)}',
      'usługi mDNS/SSDP: ${v(gatewayDevice?.services.join(', '))}',
      'otwarte porty: ${v(gatewayDevice?.openPorts.join(', '))}',
      'panel WWW: ${v(_panelInfo?.displayText)}',
      'panel ścieżka/status: ${v(_panelInfo?.path)} / ${v(_panelInfo?.statusCode)}',
      'panel przekierowanie: ${v(_panelInfo?.redirectLocation)}',
      'panel ciasteczka: ${v(_panelInfo?.cookieNames)}',
      'favicon: ${v(_panelInfo?.faviconHash)}',
      'baner SSH: ${v(_gatewayInfo?.sshBanner)}',
      'rozpoznany producent: ${v(manufacturer)} '
          '(pewność ${v(ident.manufacturerConfidence)}: ${v(ident.manufacturerBasis)})',
      'rozpoznany model: ${v(model)} '
          '(pewność ${v(ident.modelConfidence)}: ${v(ident.modelBasis)})',
      'oprogramowanie: ${v(ident.firmware?.displayName)}',
      'dopasowanie do bazy: ${v(spec?.displayName)}',
      'baza sprzętu: $activeHardwareDbDescription',
      'specyfikacja online: ${v(_onlineStatus)}'
          '${_onlineSpec == null ? '' : ' źródło ${_onlineSpec!.sourceUrl}'}',
      if (_onlineDiagnostic != null && _onlineDiagnostic!.isNotEmpty)
        'wyszukiwanie online:\n$_onlineDiagnostic',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final net = widget.network;
    final gatewayDevice = _gatewayDevice;
    final upnpText = [
      gatewayDevice?.manufacturer,
      gatewayDevice?.modelName,
      gatewayDevice?.friendlyName,
      gatewayDevice?.hostname,
    ].whereType<String>().join(' ');
    final ident = identifyRouter(
      upnpManufacturer: gatewayDevice?.manufacturer,
      upnpModel: gatewayDevice?.modelName,
      friendlyName: gatewayDevice?.friendlyName,
      hostname: gatewayDevice?.hostname,
      panel: _panelInfo,
      panelServer: gatewayDevice?.panelServer,
      sshBanner: _gatewayInfo?.sshBanner,
      macAddress: gatewayDevice?.macAddress,
      bssid: net?.bssid,
      ssid: net?.ssid,
      gateway: net?.gateway,
      services: gatewayDevice?.services ?? const [],
      openPorts: gatewayDevice?.openPorts ?? const [],
      upnpDeviceType: gatewayDevice?.upnpDeviceType,
    );
    // Zapisany model pokazujemy tylko dla bieżącej sieci i tylko do
    // rozpoczęcia logowania. Po zalogowaniu liczy się wyłącznie odczyt
    // z bieżącego routera: nieznany model to „nie wykryto”, a nie stary
    // model z zapisu albo skanu poprzedniej sieci.
    final savedSpec = _hideSavedRouter ? null : _manualSpec;
    final savedManufacturer = _hideSavedRouter ? '' : _manualManufacturer;
    final savedModelText = _hideSavedRouter ? '' : _manualModelText;
    final hasManualText =
        savedManufacturer.isNotEmpty || savedModelText.isNotEmpty;
    // Wpisany/odczytany model spoza bazy nie jest zamieniany na podobny
    // model z bazy ani na rozpoznanie z sieci: specyfikacja tylko dla
    // dokładnie tego modelu, inaczej droga online producenta.
    final spec = _loginResult != null
        ? exactHardwareMatch(
                '${_loginResult!.manufacturer ?? ''} '
                '${_loginResult!.model ?? ''}',
              ) ??
              (_loginResult!.model == null
                  ? matchHardware(_loginResult!.boardName ?? '')
                  : null)
        : hasManualText
        ? savedSpec ?? exactHardwareMatch('$savedManufacturer $savedModelText')
        : ident.spec;
    final manufacturer = _loginResult != null
        ? _loginResult!.manufacturer
        : savedSpec?.manufacturer ??
              (savedManufacturer.isNotEmpty
                  ? savedManufacturer
                  : ident.manufacturer);
    final model = _loginResult != null
        ? _loginResult!.model
        : savedSpec?.model ??
              (savedModelText.isNotEmpty ? savedModelText : ident.model);
    final firmware = ident.firmware;
    // System mesh zarządzany aplikacją producenta (np. Deco) nie ma
    // panelu WWW: zamiast gołego „nie wykryto” wyjaśniamy, że logowanie
    // odbywa się w aplikacji producenta. To wnioskowanie z rozpoznanego
    // systemu, nie odczyt z panelu.
    final onlineManufacturer = spec?.manufacturer ?? manufacturer ?? '';
    final onlineModel = spec?.model ?? model;
    final onlineKey = onlineModel == null
        ? null
        : onlineSpecCacheKey(onlineManufacturer, onlineModel);
    final onlineSpec =
        _onlineSpec != null &&
            (_onlineForKey == onlineKey ||
                onlineSpecCacheKey(
                      _onlineSpec!.manufacturer,
                      _onlineSpec!.model,
                    ) ==
                    onlineKey)
        ? _onlineSpec
        : null;
    final detectedFirmware = _loginResult?.firmware ?? firmware?.displayName;
    final onlineFirmware = onlineSpec?.fields['Oprogramowanie'];
    final appManaged =
        detectedFirmware == null &&
            onlineFirmware == null &&
            spec?.firmware == null
        ? appManagedSystem(spec: spec, manufacturer: manufacturer, model: model)
        : null;
    final firmwareValue =
        detectedFirmware ??
        onlineFirmware ??
        spec?.firmware ??
        appManaged?.value ??
        (onlineSpec != null
            ? 'nie podano u producenta (strona ani PDF)'
            : 'nie wykryto');
    final firmwareSource = detectedFirmware != null
        ? DataSource.detected
        : onlineFirmware != null || spec?.firmware != null || appManaged != null
        ? DataSource.inferred
        : onlineSpec != null
        ? DataSource.inferred
        : DataSource.noMeasurement;
    if (onlineModel != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _loadOnlineCache(onlineManufacturer, onlineModel),
      );
    }
    final headline =
        (spec != null && model != null && model.contains('(')
            ? '${spec.manufacturer} $model'
            : spec?.displayName) ??
        (hasManualText && _loginResult == null
            ? [
                savedManufacturer,
                savedModelText,
              ].where((e) => e.isNotEmpty).join(' ')
            : manufacturer != null && model != null
            ? '$manufacturer $model'
            : manufacturer != null
            ? '$manufacturer (model nieznany)'
            : firmware != null
            ? '${firmware.displayName} (model nieznany)'
            : 'jeszcze nie rozpoznano');

    // Podstawy/źródła rozpoznania: domyślnie zwinięte pod nagłówkiem,
    // na karcie zostają producent, model, oprogramowanie i przyciski.
    final manufacturerDetail = _loginResult?.manufacturer != null
        ? 'Producent — pewność wysoka: ${_loginResult!.basis}'
        : savedSpec != null || savedManufacturer.isNotEmpty
        ? 'Producent — ${_savedSource ?? 'wpisane ręcznie przez montera'}'
        : ident.manufacturerBasis == null
        ? null
        : 'Producent — pewność ${ident.manufacturerConfidence}: '
              '${ident.manufacturerBasis}';
    final modelDetail = _loginResult?.model != null
        ? 'Model — pewność wysoka: ${_loginResult!.basis}'
              '${_loginResult!.boardName == null ? '' : ' · płyta: ${_loginResult!.boardName}'}'
        : savedSpec != null || savedModelText.isNotEmpty
        ? 'Model — ${_savedSource ?? 'wpisane ręcznie przez montera (z tabliczki)'}'
        : ident.modelBasis == null
        ? (ident.isOpenWrt
              ? 'Modelu nie wykryto bez logowania do routera. OpenWrt '
                    'zastępuje oprogramowanie producenta, a strona logowania '
                    'LuCI nie podaje modelu sprzętu. Model dopisz z tabliczki poniżej.'
              : null)
        : 'Model — pewność ${ident.modelConfidence}: ${ident.modelBasis}';
    final firmwareDetail = _loginResult?.firmware != null
        ? 'Oprogramowanie — pewność wysoka: ${_loginResult!.basis}'
              '${_loginResult!.kernel == null ? '' : ' · kernel ${_loginResult!.kernel}'}'
        : firmware != null
        ? 'Oprogramowanie — pewność ${firmware.confidence}: ${firmware.basis}'
        : onlineFirmware != null
        ? 'Oprogramowanie — odczytane ze strony producenta, '
              '${onlineSpec!.fetchedAt}: ${onlineSpec.sourceUrl}'
        : spec?.sourceNote ?? appManaged?.explanation;
    final sourceLines = <String>[
      ?manufacturerDetail,
      ?modelDetail,
      ?firmwareDetail,
    ];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const HelpHeader(
          title: 'Sprzęt klienta',
          helpTitle: 'Jak działa rozpoznawanie sprzętu',
          helpText:
              'Aplikacja sama ustala router trzema drogami: z sieci '
              '(UPnP/SSDP, mDNS, hostname, panel WWW, SSH, MAC/OUI, SSID, '
              'porty), po zalogowaniu do routera (tylko odczyt, hasło nie '
              'jest zapisywane) oraz ze zdjęcia tabliczki (OCR na '
              'telefonie). Producent, model i oprogramowanie mają osobną '
              'pewność i podstawę.\n\n'
              'Baza modeli pobiera się z internetu jako plik z repozytorium '
              'projektu i działa potem offline. Pobieranie nie wysyła '
              'danych klienta ani modelu routera. Specyfikacja online '
              'pochodzi tylko ze strony producenta. Systemy mesh '
              'zarządzane aplikacją producenta, np. Deco, nie mają panelu '
              'WWW do logowania.',
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.storage_outlined, color: cyan),
            title: Text(
              'Baza modeli sprzętu: ${activeHardwareDb.length} modeli',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              _dbMessage ?? 'Eksport, import i wspólna baza: Ustawienia (koło zębate u góry)',
              style: const TextStyle(color: muted, fontSize: 13),
            ),
            trailing: const Icon(Icons.chevron_right, color: cyan),
            onTap: widget.onOpenSettings,
          ),
        ),
        if (_loginError != null) ...[
          const SizedBox(height: 12),
          StageNote(_loginError!),
        ],
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Router / system mesh',
                  style: TextStyle(color: muted, fontSize: 14),
                ),
                const SizedBox(height: 4),
                Text(
                  headline,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                HardwareRow(
                  label: 'Producent',
                  value: manufacturer ?? 'nie wykryto',
                  source: savedSpec != null || savedManufacturer.isNotEmpty
                      ? DataSource.manual
                      : manufacturer != null
                      ? DataSource.detected
                      : DataSource.noMeasurement,
                  detail: null,
                ),
                const Divider(height: 1, color: navyBorder),
                HardwareRow(
                  label: 'Model',
                  value: model ?? 'nie wykryto',
                  source: savedSpec != null || savedModelText.isNotEmpty
                      ? DataSource.manual
                      : model != null
                      ? DataSource.detected
                      : DataSource.noMeasurement,
                  detail: ident.isOpenWrt && model == null
                      ? 'Modelu nie wykryto bez logowania.'
                      : null,
                ),
                const Divider(height: 1, color: navyBorder),
                HardwareRow(
                  label: 'Oprogramowanie',
                  value: firmwareValue,
                  source: firmwareSource,
                  detail: appManaged == null
                      ? null
                      : '${appManaged.systemName} nie ma panelu WWW, '
                            'logowanie w aplikacji ${appManaged.appName}.',
                ),
                const SizedBox(height: 10),
                HardwareRow(
                  label: 'Adres / brama',
                  value: net?.gateway ?? 'nieznana',
                  source: net?.gateway != null
                      ? DataSource.detected
                      : DataSource.unavailable,
                ),
                const Divider(height: 1, color: navyBorder),
                HardwareRow(
                  label: 'Generacja WiFi bieżącej sieci',
                  value: net?.generation ?? 'nieznana na tym telefonie',
                  source: net?.generation != null
                      ? DataSource.measured
                      : DataSource.unavailable,
                ),
                const Divider(height: 1, color: navyBorder),
                CollapsibleSection(
                  title: 'Źródła i podstawy rozpoznania',
                  subtitle: 'Dotknij, aby rozwinąć',
                  children: [
                    for (final line in sourceLines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            line,
                            style: const TextStyle(
                              color: muted,
                              fontSize: 13,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ),
                    if (upnpText.isNotEmpty)
                      DataRow(
                        label: 'Opis UPnP bramy',
                        value: upnpText,
                        source: DataSource.detected,
                      ),
                    if (_panelInfo != null)
                      DataRow(
                        label: 'Panel WWW bramy',
                        value: _panelInfo!.displayText,
                        source: DataSource.detected,
                        detail:
                            'odczyt bez logowania (${_panelInfo!.scheme}'
                            '${_panelInfo!.port != null ? ':${_panelInfo!.port}' : ''})',
                      ),
                    if (_gatewayInfo?.sshBanner != null)
                      DataRow(
                        label: 'Baner SSH bramy',
                        value: _gatewayInfo!.sshBanner!,
                        source: DataSource.detected,
                        detail: 'pierwsza linia SSH, bez logowania',
                      ),
                    if (sourceLines.isEmpty &&
                        upnpText.isEmpty &&
                        _panelInfo == null &&
                        _gatewayInfo?.sshBanner == null)
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Brak sygnałów rozpoznania z sieci.',
                          style: TextStyle(color: muted, fontSize: 13),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Informacje o sprzęcie / Specyfikacja producenta',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        _specTable(
          spec: spec,
          manufacturer: manufacturer,
          model: model,
          online: onlineSpec,
          firmwareValue: firmwareValue,
          firmwareSource: firmwareSource,
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: net?.gateway == null || _checking ? null : _checkPanel,
          icon: _checking
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.router_outlined),
          label: Text(
            _checking
                ? 'Sprawdzam panel bramy…'
                : 'Rozpoznaj router (panel WWW bramy)',
          ),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: cyan,
            foregroundColor: const Color(0xFF04263B),
            textStyle: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (appManaged != null)
          StageNote(
            'Logowanie przez aplikację ${appManaged.appName}: '
            '${appManaged.systemName} nie ma panelu WWW, więc nie ma tu '
            'przycisku logowania do routera. Konfigurację zmienia właściciel '
            'w aplikacji ${appManaged.appName} na swoim koncie; '
            'MonterSieci nie loguje się do konta ${appManaged.systemName} klienta.',
          )
        else ...[
          OutlinedButton.icon(
            onPressed: _loggingIn ? null : _loginDialog,
            icon: _loggingIn
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.lock_open_outlined),
            label: Text(
              _loggingIn
                  ? 'Loguję do routera…'
                  : 'Zaloguj się do routera, aby poznać sprzęt',
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Opcjonalne. Tylko odczyt sprzętu, hasło nie jest zapisywane.',
            style: TextStyle(color: muted, fontSize: 13),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _ocrBusy
                    ? null
                    : () => _nameplatePhoto(ImageSource.camera),
                icon: _ocrBusy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.photo_camera_outlined),
                label: const Text('Zrób zdjęcie tabliczki znamionowej'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _ocrBusy
                    ? null
                    : () => _nameplatePhoto(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Wybierz zdjęcie z galerii'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _nameplateSource ??
              'OCR działa na telefonie, zdjęcie nie jest wysyłane do chmury.',
          style: const TextStyle(color: muted, fontSize: 13),
        ),
        const SizedBox(height: 16),
        CollapsibleSection(
          title: 'Diagnostyka rozpoznania',
          subtitle: 'Bez hasła. Dotknij, aby rozwinąć i skopiować',
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sygnały z sieci i dopasowanie:',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      _recognitionDiagnostic(
                        ident: ident,
                        manufacturer: manufacturer,
                        model: model,
                        spec: spec,
                        gatewayDevice: gatewayDevice,
                      ),
                      style: const TextStyle(fontSize: 13, height: 1.35),
                    ),
                    if (_loginDiagnostic != null) ...[
                      const Divider(height: 20, color: navyBorder),
                      const Text(
                        'Logowanie do routera — próby i odpowiedzi panelu:',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        _loginDiagnostic!,
                        style: const TextStyle(fontSize: 13, height: 1.35),
                      ),
                    ],
                    if (_ocrDiagnostic != null) ...[
                      if (_loginDiagnostic != null)
                        const Divider(height: 20, color: navyBorder),
                      const Text(
                        'Tekst odczytany ze zdjęcia tabliczki (OCR):',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        _ocrDiagnostic!,
                        style: const TextStyle(fontSize: 13, height: 1.35),
                      ),
                    ],
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final text = [
                          'Sygnały z sieci i dopasowanie:\n'
                              '${_recognitionDiagnostic(ident: ident, manufacturer: manufacturer, model: model, spec: spec, gatewayDevice: gatewayDevice)}',
                          if (_loginDiagnostic != null)
                            'Logowanie do routera:\n$_loginDiagnostic',
                          if (_ocrDiagnostic != null)
                            'OCR tabliczki:\n$_ocrDiagnostic',
                          if (_onlineDiagnostic != null &&
                              _onlineDiagnostic!.isNotEmpty)
                            'Wyszukiwanie online:\n$_onlineDiagnostic',
                        ].join('\n\n');
                        final messenger = ScaffoldMessenger.of(context);
                        await Clipboard.setData(ClipboardData(text: text));
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Skopiowano diagnostykę. Wklej ją Mario w czacie.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy_outlined),
                      label: const Text('Kopiuj diagnostykę'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_gatewayDevice == null) ...[
          const SizedBox(height: 10),
          const StageNote(
            'Najpierw uruchom skan w zakładce Urządzenia — opis UPnP bramy '
            'ze skanu daje najpewniejsze rozpoznanie modelu.',
          ),
        ],
        if (_checked && _panelInfo == null) ...[
          const SizedBox(height: 10),
          const StageNote(
            'Panel WWW i SSH bramy nie podały rozpoznawalnych danych. '
            'Uruchom skan w zakładce Urządzenia (opis UPnP) albo wybierz '
            'model ręcznie z bazy poniżej.',
          ),
        ],
        const SizedBox(height: 16),
        const Text(
          'Poprawka ręczna modelu',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const Text(
          'Tylko gdy rozpoznanie jest błędne albo modelu nie ma w bazie.',
          style: TextStyle(color: muted, fontSize: 14),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _manualSearchCtrl,
                onChanged: (value) => setState(() {
                  _manualQuery = value;
                  _searchSubmitted = false;
                }),
                onSubmitted: (_) => _submitModelSearch(),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: 'Model routera',
                  hintText: 'np. Archer AX55, RT-AX58U, Deco M4, Cisco RV340',
                  prefixIcon: const Icon(Icons.search),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton.icon(
              onPressed: _submitModelSearch,
              icon: const Icon(Icons.search),
              label: const Text('Szukaj'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(112, 56),
                backgroundColor: cyan,
                foregroundColor: const Color(0xFF04263B),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          'Albo wpisz z tabliczki routera',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const Text(
          'Wpis zapisuje się na telefonie jako dane ręczne.',
          style: TextStyle(color: muted, fontSize: 14),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _manualManufacturerCtrl,
          decoration: InputDecoration(
            labelText: 'Producent z tabliczki',
            hintText: 'np. TP-Link',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _manualModelCtrl,
          decoration: InputDecoration(
            labelText: 'Model z tabliczki',
            hintText: 'np. Archer C7 v5',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _saveManualText,
          icon: const Icon(Icons.save_outlined),
          label: const Text('Zapisz producenta i model z tabliczki'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
          ),
        ),
        const SizedBox(height: 8),
        if (savedSpec != null)
          OutlinedButton.icon(
            onPressed: () => _chooseManual(null),
            icon: const Icon(Icons.clear),
            label: const Text('Usuń ręczny wybór modelu'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        Builder(
          builder: (context) {
            final query = _manualQuery.trim();
            final exact = query.isEmpty ? null : exactHardwareMatch(query);
            final similar = query.isEmpty
                ? searchHardware('')
                : similarHardware(query);
            if (query.isEmpty) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final candidate in similar.take(30))
                    _modelTile(candidate),
                  if (similar.length > 30)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'Pokazuję pierwsze 30 wyników — dopisz więcej '
                        'znaków modelu i dotknij Szukaj.',
                        style: TextStyle(color: muted, fontSize: 13),
                      ),
                    ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    _searchSubmitted
                        ? 'Znaleziono w bazie: '
                              '${(exact == null ? 0 : 1) + similar.length}'
                        : 'Pasujące modele: '
                              '${(exact == null ? 0 : 1) + similar.length}',
                    style: const TextStyle(
                      color: muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (exact != null) _modelTile(exact, exact: true),
                if (exact == null)
                  _manualModelCard(query, hasSimilar: similar.isNotEmpty),
                if (similar.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.only(top: 10, bottom: 4),
                    child: Text(
                      'Podobne w bazie — tylko do wyboru:',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  for (final candidate in similar.take(30))
                    _modelTile(candidate),
                  if (similar.length > 30)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'Pokazuję pierwsze 30 podobnych — dopisz więcej '
                        'znaków modelu i dotknij Szukaj.',
                        style: TextStyle(color: muted, fontSize: 13),
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Dialog logowania do routera. Kontrolery żyją w dialogu i są
/// zwalniane w dispose(); hasło wraca tylko do wywołującego odczytu
/// i nie jest zapisywane.
class _RouterLoginDialog extends StatefulWidget {
  const _RouterLoginDialog({required this.initialGateway});
  final String initialGateway;
  @override
  State<_RouterLoginDialog> createState() => _RouterLoginDialogState();
}

class _RouterLoginDialogState extends State<_RouterLoginDialog> {
  late final _gatewayCtrl = TextEditingController(text: widget.initialGateway);
  final _userCtrl = TextEditingController(text: 'root');
  final _passCtrl = TextEditingController();

  @override
  void dispose() {
    _gatewayCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(context, (
      gateway: _gatewayCtrl.text.trim(),
      username: _userCtrl.text.trim(),
      password: _passCtrl.text,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Zaloguj się do routera'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Tylko odczyt informacji o sprzęcie. Nic nie zmieniamy '
              'w konfiguracji routera. Hasło nie jest zapisywane, nie '
              'trafia do raportu ani chmury, a sesja jest zamykana '
              'po odczycie.',
              style: TextStyle(color: muted, fontSize: 13, height: 1.35),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _gatewayCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Adres bramy',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _userCtrl,
              decoration: const InputDecoration(
                labelText: 'Login',
                helperText: 'OpenWrt: zwykle root',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Hasło do routera',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Zaloguj i odczytaj sprzęt'),
        ),
      ],
    );
  }
}

class ReportPage extends StatefulWidget {
  const ReportPage({super.key});

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  final Map<String, bool> _contents = {
    'Odczyty zasięgu z komentarzami miejsc i porównanie stanu obecnego → po poprawie':
        true,
    'Mapka pomieszczeń (prostokąty i narożniki) z odczytami i najsłabszymi miejscami':
        true,
    'Ocena sieci z opisem składników': true,
    'Lista urządzeń w sieci': true,
    'Rozpoznany sprzęt i specyfikacja producenta': true,
    'Zalecenia': true,
    'Zdjęcia z pomiaru': false,
  };
  String _export = 'telefon';

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text(
          'Raport po badaniu',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const Text(
          'Raport jest opcjonalny. Monter wybiera zawartość i eksport.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 12),
        const Text(
          'Co dodać do raportu?',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        Card(
          child: Column(
            children: [
              for (final entry in _contents.entries)
                CheckboxListTile(
                  value: entry.value,
                  title: Text(entry.key),
                  subtitle: entry.key.startsWith('Lista urządzeń')
                      ? const Text(
                          'Nazwa, adres IP, usługi, węzeł mesh jeśli odczytany '
                          'i status; dopisek: urządzenia widoczne z telefonu montera.',
                        )
                      : null,
                  onChanged: (v) =>
                      setState(() => _contents[entry.key] = v ?? false),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Co zrobić z raportem?',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        Card(
          child: RadioGroup<String>(
            groupValue: _export,
            onChanged: (v) => setState(() => _export = v!),
            child: Column(
              children: [
                for (final option in const [
                  (
                    'telefon',
                    'Zapisz na telefonie',
                    'historia pomiarów, offline',
                  ),
                  ('email', 'Wyślij e-mailem', 'PDF jako załącznik'),
                  (
                    'nas',
                    'Zapisz na NAS / w sieci',
                    'lokalizacja sieciowa SMB, hasło tylko w bezpiecznym magazynie',
                  ),
                  ('udostepnij', 'Udostępnij', 'systemowe udostępnianie'),
                  ('bez', 'Bez raportu', 'pomiar zostaje tylko w historii'),
                ])
                  RadioListTile<String>(
                    value: option.$1,
                    title: Text(option.$2),
                    subtitle: Text(option.$3),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const StageNote(
          'Etap 4 budowy: generowanie PDF, kolejka wysyłki offline '
          '(zapisany / oczekuje / wysłany / błąd) i eksport. '
          'W etapie 1 wybór jest szkieletem i nic nie wysyła.',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: null,
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('Generuj raport PDF (etap 4)'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        ),
      ],
    );
  }
}
