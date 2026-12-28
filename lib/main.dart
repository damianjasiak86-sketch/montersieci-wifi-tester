import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';

import 'network_info.dart';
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

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  CurrentNetwork? _network;
  bool _loading = true;
  final _service = NetworkService();

  @override
  void initState() {
    super.initState();
    _refresh();
    _maybeShowIosNotice();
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
    setState(() {
      _network = net;
      _loading = false;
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

  @override
  Widget build(BuildContext context) {
    final pages = [
      StartPage(
        network: _network,
        loading: _loading,
        onRefresh: _refresh,
        onNewSurvey: () => setState(() => _tab = 1),
      ),
      const SurveyPage(),
      const DevicesPage(),
      HardwarePage(network: _network),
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
        onDestinationSelected: (i) => setState(() => _tab = i),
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
          Expanded(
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
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              sourceChip(source),
            ],
          ),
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
    required this.onRefresh,
    required this.onNewSurvey,
  });

  final CurrentNetwork? network;
  final bool loading;
  final Future<void> Function() onRefresh;
  final VoidCallback onNewSurvey;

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
                child: Text(
                  'SSID sieci:',
                  style: TextStyle(color: muted, fontSize: 14),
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
            _signalSection(net),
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
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'DNS innych urządzeń jest wnioskowane z DHCP — telefon '
                'bezpośrednio ich nie widzi.',
                style: TextStyle(color: muted, fontSize: 13),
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
                      builder: (_) => ScoreDetailPage(score: net.buildScore()),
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

  Widget _signalSection(CurrentNetwork net) {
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
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Ocena wstępna',
                    style: TextStyle(color: muted, fontSize: 14),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'brak punktów pomiaru',
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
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

class SurveyPage extends StatefulWidget {
  const SurveyPage({super.key});

  @override
  State<SurveyPage> createState() => _SurveyPageState();
}

class _SurveyPageState extends State<SurveyPage> {
  bool _meshView = false;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text(
          'Pomiar zasięgu',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const Text(
          'Jeden pomiar naraz. Porównanie stanu obecnego i po poprawie '
          'zestawia raport po badaniu.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 12),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Jeden router')),
            ButtonSegment(value: true, label: Text('Sieć mesh (widok)')),
          ],
          selected: {_meshView},
          onSelectionChanged: (s) => setState(() => _meshView = s.first),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _meshView
                      ? 'Widok mesh bez połączenia z systemem mesh'
                      : 'Jeden router, bez mesh',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  _meshView
                      ? 'Aplikacja wykryje kilka punktów o tej samej nazwie sieci, '
                            'pokaże mapę całej sieci albo osobno każdy węzeł '
                            '(Węzeł 1/2/3, pomieszczenie do zatwierdzenia). '
                            'Połączenie z systemem mesh wejdzie w późniejszej wersji.'
                      : 'Jedna mapa zasięgu: zielony dobry, żółty średni, '
                            'czerwony martwa strefa. Urządzenia na planie pinezką '
                            'ręczną montera.',
                  style: const TextStyle(color: muted),
                ),
                const SizedBox(height: 12),
                const StageNote(
                  'Etap 3 budowy: rzut rysowany palcem, zdjęcie planu albo lista '
                  'pomieszczeń, punkty pomiarowe i mapa cieplna. '
                  'W etapie 1 ten ekran jest szkieletem i nie udaje pomiaru.',
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: null,
                  icon: const Icon(Icons.add_location_alt_outlined),
                  label: const Text('Punkt pomiarowy tutaj (etap 3)'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class DevicesPage extends StatelessWidget {
  const DevicesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text(
          'Urządzenia w sieci',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        const TextField(
          enabled: false,
          decoration: InputDecoration(
            hintText: 'Szukaj urządzenia, np. kamera, drukarka (etap 2)',
            prefixIcon: Icon(Icons.search),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        const StageNote(
          'Etap 2 budowy: skan podsieci telefonu, usługi mDNS/SSDP, typy urządzeń '
          '(kamera, drukarka, TV, rejestrator, NAS) i karta urządzenia. '
          'Lista pokaże urządzenia widoczne z telefonu montera; uśpione, '
          'z firewallem albo w innej podsieci/VLAN mogą się nie pokazać.',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: null,
          icon: const Icon(Icons.radar),
          label: const Text('Skanuj urządzenia (etap 2)'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        ),
      ],
    );
  }
}

class HardwarePage extends StatelessWidget {
  const HardwarePage({super.key, required this.network});

  final CurrentNetwork? network;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text(
          'Sprzęt klienta',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              children: [
                DataRow(
                  label: 'Router / system mesh',
                  value: 'jeszcze nie rozpoznano',
                  source: DataSource.noMeasurement,
                ),
                const Divider(height: 1, color: navyBorder),
                DataRow(
                  label: 'Adres / brama',
                  value: network?.gateway ?? 'nieznana',
                  source: network?.gateway != null
                      ? DataSource.detected
                      : DataSource.unavailable,
                ),
                const Divider(height: 1, color: navyBorder),
                DataRow(
                  label: 'Generacja WiFi',
                  value: network?.generation ?? 'nieznana',
                  source: network?.generation != null
                      ? DataSource.measured
                      : DataSource.unavailable,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const StageNote(
          'Etap 2 budowy: rozpoznawanie routera i modelu bez logowania '
          '(UPnP/SSDP, mDNS, panel WWW, MAC, hostname), poziom pewności, '
          'poprawka ręczna, skan tabliczki i „Informacje o sprzęcie” '
          'z pełną specyfikacją producenta z bazy offline.',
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
    'Mapa zasięgu i porównanie stanu obecnego → po poprawie': true,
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
