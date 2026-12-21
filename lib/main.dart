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

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final net = await _service.fetch();
    if (!mounted) return;
    setState(() {
      _network = net;
      _loading = false;
    });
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
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Ocena wstępna',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (loading)
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const Text(
                    'Brak pełnego pomiaru: nie ma jeszcze punktów zasięgu, '
                    'więc aplikacja nie pokazuje gotowej liczby 0-100.',
                    style: TextStyle(color: muted),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'SSID sieci:',
                    style: TextStyle(
                      color: cyan,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    net?.ssid ?? 'Nie odczytano nazwy sieci',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (net?.ssid == null)
                    Text(
                      Platform.isIOS
                          ? 'iOS pokazuje SSID tylko po zgodzie na lokalizację '
                                'i z uprawnieniem WiFi Information.'
                          : 'Android pokazuje SSID tylko po zgodzie na lokalizację. '
                                'Sprawdź, czy telefon jest podłączony do WiFi klienta.',
                      style: const TextStyle(color: orange, fontSize: 12),
                    ),
                  if (net != null) _radioLine(net),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: net == null
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  ScoreDetailPage(score: net.buildScore()),
                            ),
                          ),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Zobacz poszczególne wyniki oceny',
                              style: TextStyle(
                                color: cyan,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Icon(Icons.chevron_right, color: cyan),
                        ],
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: onNewSurvey,
                    icon: const Icon(Icons.add),
                    label: const Text('Nowy pomiar u klienta'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      backgroundColor: const Color(0xFF0891B2),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: net == null
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('Odczytuję bieżącą sieć…'),
                    )
                  : Column(
                      children: [
                        DataRow(
                          label: 'Generacja WiFi',
                          value: net.generation ?? 'nieznana',
                          source: net.generation != null
                              ? DataSource.measured
                              : DataSource.unavailable,
                          detail: Platform.isIOS
                              ? 'iOS nie udostępnia generacji; dopiszesz ją ręcznie '
                                    'z tabliczki routera (etap 2).'
                              : null,
                        ),
                        const Divider(height: 1, color: navyBorder),
                        DataRow(
                          label: 'Sygnał / pasmo / kanał',
                          value: _signalValue(net),
                          source: net.rssiDbm != null
                              ? DataSource.measured
                              : DataSource.unavailable,
                          detail: Platform.isIOS
                              ? 'iOS nie udostępnia RSSI, pasma ani kanału.'
                              : null,
                        ),
                        const Divider(height: 1, color: navyBorder),
                        DataRow(
                          label: 'Adres IP telefonu',
                          value: net.ipAddress == null
                              ? 'nieznany'
                              : '${net.ipAddress}${net.prefixLength != null ? '/${net.prefixLength}' : ''}',
                          source: net.ipAddress != null
                              ? DataSource.detected
                              : DataSource.noMeasurement,
                        ),
                        const Divider(height: 1, color: navyBorder),
                        DataRow(
                          label: 'Brama',
                          value: net.gateway ?? 'nieznana',
                          source: net.gateway != null
                              ? DataSource.detected
                              : DataSource.unavailable,
                          detail: net.pingMs != null
                              ? 'odpowiada · ping ${net.pingMs!.toStringAsFixed(0)} ms'
                              : (Platform.isIOS
                                    ? 'iOS nie udostępnia adresu bramy aplikacji.'
                                    : 'ping: brak odpowiedzi'),
                        ),
                        const Divider(height: 1, color: navyBorder),
                        DataRow(
                          label: 'DNS z DHCP',
                          value: net.dnsServers.isEmpty
                              ? 'nieznany'
                              : net.dnsServers.join(', '),
                          source: net.dnsServers.isNotEmpty
                              ? DataSource.detected
                              : DataSource.noMeasurement,
                          detail:
                              'DNS innych urządzeń: wnioskowane z DHCP, '
                              'telefon ich bezpośrednio nie widzi.',
                        ),
                        const Divider(height: 1, color: navyBorder),
                        DataRow(
                          label: 'Zabezpieczenia',
                          value: net.security ?? 'nieznane',
                          source: net.security != null
                              ? DataSource.detected
                              : DataSource.unavailable,
                        ),
                        if (net.error != null) ...[
                          const Divider(height: 1, color: navyBorder),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              net.error!,
                              style: const TextStyle(color: orange),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: loading ? null : onRefresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Odczytaj sieć ponownie'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        ],
      ),
    );
  }

  String _signalValue(CurrentNetwork net) {
    final parts = <String>[
      if (net.rssiDbm != null) '${net.rssiDbm} dBm',
      if (net.band != null) net.band!,
      if (net.channel != null) 'kanał ${net.channel}',
      if (net.linkSpeedMbps != null) '${net.linkSpeedMbps} Mb/s',
    ];
    return parts.isEmpty ? 'niedostępne' : parts.join(' · ');
  }

  Widget _radioLine(CurrentNetwork net) {
    final parts = <String>[
      if (net.rssiDbm != null) '${net.rssiDbm} dBm',
      if (net.band != null) net.band!,
      if (net.channel != null) 'kanał ${net.channel}',
      if (net.security != null) net.security!,
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Expanded(child: Text(parts.join(' · '))),
          sourceChip(DataSource.measured),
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
