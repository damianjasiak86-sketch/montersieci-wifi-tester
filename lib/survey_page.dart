import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, Socket;
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'devices.dart' show LocalStore;
import 'help_header.dart';
import 'network_info.dart';
import 'score.dart';
import 'survey.dart';

// Ekran Pomiar (próba 5.2027): radar zasięgu w czasie rzeczywistym.
// Monter trzyma telefon, widzi bieżący odczyt, dotyka „Zapisz odczyt”
// i wybiera pomieszczenie z listy rozwijalnej. Opcjonalna mapka:
// prostokąty pomieszczeń przesuwane, poszerzane i zwężane uchwytami
// oraz dokładane narożniki dla precyzyjnego kształtu, np. L.
// Zdjęcia planu nie ma (zbyt nieprecyzyjne). Mapa cieplna/mesh/
// sąsiednie sieci opcjonalne, schowane niżej. Dane na telefonie.

const _navy = Color(0xFF081A3D);
const _navyBorder = Color(0xFF1D3A6E);
const _cyan = Color(0xFF22D3EE);
const _green = Color(0xFF22C55E);
const _yellow = Color(0xFFFACC15);
const _red = Color(0xFFEF4444);
const _orange = Color(0xFFF59E0B);
const _muted = Color(0xFF9DB8D8);

Color rssiColor(int? rssiDbm) {
  if (rssiDbm == null) return _muted;
  return switch (rssiClass(rssiDbm)) {
    RssiClass.good => _green,
    RssiClass.medium => _yellow,
    RssiClass.dead => _red,
  };
}

String formatDateTime(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.day)}.${two(t.month)}.${t.year} '
      '${two(t.hour)}:${two(t.minute)}';
}

String _newId() => DateTime.now().microsecondsSinceEpoch.toString();

/// Zapis pomiarów: JSON w lokalnym magazynie aplikacji
/// (SharedPreferences/UserDefaults przez kanał natywny).
class SurveyStore {
  static const _key = 'surveys:v1';

  static Future<List<Survey>> load() async {
    final raw = await LocalStore.get(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final surveys = decoded
          .whereType<Map<String, dynamic>>()
          .map(Survey.fromJson)
          .toList();
      surveys.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return surveys;
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<Survey> surveys) async {
    await LocalStore.set(
      _key,
      jsonEncode(surveys.map((s) => s.toJson()).toList()),
    );
  }
}

/// Lista rozwijalna wszystkich pomieszczeń/miejsc przy zapisie odczytu.
/// Wybrana wartość jest widoczna przed zapisem; własny komentarz
/// monter dopisuje w polu obok.
class _PlaceDropdown extends StatelessWidget {
  const _PlaceDropdown({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      key: ValueKey<String?>(value),
      initialValue: value,
      isExpanded: true,
      menuMaxHeight: 420,
      decoration: const InputDecoration(
        labelText: 'Pomieszczenie / miejsce',
        hintText: 'Wybierz z listy',
        border: OutlineInputBorder(),
      ),
      items: [
        for (final place in placeOptions)
          DropdownMenuItem<String>(
            value: place,
            child: Text(place, style: const TextStyle(fontSize: 17)),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

class SurveyPage extends StatelessWidget {
  const SurveyPage({
    super.key,
    required this.surveys,
    required this.network,
    required this.onSurveysChanged,
    required this.onRefreshNetwork,
    required this.onShowScore,
  });

  final List<Survey> surveys;
  final CurrentNetwork? network;
  final void Function(List<Survey>) onSurveysChanged;
  final Future<void> Function() onRefreshNetwork;
  final void Function(NetworkScore) onShowScore;

  void _upsert(Survey survey) {
    final next = [...surveys];
    final i = next.indexWhere((s) => s.id == survey.id);
    if (i >= 0) {
      next[i] = survey;
    } else {
      next.insert(0, survey);
    }
    next.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    onSurveysChanged(next);
  }

  Future<void> _open(BuildContext context, Survey survey) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SurveyDetailPage(
          survey: survey,
          network: network,
          onChanged: _upsert,
          onRefreshNetwork: onRefreshNetwork,
          onShowScore: onShowScore,
        ),
      ),
    );
  }

  Future<void> _newSurvey(BuildContext context) async {
    final created = await showDialog<Survey>(
      context: context,
      builder: (_) => const _SurveyFormDialog(),
    );
    if (created == null || !context.mounted) return;
    _upsert(created);
    await _open(context, created);
  }

  Future<void> _delete(BuildContext context, Survey survey) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Usunąć pomiar?'),
        content: Text(
          'Pomiar „${survey.title}” z ${formatDateTime(survey.createdAt)} '
          'i jego ${survey.points.length} odczytów zniknie z telefonu. '
          'Tej operacji nie da się cofnąć.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Usuń'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    onSurveysChanged(surveys.where((s) => s.id != survey.id).toList());
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
      children: [
        const HelpHeader(
          title: 'Pomiar zasięgu',
          helpTitle: 'Jak działa pomiar zasięgu',
          helpText:
              'Radar zasięgu: trzymasz telefon i widzisz bieżący odczyt '
              'na żywo. W miejscu, które chcesz zapisać, dotknij '
              '„Zapisz odczyt” i dopisz komentarz, np. „salon przy TV”. '
              'Mapka pomieszczeń jest opcjonalna: prostokąty można '
              'przesuwać, poszerzać, zwężać i dokładac narożniki. '
              'Ocena zasięgu '
              'i martwe strefy powstają z zapisanych odczytów; poniżej '
              '-75 dBm to martwa strefa. Na iPhonie system nie udostępnia '
              'dBm, więc radar pokazuje jakość połączenia. Dane zostają '
              'tylko na telefonie.',
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () => _newSurvey(context),
          icon: const Icon(Icons.add),
          label: const Text('Nowy pomiar'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(58),
            backgroundColor: _cyan,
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
        const SizedBox(height: 16),
        const Text(
          'Historia pomiarów',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (surveys.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Brak pomiarów. Dotknij „Nowy pomiar”.',
                style: TextStyle(color: _muted),
              ),
            ),
          )
        else
          for (final survey in surveys) ...[
            _SurveyHistoryTile(
              survey: survey,
              onTap: () => _open(context, survey),
              onDelete: () => _delete(context, survey),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

class _SurveyHistoryTile extends StatelessWidget {
  const _SurveyHistoryTile({
    required this.survey,
    required this.onTap,
    required this.onDelete,
  });

  final Survey survey;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final coverage = coverageFromPoints(survey.points);
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: onTap,
        title: Text(
          survey.title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          '${formatDateTime(survey.createdAt)}'
          '${survey.address.trim().isEmpty ? '' : ' · ${survey.address}'}\n'
          'Odczytów: ${survey.points.length}'
          '${survey.ssid != null ? ' · sieć ${survey.ssid}' : ''}'
          '${coverage != null ? ' · zasięg ${coverage.score}/100' : ' · brak odczytów zasięgu'}',
          style: const TextStyle(color: _muted),
        ),
        isThreeLine: true,
        trailing: IconButton(
          tooltip: 'Usuń pomiar',
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline, color: _orange),
        ),
      ),
    );
  }
}

/// Formularz nowego pomiaru / edycji danych pomiaru.
class _SurveyFormDialog extends StatefulWidget {
  const _SurveyFormDialog({this.existing});

  final Survey? existing;

  @override
  State<_SurveyFormDialog> createState() => _SurveyFormDialogState();
}

class _SurveyFormDialogState extends State<_SurveyFormDialog> {
  late final _client = TextEditingController(
    text: widget.existing?.client ?? '',
  );
  late final _address = TextEditingController(
    text: widget.existing?.address ?? '',
  );
  late final _note = TextEditingController(text: widget.existing?.note ?? '');

  @override
  void dispose() {
    _client.dispose();
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final existing = widget.existing;
    if (existing != null) {
      existing
        ..client = _client.text.trim()
        ..address = _address.text.trim()
        ..note = _note.text.trim();
      Navigator.pop(context, existing);
      return;
    }
    final now = DateTime.now();
    Navigator.pop(
      context,
      Survey(
        id: _newId(),
        client: _client.text.trim(),
        address: _address.text.trim(),
        note: _note.text.trim(),
        createdAt: now,
        planKind: PlanKind.list,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    return AlertDialog(
      title: Text(isNew ? 'Nowy pomiar' : 'Dane pomiaru'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _client,
              decoration: const InputDecoration(
                labelText: 'Klient / obiekt (opcjonalnie)',
                hintText: 'np. Kowalski, dom jednorodzinny',
              ),
            ),
            TextField(
              controller: _address,
              decoration: const InputDecoration(
                labelText: 'Adres (opcjonalnie)',
              ),
            ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                labelText: 'Notatka (opcjonalnie)',
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 8),
            const Text(
              'Dane pomiaru zostają tylko na tym telefonie.',
              style: TextStyle(color: _muted, fontSize: 13),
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
          child: Text(isNew ? 'Rozpocznij pomiar' : 'Zapisz'),
        ),
      ],
    );
  }
}

/// Dialog nazwy pomieszczenia: lista rozwijalna typowych
/// pomieszczeń albo własna nazwa. Kontrolery żyją i umierają razem
/// z dialogiem, więc animacja zamykania nie używa zwolnionego pola.
class _RoomNameDialog extends StatefulWidget {
  const _RoomNameDialog({required this.title, this.initial = ''});
  final String title;
  final String initial;
  @override
  State<_RoomNameDialog> createState() => _RoomNameDialogState();
}

class _RoomNameDialogState extends State<_RoomNameDialog> {
  late String? _selected = placeOptions.contains(widget.initial)
      ? widget.initial
      : null;
  late final _controller = TextEditingController(
    text: _selected == null ? widget.initial : '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final own = _controller.text.trim();
    Navigator.pop(context, own.isNotEmpty ? own : (_selected ?? ''));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _PlaceDropdown(
              value: _selected,
              onChanged: (value) => setState(() => _selected = value),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _controller,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: 'Własna nazwa (opcjonalnie)',
                hintText: 'np. Pokój dzienny',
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
        FilledButton(onPressed: _submit, child: const Text('Zapisz')),
      ],
    );
  }
}

/// Szczegóły punktu pomiarowego z notatką. Kontroler notatki należy
/// do dialogu, zwracana jest akcja i treść notatki.
class _PointDetailDialog extends StatefulWidget {
  const _PointDetailDialog({required this.point, this.rooms = const []});
  final MeasurePoint point;

  /// Narysowane pomieszczenia, do których można przypisać odczyt.
  final List<Room> rooms;
  @override
  State<_PointDetailDialog> createState() => _PointDetailDialogState();
}

class _PointDetailDialogState extends State<_PointDetailDialog> {
  late final _split = splitPlaceComment(widget.point.note);
  late String? _place = _split.place;
  late String? _roomId = widget.point.roomId;
  late final _noteController = TextEditingController(text: _split.comment);

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.point;
    return AlertDialog(
      title: Text(p.placeLabel),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Czas: ${formatDateTime(p.time)}'),
            Text('Źródło danych: ${p.source.label}'),
            if (p.ssid != null) Text('Sieć: ${p.ssid}'),
            if (p.bssid != null) Text('BSSID: ${p.bssid}'),
            Text(
              p.rssiDbm != null
                  ? 'Siła sygnału: ${p.rssiDbm} dBm '
                        '(${rssiClassLabel(rssiClass(p.rssiDbm!))})'
                  : 'Siła sygnału: niedostępna na tej platformie',
            ),
            if (p.band != null) Text('Pasmo: ${p.band}'),
            if (p.channel != null) Text('Kanał: ${p.channel}'),
            if (p.linkSpeedMbps != null)
              Text('Prędkość łącza: ${p.linkSpeedMbps} Mb/s'),
            if (p.pingMs != null)
              Text('Ping do bramy: ${p.pingMs!.toStringAsFixed(0)} ms'),
            if (p.jitterMs != null)
              Text('Jitter: ${p.jitterMs!.toStringAsFixed(0)} ms'),
            if (p.lossPercent != null)
              Text('Utrata pakietów: ${p.lossPercent!.toStringAsFixed(0)}%'),
            if (p.gateway != null) Text('Brama: ${p.gateway}'),
            if (p.dnsServers.isNotEmpty)
              Text('DNS: ${p.dnsServers.join(', ')}'),
            if (p.security != null) Text('Zabezpieczenia: ${p.security}'),
            if (widget.rooms.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                key: ValueKey<String?>(_roomId),
                initialValue: _roomId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Pomieszczenie na mapce',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Bez przypisania do mapki'),
                  ),
                  for (final room in widget.rooms)
                    DropdownMenuItem<String?>(
                      value: room.id,
                      child: Text(room.name),
                    ),
                ],
                onChanged: (value) => setState(() => _roomId = value),
              ),
            ],
            const SizedBox(height: 12),
            _PlaceDropdown(
              value: _place,
              onChanged: (value) => setState(() => _place = value),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteController,
              decoration: const InputDecoration(
                labelText: 'Własny komentarz (opcjonalnie)',
                hintText: 'np. za ścianą',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, (
            action: 'delete',
            note: '',
            roomId: null,
          )),
          child: const Text('Usuń odczyt'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Zamknij'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            action: 'save',
            note: combinePlaceComment(_place, _noteController.text) ?? '',
            roomId: _roomId,
          )),
          child: const Text('Zapisz komentarz'),
        ),
      ],
    );
  }
}

enum _PlanMode { point, room }

class SurveyDetailPage extends StatefulWidget {
  const SurveyDetailPage({
    super.key,
    required this.survey,
    required this.network,
    required this.onChanged,
    required this.onRefreshNetwork,
    required this.onShowScore,
  });

  final Survey survey;
  final CurrentNetwork? network;
  final void Function(Survey) onChanged;
  final Future<void> Function() onRefreshNetwork;
  final void Function(NetworkScore) onShowScore;

  @override
  State<SurveyDetailPage> createState() => _SurveyDetailPageState();
}

class _SurveyDetailPageState extends State<SurveyDetailPage> {
  final _service = NetworkService();
  CurrentNetwork? _current;
  bool _measuring = false;
  bool _scanning = false;
  String? _scanMessage;
  _PlanMode _mode = _PlanMode.point;
  bool _showHeat = true;
  String? _nodeFilterBssid;
  Timer? _radarTimer;
  bool _liveBusy = false;
  DateTime? _lastLiveAt;
  final _commentController = TextEditingController();
  String? _selectedPlace;

  Survey get survey => widget.survey;

  @override
  void initState() {
    super.initState();
    _current = widget.network;
    _refreshCurrent();
    // Radar na żywo: próba odświeżenia co sekundę; gdy poprzedni odczyt
    // jeszcze trwa (ping), kolejna próba jest pomijana.
    _radarTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _refreshCurrent(),
    );
  }

  @override
  void dispose() {
    _radarTimer?.cancel();
    _commentController.dispose();
    super.dispose();
  }

  void _save() {
    survey.updatedAt = DateTime.now();
    widget.onChanged(survey);
    if (mounted) setState(() {});
  }

  Future<CurrentNetwork> _refreshCurrent() async {
    if (_liveBusy) return _current ?? const CurrentNetwork();
    _liveBusy = true;
    try {
      final net = await _service.fetch();
      if (mounted) {
        setState(() {
          _current = net;
          _lastLiveAt = DateTime.now();
        });
      }
      return net;
    } finally {
      _liveBusy = false;
    }
  }

  /// Jakość połączenia TCP, gdy system nie daje ping do bramy (iOS):
  /// 3 próby połączenia do serwera DNS, port 53.
  Future<({double? pingMs, double? jitterMs, double? lossPercent})> _tcpQuality(
    CurrentNetwork net,
  ) async {
    final host =
        net.gateway ??
        (net.dnsServers.isNotEmpty ? net.dnsServers.first : null);
    if (host == null) return (pingMs: null, jitterMs: null, lossPercent: null);
    final times = <double>[];
    var lost = 0;
    for (var i = 0; i < 3; i++) {
      final watch = Stopwatch()..start();
      try {
        final socket = await Socket.connect(
          host,
          53,
          timeout: const Duration(seconds: 1),
        );
        watch.stop();
        times.add(watch.elapsedMicroseconds / 1000);
        socket.destroy();
      } catch (_) {
        lost++;
      }
    }
    if (times.isEmpty) {
      return (pingMs: null, jitterMs: null, lossPercent: 100.0);
    }
    double? jitter;
    if (times.length > 1) {
      var sum = 0.0;
      for (var i = 1; i < times.length; i++) {
        sum += (times[i] - times[i - 1]).abs();
      }
      jitter = sum / (times.length - 1);
    }
    return (
      pingMs: times.reduce((a, b) => a + b) / times.length,
      jitterMs: jitter,
      lossPercent: lost * 100 / 3,
    );
  }

  Future<void> _addPoint({
    double? x,
    double? y,
    Room? room,
    String? comment,
  }) async {
    if (_measuring) return;
    setState(() => _measuring = true);
    try {
      // Radar odświeża co sekundę: świeży odczyt zapisujemy taki,
      // jaki monter widzi; starszy/bak odczytujemy od nowa.
      final fresh =
          _current != null &&
          _lastLiveAt != null &&
          DateTime.now().difference(_lastLiveAt!).inSeconds < 3;
      final net = fresh ? _current! : await _refreshCurrent();
      var pingMs = net.pingMs;
      var jitterMs = net.jitterMs;
      var lossPercent = net.lossPercent;
      if (pingMs == null && Platform.isIOS) {
        final q = await _tcpQuality(net);
        pingMs = q.pingMs;
        jitterMs = q.jitterMs;
        lossPercent = q.lossPercent;
      }
      final measured = net.rssiDbm != null || pingMs != null;
      final place = (comment?.trim().isNotEmpty ?? false)
          ? comment!.trim()
          : room?.name;
      final point = MeasurePoint(
        id: _newId(),
        time: DateTime.now(),
        roomId: room?.id,
        roomName: room?.name ?? place,
        x: x,
        y: y,
        note: place,
        ssid: net.ssid,
        bssid: net.bssid,
        rssiDbm: net.rssiDbm,
        frequencyMhz: net.frequencyMhz,
        linkSpeedMbps: net.linkSpeedMbps,
        pingMs: pingMs,
        jitterMs: jitterMs,
        lossPercent: lossPercent,
        gateway: net.gateway,
        dnsServers: net.dnsServers,
        security: net.security,
        source: measured ? DataSource.measured : DataSource.unavailable,
      );
      survey.points.add(point);
      _save();
      unawaited(widget.onRefreshNetwork());
      if (!mounted) return;
      final where = place != null ? ' ($place)' : '';
      final value = net.rssiDbm != null
          ? '${net.rssiDbm} dBm'
          : pingMs != null
          ? 'ping ${pingMs.toStringAsFixed(0)} ms (RSSI niedostępne)'
          : 'brak odczytu — sprawdź połączenie z WiFi klienta';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Zapisano odczyt$where: $value')));
    } finally {
      if (mounted) setState(() => _measuring = false);
    }
  }

  /// Zapisuje odczyt dokładnie taki, jaki radar pokazuje teraz,
  /// z pomieszczeniem z listy rozwijalnej i własnym komentarzem.
  Future<void> _saveReading() async {
    final place = combinePlaceComment(_selectedPlace, _commentController.text);
    Room? drawnRoom;
    for (final room in survey.rooms) {
      if (room.hasShape && room.name == _selectedPlace) drawnRoom = room;
    }
    await _addPoint(
      room: drawnRoom,
      x: drawnRoom?.centerX,
      y: drawnRoom?.centerY,
      comment: place,
    );
    if (!mounted) return;
    _commentController.clear();
    _selectedPlace = null;
    setState(() {});
  }

  Future<String?> _askName(String title, {String initial = ''}) async {
    // Dialog jest osobnym StatefulWidgetem i sam zwalnia kontroler
    // w dispose(). Wcześniej kontroler był zwalniany zaraz po
    // powrocie z showDialog, gdy animacja zamykania dialogu jeszcze
    // używała pola tekstowego — to dawało czerwony ekran
    // „_dependents.isEmpty is not true” po wpisaniu nazwy pomieszczenia.
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _RoomNameDialog(title: title, initial: initial),
    );
    return (result == null || result.isEmpty) ? null : result;
  }

  void _replaceRoom(Room room, {bool save = true}) {
    final i = survey.rooms.indexWhere((r) => r.id == room.id);
    if (i < 0) return;
    survey.rooms[i] = room;
    if (save) {
      _save();
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<Room?> _addRoomFromRect(double x, double y, double w, double h) async {
    final name = await _askName('Nowe pomieszczenie');
    if (name == null) return null;
    final room = Room(id: _newId(), name: name, x: x, y: y, w: w, h: h);
    survey.rooms.add(room);
    survey.planKind = PlanKind.drawn;
    _save();
    return room;
  }

  /// Przycisk „Dodaj prostokąt”: prostokąt ląduje na środku mapki,
  /// potem monter przesuwa go i poszerza/zwęża uchwytami.
  Future<Room?> _addRectangleRoom() async {
    final name = await _askName('Nowe pomieszczenie');
    if (name == null) return null;
    final offset = (survey.rooms.length % 5) * 0.04;
    final room = Room(
      id: _newId(),
      name: name,
      x: 0.16 + offset,
      y: 0.18 + offset,
      w: 0.40,
      h: 0.34,
    );
    survey.rooms.add(room);
    survey.planKind = PlanKind.drawn;
    _save();
    return room;
  }

  Future<void> _addRoomFromList() async {
    final name = await _askName('Nowe pomieszczenie');
    if (name == null) return;
    survey.rooms.add(Room(id: _newId(), name: name));
    _save();
  }

  Future<void> _roomActions(Room room) async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(room.name),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'point'),
            child: const Text('Zapisz odczyt tutaj'),
          ),
          if (room.hasShape)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'addCorner'),
              child: const Text('Dodaj narożnik'),
            ),
          if (room.shapeVertices.length > 3)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'removeCorner'),
              child: const Text('Usuń ostatni narożnik'),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'rename'),
            child: const Text('Zmień nazwę'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'delete'),
            child: const Text('Usuń pomieszczenie'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'point':
        await _addPoint(
          room: room,
          x: room.hasShape ? room.centerX : null,
          y: room.hasShape ? room.centerY : null,
        );
      case 'addCorner':
        _replaceRoom(room.withVertexAddedOnLongestEdge());
      case 'removeCorner':
        _replaceRoom(room.withoutVertex(room.shapeVertices.length - 1));
      case 'rename':
        final name = await _askName('Zmień nazwę', initial: room.name);
        if (name == null) return;
        _replaceRoom(room.copyWith(name: name), save: false);
        for (var j = 0; j < survey.points.length; j++) {
          if (survey.points[j].roomId == room.id) {
            survey.points[j] = survey.points[j].copyWith(roomName: name);
          }
        }
        _save();
      case 'delete':
        survey.rooms.removeWhere((r) => r.id == room.id);
        _save();
    }
  }

  Future<void> _scanNearby() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _scanMessage = null;
    });
    final result = await _service.scanWifi();
    if (!mounted) return;
    setState(() => _scanning = false);
    if (result.networks.isNotEmpty) {
      survey.nearby = result.networks;
      survey.nearbyScannedAt = DateTime.now();
      _save();
    }
    setState(() {
      _scanMessage = !result.wifiEnabled
          ? 'WiFi jest wyłączone — włącz je i spróbuj ponownie.'
          : !result.locationGranted
          ? 'Android wymaga zgody na lokalizację do skanu sieci WiFi. '
                'Zezwól w oknie systemowym (i włącz lokalizację w telefonie), '
                'potem skanuj ponownie.'
          : result.error ??
                (result.networks.isEmpty
                    ? 'Skan nie zwrócił sieci. Sprawdź, czy lokalizacja w telefonie '
                          'jest włączona — bez niej Android ukrywa wyniki skanu.'
                    : result.throttled
                    ? 'Android ogranicza częstość skanów, więc wyniki mogą pochodzić '
                          'z cache systemu. Odczekaj chwilę przed kolejnym skanem.'
                    : null);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _navy,
        title: Text(survey.title),
        actions: [
          IconButton(
            tooltip: 'Dane pomiaru',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final edited = await showDialog<Survey>(
                context: context,
                builder: (_) => _SurveyFormDialog(existing: survey),
              );
              if (edited != null) _save();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          Text(
            '${formatDateTime(survey.createdAt)}'
            '${survey.address.trim().isEmpty ? '' : ' · ${survey.address}'}',
            style: const TextStyle(color: _muted),
          ),
          if (survey.note.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(survey.note, style: const TextStyle(color: _muted)),
            ),
          const SizedBox(height: 12),
          _currentReadingCard(),
          const SizedBox(height: 14),
          _summarySection(),
          const SizedBox(height: 14),
          _pointsSection(),
          const SizedBox(height: 14),
          _scoreSection(),
          const SizedBox(height: 14),
          _optionalSection(),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      title,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
    ),
  );

  /// Radar zasięgu na żywo: duży odczyt, pasek, komentarz miejsca
  /// i duży przycisk zapisu wygodny w terenie.
  Widget _currentReadingCard() {
    final net = _current;
    final rssi = net?.rssiDbm;
    final quality = qualityScore(
      pingMs: net?.pingMs,
      jitterMs: net?.jitterMs,
      lossPercent: net?.lossPercent,
    );
    String two(int v) => v.toString().padLeft(2, '0');
    final liveAt = _lastLiveAt;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const HelpHeader(
              title: 'Radar zasięgu',
              fontSize: 19,
              helpTitle: 'Radar zasięgu',
              helpText:
                  'Odczyt odświeża się co około sekundę. Im bliżej zera '
                  'dBm, tym lepiej: od -60 dBm dobry zasięg, -61 do -75 '
                  'średni, poniżej -75 martwa strefa. Pasek pokazuje '
                  'skalę od -90 (pusty) do -30 dBm (pełny). W miejscu, '
                  'które chcesz zapisać, dotknij „Zapisz odczyt”. '
                  'Pomieszczenie wybierz z listy rozwijalnej, a własny '
                  'komentarz możesz dopisać przed zapisem albo '
                  'dodać później, dotykając odczyt na liście. Na '
                  'iPhonie system nie udostępnia dBm, pasma ani kanału, '
                  'więc radar pokazuje jakość połączenia z ping/jitter/'
                  'utraty. BSSID pokazuje węzeł/pasmo, z którym połączony '
                  'jest telefon.',
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 11,
                  color: _liveBusy ? _yellow : _green,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${net?.ssid ?? 'Nie odczytano nazwy sieci'}'
                    '${liveAt != null ? ' · na żywo ${two(liveAt.hour)}:${two(liveAt.minute)}:${two(liveAt.second)}' : ''}',
                    style: const TextStyle(color: _muted, fontSize: 15),
                  ),
                ),
                IconButton(
                  tooltip: 'Odczytaj sieć ponownie',
                  onPressed: _measuring ? null : _refreshCurrent,
                  icon: const Icon(Icons.refresh, color: _cyan),
                ),
              ],
            ),
            if (!Platform.isIOS && rssi != null) ...[
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$rssi ',
                      style: TextStyle(
                        color: rssiColor(rssi),
                        fontSize: 68,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                      ),
                    ),
                    TextSpan(
                      text: 'dBm\n${signalQualityLabel(rssi)}',
                      style: TextStyle(
                        color: rssiColor(rssi),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: signalBarFraction(rssi),
                  minHeight: 16,
                  backgroundColor: _navyBorder,
                  valueColor: AlwaysStoppedAnimation(rssiColor(rssi)),
                ),
              ),
              const SizedBox(height: 4),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('-90', style: TextStyle(color: _muted, fontSize: 12)),
                  Text(
                    'siła sygnału · zmierzone',
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                  Text('-30', style: TextStyle(color: _muted, fontSize: 12)),
                ],
              ),
            ] else if (Platform.isIOS) ...[
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: net?.pingMs != null
                          ? '${net!.pingMs!.toStringAsFixed(0)} '
                          : '— ',
                      style: const TextStyle(
                        color: _cyan,
                        fontSize: 68,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                      ),
                    ),
                    TextSpan(
                      text:
                          'ms ping\n${quality != null ? 'jakość połączenia $quality/100' : 'jakość połączenia'}',
                      style: const TextStyle(
                        color: _cyan,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const Text(
                'iOS nie udostępnia dBm — odczyt zapisze jakość '
                'połączenia, bez wymyślonej siły sygnału.',
                style: TextStyle(color: _orange),
              ),
            ] else
              const Text(
                'Siła sygnału niedostępna — sprawdź połączenie z WiFi '
                'klienta i zgodę na lokalizację.',
                style: TextStyle(color: _orange, fontSize: 17),
              ),
            const SizedBox(height: 10),
            Text(
              [
                if (net?.band != null) 'Pasmo ${net!.band}',
                if (net?.channel != null) 'kanał ${net!.channel}',
                if (net?.linkSpeedMbps != null) '${net!.linkSpeedMbps} Mb/s',
                if (net?.bssid != null)
                  'węzeł/BSSID ${bssidSuffix(net!.bssid!)}',
              ].join(' · '),
              style: const TextStyle(color: _muted, fontSize: 15),
            ),
            const SizedBox(height: 14),
            _PlaceDropdown(
              value: _selectedPlace,
              onChanged: (value) => setState(() => _selectedPlace = value),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _commentController,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Własny komentarz (opcjonalnie)',
                hintText: 'np. za ścianą',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _measuring ? null : _saveReading,
              icon: _measuring
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.bookmark_add_outlined, size: 26),
              label: Text(_measuring ? 'Zapisuję…' : 'Zapisz odczyt'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(68),
                backgroundColor: _green,
                foregroundColor: const Color(0xFF04263B),
                textStyle: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Mapka pomieszczeń/mesh/sąsiednie sieci: opcjonalne, schowane,
  /// nie są wymagane do pomiaru radarem.
  Widget _optionalSection() {
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        title: const Text(
          'Opcjonalnie: mapka, mesh i sąsiednie sieci',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: const Text(
          'Niepotrzebne do pomiaru radarem',
          style: TextStyle(color: _muted),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Jeden router')),
              ButtonSegment(value: true, label: Text('Sieć mesh (widok)')),
            ],
            selected: {survey.meshView},
            onSelectionChanged: (s) {
              survey.meshView = s.first;
              _save();
            },
          ),
          const SizedBox(height: 14),
          _planSection(),
          const SizedBox(height: 14),
          _heatAndWeakSection(),
          if (survey.meshView) ...[const SizedBox(height: 14), _meshSection()],
          const SizedBox(height: 14),
          _nearbySection(),
        ],
      ),
    );
  }

  Widget _planSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const HelpHeader(
          title: 'Mapka pomieszczeń',
          fontSize: 18,
          helpTitle: 'Mapka pomieszczeń',
          helpText:
              'Mapka jest opcjonalna, radar działa bez niej. '
              '„Dodaj prostokąt” stawia pomieszczenie na mapce; '
              'przeciągasz je palcem, a dużymi uchwytami narożników '
              'poszerzasz i zwężasz. „Dodaj narożnik” dokłada punkt '
              'na krawędzi zaznaczonego pomieszczenia — przeciągnij '
              'go, żeby uzyskać precyzyjny kształt, np. w literę L. '
              'Narożnik możesz też dodać, dotykając krawędzi '
              'zaznaczonego pomieszczenia, a usunąć przyciskiem '
              '„Usuń narożnik”. Kształt zamyka się sam. W trybie '
              '„Odczyt na mapce” dotknięcie mapki zapisuje odczyt '
              'w tym miejscu i przypisuje go do pomieszczenia. '
              'Zapisany odczyt przypiszesz też do pomieszczenia, '
              'dotykając go na liście odczytów. Najsłabsze miejsce '
              'ma czerwoną obwódkę na mapce.',
        ),
        const SizedBox(height: 8),
        SegmentedButton<PlanKind>(
          segments: const [
            ButtonSegment(value: PlanKind.drawn, label: Text('Rysunek')),
            ButtonSegment(value: PlanKind.list, label: Text('Lista')),
          ],
          selected: {survey.planKind},
          onSelectionChanged: (s) {
            survey.planKind = s.first;
            _save();
          },
        ),
        const SizedBox(height: 10),
        if (survey.planKind == PlanKind.list)
          _roomList()
        else ...[
          SegmentedButton<_PlanMode>(
            segments: const [
              ButtonSegment(
                value: _PlanMode.point,
                icon: Icon(Icons.place_outlined),
                label: Text('Odczyt na mapce'),
              ),
              ButtonSegment(
                value: _PlanMode.room,
                icon: Icon(Icons.crop_square),
                label: Text('Kształt pomieszczenia'),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 8),
          Text(
            _mode == _PlanMode.point
                ? 'Dotknij mapki tam, gdzie stoisz — odczyt zapisze się '
                      'w tym miejscu.'
                : 'Dodaj prostokąt, przeciągaj go i uchwyty narożników. '
                      'Dotknięcie krawędzi dokłada narożnik.',
            style: const TextStyle(color: _muted, fontSize: 13),
          ),
          const SizedBox(height: 8),
          _PlanCanvas(
            survey: survey,
            mode: _mode,
            showHeat: _showHeat,
            nodeFilterBssid: _nodeFilterBssid,
            onTapPoint: (x, y) {
              Room? room;
              for (final r in survey.rooms) {
                if (r.contains(x, y)) room = r;
              }
              _addPoint(x: x, y: y, room: room);
            },
            onNewRoomRect: _addRoomFromRect,
            onAddRectangle: _addRectangleRoom,
            onUpdateRoom: (room, save) => _replaceRoom(room, save: save),
            onDeleteRoom: (room) {
              survey.rooms.removeWhere((r) => r.id == room.id);
              _save();
            },
            onLongPressRoom: _roomActions,
          ),
          const SizedBox(height: 10),
          _roomList(),
        ],
      ],
    );
  }

  Widget _roomList() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (survey.rooms.isEmpty)
          const Text(
            'Brak pomieszczeń. Dodaj je, żeby wynik był per pokój.',
            style: TextStyle(color: _muted),
          )
        else
          for (final room in survey.rooms) ...[
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                title: Text(
                  room.name,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  '${roomResult(room.name, survey.points).label}'
                  '${room.hasShape ? ' · narożników: ${room.shapeVertices.length}' : ''}',
                  style: TextStyle(
                    color: rssiColor(
                      roomResult(room.name, survey.points).weakestDbm,
                    ),
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Zapisz odczyt tutaj',
                      onPressed: _measuring
                          ? null
                          : () => _addPoint(
                              room: room,
                              x: room.hasShape ? room.centerX : null,
                              y: room.hasShape ? room.centerY : null,
                            ),
                      icon: const Icon(
                        Icons.add_location_alt_outlined,
                        color: _cyan,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Opcje pomieszczenia',
                      onPressed: () => _roomActions(room),
                      icon: const Icon(Icons.more_vert, color: _muted),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        OutlinedButton.icon(
          onPressed: _addRoomFromList,
          icon: const Icon(Icons.add),
          label: const Text('Dodaj pomieszczenie'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
        ),
      ],
    );
  }

  Widget _heatAndWeakSection() {
    final positioned = survey.points
        .where((p) => p.hasPosition && p.rssiDbm != null)
        .length;
    final weakest = weakestPoints(survey.points);
    final dead = survey.points
        .where((p) => p.rssiDbm != null && p.rssiDbm! < deadRssiDbm)
        .toList();
    final recommendation = apRecommendation(survey.points);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Mapa cieplna i martwe strefy'),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            _legendDot(_green, 'dobry (≥ $goodRssiDbm dBm)'),
            _legendDot(_yellow, 'średni ($deadRssiDbm…$goodRssiDbm dBm)'),
            _legendDot(_red, 'martwa strefa (< $deadRssiDbm dBm)'),
          ],
        ),
        if (survey.planKind != PlanKind.list) ...[
          SwitchListTile(
            value: _showHeat,
            onChanged: (v) => setState(() => _showHeat = v),
            title: const Text('Pokaż mapę cieplną na mapce'),
            subtitle: Text(
              positioned == 0
                  ? 'Brak punktów z pozycją i RSSI — mapa pojawi się po '
                        'postawieniu odczytów na mapce.'
                  : positioned < 3
                  ? 'Mapa z $positioned pkt jest orientacyjna — dodaj więcej '
                        'punktów dla wiarygodnego obrazu.'
                  : 'Interpolacja IDW między punktami pomiarowymi; '
                        'kolor między punktami jest wnioskowany, nie zmierzony.',
            ),
            contentPadding: EdgeInsets.zero,
          ),
        ] else
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Przy liście pomieszczeń mapa cieplna nie ma mapki — wynik '
              'per pokój jest przy pomieszczeniach powyżej.',
              style: TextStyle(color: _muted),
            ),
          ),
        if (Platform.isIOS)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Na iPhonie mapa cieplna RSSI jest niedostępna systemowo; '
              'punkty pokazują jakość połączenia.',
              style: TextStyle(color: _orange),
            ),
          ),
        if (weakest.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text(
            'Najsłabsze punkty:',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          for (final p in weakest)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Icon(Icons.circle, size: 12, color: rssiColor(p.rssiDbm)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${p.roomName ?? 'Bez pomieszczenia'}: ${p.rssiDbm} dBm '
                      '(${rssiClassLabel(rssiClass(p.rssiDbm!))})',
                    ),
                  ),
                  Text(
                    formatDateTime(p.time),
                    style: const TextStyle(color: _muted, fontSize: 12),
                  ),
                ],
              ),
            ),
        ],
        if (dead.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Martwe strefy: ${dead.length} pkt poniżej $deadRssiDbm dBm'
              '${dead.map((p) => p.roomName).whereType<String>().toSet().isEmpty ? '' : ' (${dead.map((p) => p.roomName).whereType<String>().toSet().join(', ')})'}.',
              style: const TextStyle(color: _red, fontWeight: FontWeight.w700),
            ),
          ),
        if (recommendation != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0A2A1A),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _green),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Zalecenie (wnioskowane z punktów):',
                  style: TextStyle(color: _green, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(recommendation),
              ],
            ),
          ),
      ],
    );
  }

  Widget _legendDot(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle, size: 14, color: color),
      const SizedBox(width: 6),
      Text(label),
    ],
  );

  List<MeshNodeInfo> get _meshNodes => groupMeshNodes(
    ssid: _current?.ssid ?? survey.ssid,
    nearby: survey.nearby,
    points: survey.points,
  );

  Widget _meshSection() {
    final nodes = _meshNodes;
    final ssid = _current?.ssid ?? survey.ssid;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Sieć mesh — widok bez połączenia'),
        const Text(
          'Aplikacja nie łączy się z systemem mesh. Widok opiera się na '
          'BSSID tej samej nazwy sieci ze skanu i punktów. Kilka BSSID tej '
          'samej SSID nie dowodzi mesh — jeden router też ma osobne BSSID '
          'dla pasm 2,4/5/6 GHz. Bez połączenia z systemem mesh nie '
          'wiadomo, do którego węzła podłączone jest urządzenie klienta.',
          style: TextStyle(color: _muted),
        ),
        const SizedBox(height: 10),
        if (ssid == null)
          const Text(
            'Nie znamy nazwy sieci — połącz się z WiFi klienta i postaw '
            'punkt pomiarowy albo wykonaj skan sąsiednich sieci.',
            style: TextStyle(color: _orange),
          )
        else if (nodes.isEmpty)
          Text(
            'Brak BSSID sieci „$ssid” w skanie i punktach. '
            '${Platform.isIOS ? 'Na iPhonie skan jest niedostępny, więc węzły widać tylko z punktów pomiarowych.' : 'Wykonaj skan sąsiednich sieci poniżej.'}',
            style: const TextStyle(color: _orange),
          )
        else ...[
          if (nodes.length == 1)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Wykryto jeden BSSID tej sieci. To nie dowodzi braku mesh — '
                'pozostałe węzły mogą być poza zasięgiem skanu z tego miejsca.',
                style: TextStyle(color: _muted),
              ),
            ),
          for (var i = 0; i < nodes.length; i++) ...[
            _meshNodeCard(i + 1, nodes[i]),
            const SizedBox(height: 8),
          ],
          if (survey.planKind != PlanKind.list) ...[
            const Text(
              'Mapa cieplna:',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Cała sieć'),
                  selected: _nodeFilterBssid == null,
                  onSelected: (_) => setState(() => _nodeFilterBssid = null),
                ),
                for (var i = 0; i < nodes.length; i++)
                  ChoiceChip(
                    label: Text('Węzeł ${i + 1} ${nodes[i].suffix}'),
                    selected:
                        _nodeFilterBssid?.toLowerCase() ==
                        nodes[i].bssid.toLowerCase(),
                    onSelected: (_) =>
                        setState(() => _nodeFilterBssid = nodes[i].bssid),
                  ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Mapa osobnego węzła powstaje z punktów, w których telefon '
                'był połączony z tym BSSID. Brak punktów węzła = brak mapy, '
                'nie zerowy zasięg.',
                style: TextStyle(color: _muted, fontSize: 13),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _meshNodeCard(int index, MeshNodeInfo node) {
    final approved = survey.meshNodeRooms[node.bssid.toLowerCase()];
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.router, color: _cyan),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Węzeł $index · BSSID ${node.suffix}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (node.strongestRssiDbm != null)
                  Text(
                    '${node.strongestRssiDbm} dBm',
                    style: TextStyle(
                      color: rssiColor(node.strongestRssiDbm),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [
                if (node.bands.isNotEmpty) 'Pasma: ${node.bands.join(', ')}',
                if (node.channels.isNotEmpty)
                  'kanały: ${node.channels.join(', ')}',
                'punktów: ${node.pointCount}',
                if (node.seenInScan) 'widziany w skanie',
              ].join(' · '),
              style: const TextStyle(color: _muted),
            ),
            const SizedBox(height: 8),
            if (approved != null)
              Row(
                children: [
                  const Icon(Icons.check_circle, color: _green, size: 18),
                  const SizedBox(width: 6),
                  Expanded(child: Text('Pomieszczenie: $approved')),
                  TextButton(
                    onPressed: () {
                      survey.meshNodeRooms.remove(node.bssid.toLowerCase());
                      _save();
                    },
                    child: const Text('Cofnij'),
                  ),
                ],
              )
            else if (node.suggestedRoom != null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Propozycja pomieszczenia: ${node.suggestedRoom} '
                      '(najsilniejszy punkt tego BSSID, wnioskowane)',
                    ),
                  ),
                  FilledButton(
                    onPressed: () {
                      survey.meshNodeRooms[node.bssid.toLowerCase()] =
                          node.suggestedRoom!;
                      _save();
                    },
                    child: const Text('Zatwierdź'),
                  ),
                ],
              )
            else
              const Text(
                'Brak propozycji pomieszczenia — postaw punkt przy tym '
                'węźle albo wybierz pomieszczenie ręcznie.',
                style: TextStyle(color: _muted),
              ),
            if (survey.rooms.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () async {
                    final room = await showDialog<Room>(
                      context: context,
                      builder: (context) => SimpleDialog(
                        title: Text('Pomieszczenie węzła $index'),
                        children: [
                          for (final r in survey.rooms)
                            SimpleDialogOption(
                              onPressed: () => Navigator.pop(context, r),
                              child: Text(r.name),
                            ),
                        ],
                      ),
                    );
                    if (room == null) return;
                    survey.meshNodeRooms[node.bssid.toLowerCase()] = room.name;
                    _save();
                  },
                  icon: const Icon(Icons.meeting_room_outlined),
                  label: const Text('Wybierz pomieszczenie'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _nearbySection() {
    final ownSsid = _current?.ssid ?? survey.ssid;
    final ownFreq = _current?.frequencyMhz;
    final recommendation = recommendChannel(
      nearby: survey.nearby,
      ownSsid: ownSsid,
      ownFrequencyMhz: ownFreq,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Sąsiednie sieci i kanały'),
        if (Platform.isIOS)
          const Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Na iPhonie iOS nie pozwala aplikacji skanować sąsiednich '
                'sieci WiFi ani odczytywać ich kanałów i siły sygnału. '
                'Składnik kanałów jest niedostępny systemowo, a jego waga '
                'przechodzi na jakość połączenia. Pełną analizę kanałów '
                'wykonasz w wersji na Androida.',
                style: TextStyle(color: _muted),
              ),
            ),
          )
        else ...[
          FilledButton.icon(
            onPressed: _scanning ? null : _scanNearby,
            icon: _scanning
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.wifi_find),
            label: Text(_scanning ? 'Skanuję…' : 'Skanuj sąsiednie sieci'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Skan wymaga zgody na lokalizację i włączonej lokalizacji '
              'w telefonie (wymóg Androida). Android ogranicza też '
              'częstość skanów.',
              style: TextStyle(color: _muted, fontSize: 13),
            ),
          ),
          if (_scanMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _scanMessage!,
                style: const TextStyle(color: _orange),
              ),
            ),
          if (survey.nearby.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Znaleziono ${survey.nearby.length} sieci'
              '${survey.nearbyScannedAt != null ? ' · skan ${formatDateTime(survey.nearbyScannedAt!)}' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (recommendation != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF0A1E42),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _navyBorder),
                ),
                child: Text(recommendation.text),
              ),
            const SizedBox(height: 8),
            for (final n in survey.nearby)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.wifi, color: rssiColor(n.rssiDbm)),
                  title: Text(
                    '${n.ssid ?? '(sieć ukryta)'}'
                    '${ownSsid != null && n.ssid == ownSsid ? ' · sieć klienta' : ''}',
                    style: TextStyle(
                      fontWeight: ownSsid != null && n.ssid == ownSsid
                          ? FontWeight.w800
                          : FontWeight.normal,
                    ),
                  ),
                  subtitle: Text(
                    [
                      'BSSID ${bssidSuffix(n.bssid)}',
                      if (n.band != null) n.band!,
                      if (n.channel != null) 'kanał ${n.channel}',
                      if (n.channelWidthMhz != null) '${n.channelWidthMhz} MHz',
                      if (n.generation != null) n.generation!,
                      if (n.security != null) n.security!,
                    ].join(' · '),
                    style: const TextStyle(color: _muted),
                  ),
                  trailing: Text(
                    '${n.rssiDbm} dBm',
                    style: TextStyle(
                      color: rssiColor(n.rssiDbm),
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
          ],
        ],
      ],
    );
  }

  Widget _summarySection() {
    final summary = summarizeReadings(survey.points);
    final coverage = coverageFromPoints(survey.points);
    Widget line(String label, MeasurePoint? point, Color color) {
      if (point == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            Icon(Icons.circle, size: 12, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$label: ${point.placeLabel} · ${point.rssiDbm} dBm',
                style: const TextStyle(fontSize: 15),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Podsumowanie odczytów'),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: summary.isEmpty
                ? const Text(
                    'Brak odczytów. Przejdź w kolejne miejsce i dotknij '
                    '„Zapisz odczyt”.',
                    style: TextStyle(color: _muted),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Odczytów: ${summary.count}'
                        '${coverage != null ? ' · zasięg ${coverage.score}/100' : ''}',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      line(
                        'Najsilniejszy',
                        summary.strongest,
                        rssiColor(summary.strongest?.rssiDbm),
                      ),
                      line(
                        'Najsłabszy',
                        summary.weakest,
                        rssiColor(summary.weakest?.rssiDbm),
                      ),
                      if (summary.dead.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Martwe strefy (< $deadRssiDbm dBm): '
                            '${summary.dead.map((p) => '${p.placeLabel} ${p.rssiDbm} dBm').join(', ')}.',
                            style: const TextStyle(
                              color: _red,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      else if (summary.weakest != null)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'Brak martwych stref w zapisanych odczytach.',
                            style: TextStyle(color: _green),
                          ),
                        ),
                      if (apRecommendation(survey.points) != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            apRecommendation(survey.points)!,
                            style: const TextStyle(color: _muted),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _pointsSection() {
    final points = [...survey.points]..sort((a, b) => b.time.compareTo(a.time));
    final summary = summarizeReadings(survey.points);
    String two(int v) => v.toString().padLeft(2, '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Zapisane odczyty (${points.length})'),
        if (points.isEmpty)
          const Text(
            'Lista pojawi się po zapisaniu pierwszego odczytu radarem.',
            style: TextStyle(color: _muted),
          )
        else
          for (final p in points) ...[
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                onTap: () => _pointDetail(p),
                leading: Icon(Icons.place, color: rssiColor(p.rssiDbm)),
                title: Text(
                  '${p.placeLabel} · '
                  '${p.rssiDbm != null
                      ? '${p.rssiDbm} dBm'
                      : p.pingMs != null
                      ? 'ping ${p.pingMs!.toStringAsFixed(0)} ms'
                      : 'brak odczytu'}'
                  '${summary.strongest?.id == p.id ? ' · najsilniejszy' : ''}'
                  '${summary.weakest?.id == p.id && summary.strongest?.id != p.id ? ' · najsłabszy' : ''}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: rssiColor(p.rssiDbm),
                  ),
                ),
                subtitle: Text(
                  '${two(p.time.hour)}:${two(p.time.minute)}:${two(p.time.second)}'
                  ' · ${formatDateTime(p.time)} · ${p.source.label}'
                  '${p.band != null ? ' · ${p.band}' : ''}'
                  '${p.channel != null ? ' · kanał ${p.channel}' : ''}'
                  '${p.pingMs != null ? ' · ping ${p.pingMs!.toStringAsFixed(0)} ms' : ''}'
                  '${p.ssid != null ? '\n${p.ssid}' : ''}'
                  '${p.bssid != null ? ' · BSSID ${bssidSuffix(p.bssid!)}' : ''}',
                  style: const TextStyle(color: _muted),
                ),
                trailing: IconButton(
                  tooltip: 'Usuń odczyt',
                  onPressed: () {
                    survey.points.removeWhere((e) => e.id == p.id);
                    _save();
                  },
                  icon: const Icon(Icons.delete_outline, color: _orange),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Future<void> _pointDetail(MeasurePoint p) async {
    // Jak przy nazwie pomieszczenia: kontroler notatki należy do
    // dialogu (StatefulWidget), nie jest zwalniany w trakcie animacji
    // zamykania.
    final result =
        await showDialog<({String action, String note, String? roomId})>(
          context: context,
          builder: (_) => _PointDetailDialog(
            point: p,
            rooms: survey.rooms.where((r) => r.hasShape).toList(),
          ),
        );
    if (result == null || !mounted) return;
    if (result.action == 'delete') {
      survey.points.removeWhere((e) => e.id == p.id);
      _save();
    } else if (result.action == 'save') {
      final i = survey.points.indexWhere((e) => e.id == p.id);
      if (i >= 0) {
        Room? assigned;
        for (final room in survey.rooms) {
          if (room.id == result.roomId) assigned = room;
        }
        var updated = result.note.isEmpty
            ? p.copyWith(clearNote: true)
            : p.copyWith(note: result.note, roomName: result.note);
        updated = assigned == null
            ? updated.copyWith(clearRoom: true)
            : updated.copyWith(
                roomId: assigned.id,
                roomName: assigned.name,
                x: p.hasPosition ? p.x : assigned.centerX,
                y: p.hasPosition ? p.y : assigned.centerY,
              );
        survey.points[i] = updated;
        _save();
      }
    }
  }

  NetworkScore _buildScore() {
    final net = _current ?? widget.network;
    final coverage = coverageFromPoints(survey.points);
    final ownSsid = net?.ssid ?? survey.ssid;
    final channel = Platform.isIOS
        ? null
        : channelScore(
            nearby: survey.nearby,
            ownSsid: ownSsid,
            ownFrequencyMhz: net?.frequencyMhz,
          );
    final recommendation = recommendChannel(
      nearby: survey.nearby,
      ownSsid: ownSsid,
      ownFrequencyMhz: net?.frequencyMhz,
    );
    // Gdy bieżący odczyt nie ma bramy/DNS, użyj danych z ostatniego
    // punktu pomiarowego (test bramy/DNS z czasu pomiaru).
    final lastPoint = survey.points.isEmpty ? null : survey.points.last;
    final effective = CurrentNetwork(
      ssid: net?.ssid ?? lastPoint?.ssid,
      bssid: net?.bssid ?? lastPoint?.bssid,
      rssiDbm: net?.rssiDbm,
      frequencyMhz: net?.frequencyMhz ?? lastPoint?.frequencyMhz,
      linkSpeedMbps: net?.linkSpeedMbps,
      security: net?.security ?? lastPoint?.security,
      gateway: net?.gateway ?? lastPoint?.gateway,
      dnsServers: (net?.dnsServers.isNotEmpty ?? false)
          ? net!.dnsServers
          : (lastPoint?.dnsServers ?? const []),
      pingMs: net?.pingMs ?? lastPoint?.pingMs,
      jitterMs: net?.jitterMs ?? lastPoint?.jitterMs,
      lossPercent: net?.lossPercent ?? lastPoint?.lossPercent,
    );
    return effective.buildScore(
      coverageScore: coverage?.score,
      coverageDetail: coverage?.detail,
      coverageRecommendation: apRecommendation(survey.points),
      channelScoreValue: channel,
      channelDetail: channel == null
          ? null
          : 'Skan ${survey.nearby.length} sieci'
                '${survey.nearbyScannedAt != null ? ' z ${formatDateTime(survey.nearbyScannedAt!)}' : ''}; '
                'zakłócenia od sąsiadów na bieżącym kanale ocenione '
                'z siły i nakładania kanałów.',
      channelRecommendation: recommendation?.improves == true
          ? recommendation!.text
          : null,
    );
  }

  Widget _scoreSection() {
    final score = _buildScore();
    final coverage = score.components.firstWhere((c) => c.id == 'coverage');
    final gatewayDns = score.components.firstWhere((c) => c.id == 'gatewayDns');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Ocena sieci'),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (score.total != null)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${score.total}',
                          style: const TextStyle(
                            color: _green,
                            fontSize: 44,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextSpan(
                          text: '/100 · ${score.totalLabel}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  const Text(
                    'Ocena wstępna — bez liczby',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    coverage.score == null
                        ? 'Pełna ocena 0–100 powstanie po punktach zasięgu '
                              'i teście bramy/DNS. Dodaj punkty pomiarowe.'
                        : 'Brakuje testu bramy/DNS — połącz się z WiFi '
                              'klienta i odczytaj sieć ponownie.',
                    style: const TextStyle(color: _muted),
                  ),
                ],
                const SizedBox(height: 10),
                _scoreRow(
                  'Zasięg z odczytów (35%)',
                  coverage.score,
                  coverage.detail,
                ),
                _scoreRow(
                  'Brama, DNS i internet (15%)',
                  gatewayDns.score,
                  gatewayDns.detail,
                ),
                if (!Platform.isIOS)
                  _scoreRow(
                    'Zakłócenia i kanał (10%)',
                    score.components.firstWhere((c) => c.id == 'channel').score,
                    survey.nearby.isEmpty
                        ? 'Brak skanu sąsiednich sieci — składnik bez '
                              'pomiaru, nie obniża wyniku po cichu.'
                        : 'Po skanie sąsiednich sieci (wnioskowane).',
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => widget.onShowScore(score),
                  icon: const Icon(Icons.assessment_outlined),
                  label: const Text('Szczegóły oceny'),
                  style: OutlinedButton.styleFrom(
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

  Widget _scoreRow(String label, int? value, String? detail) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (detail != null)
                  Text(detail, style: const TextStyle(color: _muted)),
              ],
            ),
          ),
          Text(
            value == null ? 'brak pomiaru' : '$value/100',
            style: TextStyle(
              color: value == null ? _orange : _green,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }
}

/// Mapka pomieszczeń: siatka, prostokąty z dokładanymi narożnikami,
/// odczyty i mapa cieplna IDW. Współrzędne 0..1. Bez zdjęcia planu.
class _PlanCanvas extends StatefulWidget {
  const _PlanCanvas({
    required this.survey,
    required this.mode,
    required this.showHeat,
    required this.nodeFilterBssid,
    required this.onTapPoint,
    required this.onNewRoomRect,
    required this.onAddRectangle,
    required this.onUpdateRoom,
    required this.onDeleteRoom,
    required this.onLongPressRoom,
  });

  final Survey survey;
  final _PlanMode mode;
  final bool showHeat;
  final String? nodeFilterBssid;
  final void Function(double x, double y) onTapPoint;
  final Future<Room?> Function(double x, double y, double w, double h)
  onNewRoomRect;
  final Future<Room?> Function() onAddRectangle;
  final void Function(Room room, bool save) onUpdateRoom;
  final void Function(Room room) onDeleteRoom;
  final void Function(Room room) onLongPressRoom;

  @override
  State<_PlanCanvas> createState() => _PlanCanvasState();
}

class _PlanCanvasState extends State<_PlanCanvas> {
  Offset? _dragStart;
  Offset? _dragCurrent;
  Room? _movingRoom;
  Room? _vertexRoom;
  int? _vertexIndex;
  String? _selectedRoomId;
  int? _selectedVertex;

  Room? get _selectedRoom {
    for (final room in widget.survey.rooms) {
      if (room.id == _selectedRoomId && room.hasShape) return room;
    }
    return null;
  }

  Offset _normalized(Offset local, Size size) => Offset(
    (local.dx / size.width).clamp(0, 1).toDouble(),
    (local.dy / size.height).clamp(0, 1).toDouble(),
  );

  Room? _roomAt(Offset p) {
    Room? found;
    for (final r in widget.survey.rooms) {
      if (r.contains(p.dx, p.dy)) found = r;
    }
    return found;
  }

  /// Najbliższy narożnik w zasięgu palca (duże uchwyty, ok. 34 px).
  ({Room room, int index})? _vertexAt(Offset p, Size size) {
    ({Room room, int index})? best;
    var bestDist = 34.0;
    final rooms = [
      ?_selectedRoom,
      ...widget.survey.rooms.where((r) => r.id != _selectedRoomId),
    ];
    for (final room in rooms) {
      final pts = room.shapeVertices;
      for (var i = 0; i < pts.length; i++) {
        final dx = (pts[i].x - p.dx) * size.width;
        final dy = (pts[i].y - p.dy) * size.height;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist < bestDist) {
          bestDist = dist;
          best = (room: room, index: i);
        }
      }
    }
    return best;
  }

  /// Czy dotknięcie jest przy krawędzi zaznaczonego pomieszczenia
  /// (wtedy dokłada narożnik w tym miejscu krawędzi).
  bool _nearSelectedEdge(Offset p, Size size) {
    final room = _selectedRoom;
    if (room == null) return false;
    final pts = room.shapeVertices;
    for (var i = 0; i < pts.length; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      final ax = a.x * size.width, ay = a.y * size.height;
      final bx = b.x * size.width, by = b.y * size.height;
      final px = p.dx * size.width, py = p.dy * size.height;
      final dx = bx - ax, dy = by - ay;
      final lenSq = dx * dx + dy * dy;
      final t = lenSq == 0
          ? 0.0
          : (((px - ax) * dx + (py - ay) * dy) / lenSq)
                .clamp(0.0, 1.0)
                .toDouble();
      final qx = ax + dx * t, qy = ay + dy * t;
      if (math.sqrt((px - qx) * (px - qx) + (py - qy) * (py - qy)) < 26) {
        return true;
      }
    }
    return false;
  }

  Future<void> _addRectangle() async {
    final room = await widget.onAddRectangle();
    if (!mounted || room == null) return;
    setState(() {
      _selectedRoomId = room.id;
      _selectedVertex = null;
    });
  }

  void _addCorner() {
    final room = _selectedRoom;
    if (room == null) return;
    final updated = room.withVertexAddedOnLongestEdge();
    widget.onUpdateRoom(updated, true);
    setState(() => _selectedVertex = updated.shapeVertices.length - 1);
  }

  void _removeCorner() {
    final room = _selectedRoom;
    if (room == null || room.shapeVertices.length <= 3) return;
    final index =
        (_selectedVertex != null &&
            _selectedVertex! < room.shapeVertices.length)
        ? _selectedVertex!
        : room.shapeVertices.length - 1;
    widget.onUpdateRoom(room.withoutVertex(index), true);
    setState(() => _selectedVertex = null);
  }

  @override
  Widget build(BuildContext context) {
    final survey = widget.survey;
    final selected = _selectedRoom;
    final heatPoints = widget.nodeFilterBssid == null
        ? survey.points
        : survey.points
              .where(
                (p) =>
                    p.bssid?.toLowerCase() ==
                    widget.nodeFilterBssid!.toLowerCase(),
              )
              .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 4 / 3,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              Rect? preview;
              if (_dragStart != null &&
                  _dragCurrent != null &&
                  _movingRoom == null &&
                  _vertexRoom == null) {
                preview = Rect.fromPoints(_dragStart!, _dragCurrent!);
              }
              return Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF0A1E42),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _navyBorder),
                ),
                clipBehavior: Clip.antiAlias,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) {
                    final p = _normalized(details.localPosition, size);
                    if (widget.mode == _PlanMode.point) {
                      widget.onTapPoint(p.dx, p.dy);
                      return;
                    }
                    final vertex = _vertexAt(p, size);
                    if (vertex != null) {
                      setState(() {
                        _selectedRoomId = vertex.room.id;
                        _selectedVertex = vertex.index;
                      });
                      return;
                    }
                    if (_nearSelectedEdge(p, size) && selected != null) {
                      final updated = selected.withVertexAddedAt(p.dx, p.dy);
                      widget.onUpdateRoom(updated, true);
                      setState(() {
                        _selectedVertex = updated.shapeVertices.length - 1;
                      });
                      return;
                    }
                    final room = _roomAt(p);
                    setState(() {
                      _selectedRoomId = room?.id;
                      _selectedVertex = null;
                    });
                  },
                  onLongPressStart: (details) {
                    final p = _normalized(details.localPosition, size);
                    final room = _roomAt(p);
                    if (room != null) {
                      setState(() => _selectedRoomId = room.id);
                      widget.onLongPressRoom(room);
                    }
                  },
                  onPanStart: widget.mode == _PlanMode.room
                      ? (details) {
                          final p = _normalized(details.localPosition, size);
                          final vertex = _vertexAt(p, size);
                          setState(() {
                            _dragStart = p;
                            _dragCurrent = p;
                            if (vertex != null) {
                              _vertexRoom = vertex.room;
                              _vertexIndex = vertex.index;
                              _selectedRoomId = vertex.room.id;
                              _selectedVertex = vertex.index;
                              _movingRoom = null;
                            } else {
                              _vertexRoom = null;
                              _vertexIndex = null;
                              _movingRoom = _roomAt(p);
                              if (_movingRoom != null) {
                                _selectedRoomId = _movingRoom!.id;
                                _selectedVertex = null;
                              }
                            }
                          });
                        }
                      : null,
                  onPanUpdate: widget.mode == _PlanMode.room
                      ? (details) {
                          final p = _normalized(details.localPosition, size);
                          setState(() => _dragCurrent = p);
                          final vertexRoom = _vertexRoom;
                          if (vertexRoom != null && _vertexIndex != null) {
                            // Poszerzanie/zwężanie uchwytem narożnika.
                            widget.onUpdateRoom(
                              vertexRoom.withVertexMoved(
                                _vertexIndex!,
                                p.dx,
                                p.dy,
                              ),
                              false,
                            );
                            return;
                          }
                          final room = _movingRoom;
                          final start = _dragStart;
                          if (room != null && start != null) {
                            widget.onUpdateRoom(
                              room.movedBy(p.dx - start.dx, p.dy - start.dy),
                              false,
                            );
                          }
                        }
                      : null,
                  onPanEnd: widget.mode == _PlanMode.room
                      ? (_) async {
                          final start = _dragStart;
                          final end = _dragCurrent;
                          final wasEditing =
                              _movingRoom != null || _vertexRoom != null;
                          final editedId = _vertexRoom?.id ?? _movingRoom?.id;
                          setState(() {
                            _dragStart = null;
                            _dragCurrent = null;
                            _movingRoom = null;
                            _vertexRoom = null;
                            _vertexIndex = null;
                          });
                          if (wasEditing) {
                            for (final room in widget.survey.rooms) {
                              if (room.id == editedId) {
                                widget.onUpdateRoom(room, true);
                              }
                            }
                            return;
                          }
                          if (start == null || end == null) return;
                          final rect = Rect.fromPoints(start, end);
                          if (rect.width < 0.05 || rect.height < 0.05) {
                            return;
                          }
                          final room = await widget.onNewRoomRect(
                            rect.left,
                            rect.top,
                            rect.width,
                            rect.height,
                          );
                          if (!mounted || room == null) return;
                          setState(() {
                            _selectedRoomId = room.id;
                            _selectedVertex = null;
                          });
                        }
                      : null,
                  child: CustomPaint(
                    painter: _PlanPainter(
                      survey: survey,
                      heatPoints: heatPoints,
                      showHeat: widget.showHeat,
                      previewRect: preview,
                      selectedRoomId: _selectedRoomId,
                      selectedVertex: _selectedVertex,
                    ),
                    size: size,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        if (selected != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Zaznaczone: ${selected.name} · '
              'narożników: ${selected.shapeVertices.length}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _addRectangle,
              icon: const Icon(Icons.crop_square),
              label: const Text('Dodaj prostokąt'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 52),
                backgroundColor: _cyan,
                foregroundColor: const Color(0xFF04263B),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: selected == null ? null : _addCorner,
              icon: const Icon(Icons.add_circle_outline),
              label: const Text('Dodaj narożnik'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
            ),
            OutlinedButton.icon(
              onPressed: selected == null || selected.shapeVertices.length <= 3
                  ? null
                  : _removeCorner,
              icon: const Icon(Icons.remove_circle_outline),
              label: const Text('Usuń narożnik'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
            ),
            OutlinedButton.icon(
              onPressed: selected == null
                  ? null
                  : () {
                      widget.onDeleteRoom(selected);
                      setState(() {
                        _selectedRoomId = null;
                        _selectedVertex = null;
                      });
                    },
              icon: const Icon(Icons.delete_outline, color: _orange),
              label: const Text('Usuń pomieszczenie'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
            ),
          ],
        ),
      ],
    );
  }
}

class _PlanPainter extends CustomPainter {
  const _PlanPainter({
    required this.survey,
    required this.heatPoints,
    required this.showHeat,
    required this.previewRect,
    required this.selectedRoomId,
    required this.selectedVertex,
  });

  final Survey survey;
  final List<MeasurePoint> heatPoints;
  final bool showHeat;
  final Rect? previewRect;
  final String? selectedRoomId;
  final int? selectedVertex;

  Color _heatColor(double rssi) {
    if (rssi >= goodRssiDbm) return _green;
    if (rssi >= deadRssiDbm) {
      final t = (rssi - deadRssiDbm) / (goodRssiDbm - deadRssiDbm);
      return Color.lerp(_yellow, _green, t)!;
    }
    final t = ((rssi + 90) / (deadRssiDbm + 90)).clamp(0, 1).toDouble();
    return Color.lerp(_red, _yellow, t)!;
  }

  List<MeasurePoint> _roomPoints(Room room) => survey.points
      .where((p) => p.roomId == room.id || p.roomName == room.name)
      .toList();

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(double x, double y) => Offset(x * size.width, y * size.height);

    final grid = Paint()
      ..color = _navyBorder.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    for (var i = 1; i < 12; i++) {
      canvas.drawLine(at(i / 12, 0), at(i / 12, 1), grid);
    }
    for (var i = 1; i < 9; i++) {
      canvas.drawLine(at(0, i / 9), at(1, i / 9), grid);
    }

    if (showHeat) {
      const cols = 48;
      const rows = 36;
      final cellW = size.width / cols;
      final cellH = size.height / rows;
      final paint = Paint();
      for (var cx = 0; cx < cols; cx++) {
        for (var cy = 0; cy < rows; cy++) {
          final value = idwRssi(
            heatPoints,
            (cx + 0.5) / cols,
            (cy + 0.5) / rows,
          );
          if (value == null) continue;
          paint.color = _heatColor(value).withValues(alpha: 0.45);
          canvas.drawRect(
            Rect.fromLTWH(cx * cellW, cy * cellH, cellW + 0.5, cellH + 0.5),
            paint,
          );
        }
      }
    }

    for (final room in survey.rooms.where((r) => r.hasShape)) {
      final pts = room.shapeVertices;
      final path = Path()
        ..moveTo(pts.first.x * size.width, pts.first.y * size.height);
      for (final v in pts.skip(1)) {
        path.lineTo(v.x * size.width, v.y * size.height);
      }
      path.close();
      final roomPoints = _roomPoints(room);
      final rssis = roomPoints.map((p) => p.rssiDbm).whereType<int>().toList();
      final weakest = rssis.isEmpty ? null : rssis.reduce(math.min);
      final fill = weakest == null ? _cyan : rssiColor(weakest);
      final isSelected = room.id == selectedRoomId;
      canvas.drawPath(path, Paint()..color = fill.withValues(alpha: 0.16));
      canvas.drawPath(
        path,
        Paint()
          ..color = isSelected ? Colors.white : _cyan
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? 3.5 : 2,
      );
      _drawLabel(
        canvas,
        weakest == null ? room.name : '${room.name} · $weakest dBm',
        at(room.left, room.top) + const Offset(6, 4),
        maxWidth: (room.right - room.left) * size.width - 12,
        bold: true,
      );
      if (isSelected) {
        // Środki krawędzi: miejsca dokładania narożnika.
        for (var i = 0; i < pts.length; i++) {
          final a = pts[i];
          final b = pts[(i + 1) % pts.length];
          final mid = at((a.x + b.x) / 2, (a.y + b.y) / 2);
          canvas.drawCircle(mid, 7, Paint()..color = _navy);
          canvas.drawCircle(
            mid,
            7,
            Paint()
              ..color = _green
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          );
          final plus = Paint()
            ..color = _green
            ..strokeWidth = 2;
          canvas.drawLine(
            mid + const Offset(-4, 0),
            mid + const Offset(4, 0),
            plus,
          );
          canvas.drawLine(
            mid + const Offset(0, -4),
            mid + const Offset(0, 4),
            plus,
          );
        }
        // Duże uchwyty narożników, wygodne na słabym telefonie.
        for (var i = 0; i < pts.length; i++) {
          final center = at(pts[i].x, pts[i].y);
          canvas.drawCircle(center, 14, Paint()..color = Colors.white);
          canvas.drawCircle(
            center,
            11,
            Paint()..color = i == selectedVertex ? _orange : _cyan,
          );
        }
      }
    }

    if (previewRect != null) {
      final rect = Rect.fromLTRB(
        previewRect!.left * size.width,
        previewRect!.top * size.height,
        previewRect!.right * size.width,
        previewRect!.bottom * size.height,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = _green
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    final summary = summarizeReadings(survey.points);
    final assignedCounts = <String, int>{};
    for (final p in survey.points) {
      Offset? center;
      if (p.hasPosition) {
        center = at(p.x!, p.y!);
      } else {
        Room? room;
        for (final r in survey.rooms) {
          if (r.hasShape && (p.roomId == r.id || p.roomName == r.name)) {
            room = r;
          }
        }
        if (room != null) {
          final n = assignedCounts[room.id] ?? 0;
          assignedCounts[room.id] = n + 1;
          center =
              at(room.centerX, room.centerY) +
              Offset((n % 3 - 1) * 24, (n ~/ 3) * 24);
        }
      }
      if (center == null) continue;
      if (summary.weakest?.id == p.id) {
        canvas.drawCircle(
          center,
          16,
          Paint()
            ..color = _red
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
      }
      canvas.drawCircle(center, 11, Paint()..color = const Color(0xFF06122B));
      canvas.drawCircle(center, 9, Paint()..color = rssiColor(p.rssiDbm));
      if (p.rssiDbm != null) {
        _drawLabel(
          canvas,
          '${p.rssiDbm}',
          center + const Offset(12, -8),
          color: Colors.white,
          bold: true,
          shadow: true,
        );
      }
    }
  }

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset offset, {
    double maxWidth = 160,
    Color color = Colors.white,
    bool bold = false,
    bool shadow = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: bold ? FontWeight.w800 : FontWeight.normal,
          shadows: shadow
              ? const [Shadow(color: Colors.black, blurRadius: 4)]
              : null,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth < 20 ? 20 : maxWidth);
    painter.paint(canvas, offset);
  }

  @override
  // Pomiar jest mutowany w miejscu (odczyty/kształty), więc zawsze
  // przerysowujemy przy przebudowie widoku.
  bool shouldRepaint(_PlanPainter old) => true;
}
