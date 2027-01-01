import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, MethodChannel;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'hardware_db.dart';
import 'hardware_db_update.dart';
import 'help_header.dart';
import 'user_db_transfer.dart';

const _navyCard = Color(0xFF0D2147);
const _navyBorder = Color(0xFF1D3A6E);
const _cyan = Color(0xFF22D3EE);
const _green = Color(0xFF22C55E);
const _muted = Color(0xFF9DB8D8);

/// Pliki przez system: udostępnianie pliku eksportu i wybór pliku
/// importu. Metody natywne Android/iOS; gdy system ich nie obsłuży,
/// eksport kopiuje JSON do schowka, a import przyjmuje wklejony JSON.
class FileTransfer {
  static const _channel = MethodChannel('pl.montersieci/network');

  static Future<bool> shareTextFile(String fileName, String content) async {
    try {
      final ok = await _channel.invokeMethod<bool>('shareTextFile', {
        'fileName': fileName,
        'content': content,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// Treść wybranego pliku, null = anulowano albo brak obsługi.
  static Future<String?> pickTextFile() async {
    try {
      return await _channel.invokeMethod<String>('pickTextFile');
    } catch (_) {
      return null;
    }
  }
}

/// Zakładka Ustawienia: baza sprzętu (Twoja baza na telefonie,
/// eksport/import pliku, wspólna baza z internetu) i dzielenie
/// specyfikacji przez propozycje do zatwierdzenia.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.active = false});

  /// true, gdy zakładka jest widoczna; wejście odświeża listę wpisów.
  final bool active;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Map<String, Map<String, String>> _proposals = {};
  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _load();
  }

  Future<void> _load() async {
    await loadUserHardwareDb();
    final proposals = await loadSharedDbProposals();
    if (mounted) setState(() => _proposals = proposals);
  }

  void _show(String message) {
    if (mounted) setState(() => _message = message);
  }

  Future<void> _export() async {
    if (userHardwareDb.isEmpty) {
      _show(
        'Twoja baza jest pusta. Dodaj model na ekranie Sprzęt '
        'przyciskiem „Dodaj do bazy danych”.',
      );
      return;
    }
    final now = DateTime.now();
    final name = userDbExportFileName(now);
    final content = exportUserDbJson(userHardwareDb, exportedAt: now);
    final shared = await FileTransfer.shareTextFile(name, content);
    if (shared) {
      _show(
        'Plik $name gotowy do wysłania/zapisania '
        '(${userHardwareDb.length} modeli, bez danych klienta).',
      );
    } else {
      await Clipboard.setData(ClipboardData(text: content));
      _show(
        'Systemowe udostępnianie pliku niedostępne — eksport '
        'skopiowano do schowka jako JSON.',
      );
    }
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    final picked = await FileTransfer.pickTextFile();
    if (!mounted) return;
    setState(() => _busy = false);
    if (picked != null && picked.trim().isNotEmpty) {
      await _applyImport(picked);
      return;
    }
    // Anulowanie wyboru albo brak obsługi plików: wklejony JSON.
    final pasted = await showDialog<String>(
      context: context,
      builder: (_) => const _PasteImportDialog(),
    );
    if (pasted != null && pasted.trim().isNotEmpty) {
      await _applyImport(pasted);
    } else if (mounted) {
      _show('Import anulowany.');
    }
  }

  Future<void> _applyImport(String raw) async {
    try {
      final result = importUserDbJson(raw, existing: userHardwareDb);
      setUserHardwareDb(result.merged);
      await saveUserHardwareDb();
      if (mounted) setState(() {});
      _show(result.message);
    } on FormatException catch (e) {
      _show('Nie udało się zaimportować pliku: ${e.message}');
    } catch (_) {
      _show(
        'Nie udało się zaimportować pliku. Sprawdź, czy to plik '
        'eksportu bazy MonterSieci.',
      );
    }
  }

  Future<void> _updateShared() async {
    setState(() => _busy = true);
    final result = await updateHardwareDb();
    if (!mounted) return;
    setState(() => _busy = false);
    _show(result.message);
  }

  Future<void> _deleteEntry(HardwareSpec spec) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Usunąć wpis z Twojej bazy?'),
        content: Text(
          '${spec.displayName} zniknie z bazy na tym '
          'telefonie. Wspólna baza z internetu bez zmian.',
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
    if (confirmed != true) return;
    await deleteUserHardwareSpec(spec.manufacturer, spec.model);
    if (mounted) setState(() {});
    _show('Usunięto ${spec.displayName} z Twojej bazy.');
  }

  Future<void> _propose(HardwareSpec spec) async {
    if (!canProposeToSharedDb(spec)) {
      _show(
        'Ten wpis nie ma źródła na stronie producenta, więc nie '
        'może trafić do wspólnej bazy. Pobierz specyfikację online '
        'ze strony producenta na ekranie Sprzęt.',
      );
      return;
    }
    final proposal = buildSharedDbProposal(spec);
    await markSharedDbProposal(
      spec.manufacturer,
      spec.model,
      status: 'przygotowana',
      date: proposal.preparedAt,
    );
    await _load();
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Propozycja: ${spec.displayName}'),
        content: SingleChildScrollView(
          child: SelectableText(
            proposal.body,
            style: const TextStyle(fontSize: 13, height: 1.35),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'copy'),
            child: const Text('Kopiuj propozycję'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'send'),
            child: const Text('Wyślij do wspólnej bazy'),
          ),
        ],
      ),
    );
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: proposal.body));
      _show(
        'Propozycja skopiowana. Status: przygotowana, '
        '${proposal.preparedAt}.',
      );
      return;
    }
    if (action != 'send') return;
    final uri = Uri.parse(proposal.issueUrl);
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (opened) {
      await markSharedDbProposal(
        spec.manufacturer,
        spec.model,
        status: 'wysłana',
        date: proposal.preparedAt,
      );
      await _load();
      _show(
        'Otwarto gotowe zgłoszenie do repozytorium. Dokończ '
        'wysyłkę w GitHubie; wpis zatwierdza właściciel '
        'repozytorium, a zatwierdzone modele trafiają do '
        'wspólnej bazy w miesięcznej aktualizacji.',
      );
    } else {
      await Clipboard.setData(ClipboardData(text: proposal.body));
      _show(
        'Nie udało się otworzyć GitHuba — propozycję skopiowano '
        'do schowka. Status: przygotowana, ${proposal.preparedAt}.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = [...userHardwareDb]
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const HelpHeader(
          title: 'Ustawienia',
          helpTitle: 'Baza sprzętu i dzielenie specyfikacji',
          helpText:
              'Twoja baza dodanych sprzętów zapisuje się tylko na tym '
              'telefonie i działa offline. Eksport zapisuje ją do pliku '
              'JSON (producent, model, specyfikacja, źródło producenta '
              'i data — bez danych klienta), import wczytuje taki plik '
              'na innym telefonie.\n\n'
              'Wspólna baza pobiera się z internetu z repozytorium '
              'projektu. Jej aktualizacja nie kasuje Twoich modeli.\n\n'
              'Dzielenie specyfikacji: propozycja wpisu trafia do '
              'repozytorium jako zgłoszenie. Sprawdza ją Mario ze '
              'stroną producenta, zatwierdza Damian jako właściciel, '
              'a zatwierdzone wpisy wchodzą do wspólnej bazy w '
              'aktualizacji raz w miesiącu. Specyfikacja tylko ze '
              'strony producenta, bez źródeł pośrednich.',
          fontSize: 28,
        ),
        const Text(
          'Baza sprzętu',
          style: TextStyle(
            color: _cyan,
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Twoja baza dodanych sprzętów',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  entries.isEmpty
                      ? 'Brak modeli. Dodaj model na ekranie Sprzęt '
                            'przyciskiem „Dodaj do bazy danych”.'
                      : '${entries.length} modeli zapisanych na tym '
                            'telefonie, działają offline',
                  style: const TextStyle(color: _muted, fontSize: 14),
                ),
                for (final spec in entries) ...[
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A1E4D),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _navyBorder),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: ListTile(
                        title: Text(
                          spec.displayName,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          [
                            'specyfikacja producenta · offline',
                            if (spec.addedAt != null) 'dodano ${spec.addedAt}',
                            if (_proposals[sharedProposalKey(
                                  spec.manufacturer,
                                  spec.model,
                                )] !=
                                null)
                              'propozycja: '
                                  '${_proposals[sharedProposalKey(spec.manufacturer, spec.model)]!['status']} '
                                  '${_proposals[sharedProposalKey(spec.manufacturer, spec.model)]!['date']}',
                          ].join(' · '),
                          style: const TextStyle(color: _muted, fontSize: 13),
                        ),
                        trailing: const Icon(Icons.chevron_right, color: _cyan),
                        onTap: () => _entryActions(spec),
                      ),
                    ),
                  ),
                ],
                if (entries.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Dotknij model: wysyłka do wspólnej bazy albo '
                      'usuwanie wpisu',
                      style: TextStyle(color: _muted, fontSize: 13),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: _busy ? null : _export,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: _cyan,
                  foregroundColor: const Color(0xFF04263B),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                child: const Text('Eksport do pliku'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _busy ? null : _import,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: const Color(0xFF24457E),
                  foregroundColor: Colors.white,
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                child: const Text('Import z pliku'),
              ),
            ),
          ],
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _message!,
              style: const TextStyle(color: _cyan, fontSize: 14, height: 1.35),
            ),
          ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Wspólna baza z internetu',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  '${activeHardwareDb.length} modeli · '
                  '$activeHardwareDbDescription',
                  style: const TextStyle(color: _muted, fontSize: 14),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _updateShared,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_download_outlined),
                  label: const Text('Aktualizuj wspólną bazę'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                    backgroundColor: _green,
                    foregroundColor: const Color(0xFF04263B),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Aktualizacja nie kasuje Twoich modeli',
                    style: TextStyle(color: _muted, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          color: _navyCard,
          child: const Padding(
            padding: EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Dzielenie specyfikacji',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 4),
                Text(
                  'Wyślij model do wspólnej bazy',
                  style: TextStyle(color: _muted, fontSize: 14),
                ),
                SizedBox(height: 10),
                Text('1  propozycja ze źródłem producenta'),
                SizedBox(height: 6),
                Text('2  zatwierdzenie wpisu'),
                SizedBox(height: 6),
                Text('3  model trafia do wszystkich'),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _entryActions(HardwareSpec spec) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                spec.displayName,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(
                spec.sourceNote ??
                    'specyfikacja producenta · ${spec.manufacturerUrl}',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.cloud_upload_outlined, color: _cyan),
              title: const Text('Wyślij do wspólnej bazy'),
              onTap: () => Navigator.pop(context, 'propose'),
            ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline,
                color: Colors.redAccent,
              ),
              title: const Text('Usuń z Twojej bazy'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == 'propose') await _propose(spec);
    if (action == 'delete') await _deleteEntry(spec);
  }
}

/// Wklejenie JSON eksportu, gdy wybór pliku jest niedostępny.
/// Dialog sam trzyma kontroler i zwalnia go w swoim dispose().
class _PasteImportDialog extends StatefulWidget {
  const _PasteImportDialog();

  @override
  State<_PasteImportDialog> createState() => _PasteImportDialogState();
}

class _PasteImportDialogState extends State<_PasteImportDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Import bazy z pliku'),
      content: TextField(
        controller: _controller,
        minLines: 4,
        maxLines: 8,
        decoration: const InputDecoration(
          labelText: 'Wklej zawartość pliku eksportu JSON',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Importuj'),
        ),
      ],
    );
  }
}
