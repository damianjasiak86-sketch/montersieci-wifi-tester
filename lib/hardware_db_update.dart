import 'dart:convert';
import 'dart:io';

import 'devices.dart';
import 'hardware_db.dart';

/// Aktualizacja bazy modeli sprzętu z internetu.
///
/// Baza to publiczny plik JSON w repozytorium projektu na GitHubie.
/// Pobieranie wysyła tylko żądanie pobrania pliku — żadnych danych
/// klienta, modelu routera ani haseł. Bez internetu aplikacja działa
/// na ostatniej pobranej bazie z cache albo na bazie wbudowanej.
const hardwareDbOnlineUrl =
    'https://raw.githubusercontent.com/damianjasiak86-sketch/'
    'montersieci-wifi-tester/main/data/hardware_db.json';

const _cacheKey = 'hardwareDb:cacheJson';
const _cacheAtKey = 'hardwareDb:downloadedAt';
const _lastCheckKey = 'hardwareDb:lastCheckAt';
const _userModelsKey = 'hardwareDb:userModelsJson';
const _proposalsKey = 'hardwareDb:sharedProposalsJson';

class HardwareDbUpdateResult {
  const HardwareDbUpdateResult({
    required this.ok,
    required this.message,
    this.updated = false,
  });
  final bool ok;
  final bool updated;
  final String message;
}

/// Ładuje ostatnią pobraną bazę z cache telefonu, jeśli jest nowsza
/// od wbudowanej. Uszkodzony cache jest ignorowany.
Future<void> loadCachedHardwareDb() async {
  final raw = await LocalStore.get(_cacheKey);
  if (raw == null || raw.isEmpty) return;
  try {
    final bundle = parseHardwareDbJson(raw);
    if (!isNewerHardwareDb(bundle)) return;
    final atRaw = await LocalStore.get(_cacheAtKey);
    activateHardwareDb(
      bundle,
      source: 'pobrana z internetu',
      downloadedAt: atRaw == null ? null : DateTime.tryParse(atRaw),
    );
  } catch (_) {
    // Uszkodzony cache nie zastępuje działającej bazy wbudowanej.
  }
}

/// Sprawdza aktualizację co najwyżej raz na dobę (przy wejściu w Sprzęt).
Future<HardwareDbUpdateResult?> maybeUpdateHardwareDb() async {
  final lastRaw = await LocalStore.get(_lastCheckKey);
  final last = lastRaw == null ? null : DateTime.tryParse(lastRaw);
  if (last != null && DateTime.now().difference(last).inHours < 24) {
    return null;
  }
  return updateHardwareDb();
}

/// Pobiera bazę z internetu, waliduje i zapisuje jako cache.
/// Nowsza baza od razu staje się aktywna; starsza/równa nie cofa
/// rozpoznawania, a uszkodzona nie zastępuje działającej.
Future<HardwareDbUpdateResult> updateHardwareDb({
  String url = hardwareDbOnlineUrl,
}) async {
  await LocalStore.set(_lastCheckKey, DateTime.now().toIso8601String());
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(Uri.parse(url));
    request.headers.set(HttpHeaders.userAgentHeader, 'MonterSieci');
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      return HardwareDbUpdateResult(
        ok: false,
        message:
            'Nie udało się pobrać bazy sprzętu (HTTP ${response.statusCode}). '
            'Aplikacja działa dalej na bazie: $activeHardwareDbDescription.',
      );
    }
    final raw = await response.transform(utf8.decoder).join();
    final bundle = parseHardwareDbJson(raw);
    if (!isNewerHardwareDb(bundle)) {
      return HardwareDbUpdateResult(
        ok: true,
        message: 'Baza sprzętu jest aktualna: $activeHardwareDbDescription.',
      );
    }
    final now = DateTime.now();
    await LocalStore.set(_cacheKey, raw);
    await LocalStore.set(_cacheAtKey, now.toIso8601String());
    activateHardwareDb(
      bundle,
      source: 'pobrana z internetu',
      downloadedAt: now,
    );
    return HardwareDbUpdateResult(
      ok: true,
      updated: true,
      message: 'Pobrano nowszą bazę sprzętu: $activeHardwareDbDescription.',
    );
  } catch (_) {
    return HardwareDbUpdateResult(
      ok: false,
      message:
          'Nie udało się pobrać bazy sprzętu. Sprawdź internet i spróbuj '
          'ponownie. Aplikacja działa dalej na bazie: '
          '$activeHardwareDbDescription.',
    );
  } finally {
    client.close(force: true);
  }
}

/// Lokalna baza użytkownika: modele dodane przez montera ze specyfikacji
/// online producenta. Osobny zapis na telefonie — aktualizacja bazy
/// z internetu jej nie kasuje ani nie nadpisuje.
Future<void> loadUserHardwareDb() async {
  final raw = await LocalStore.get(_userModelsKey);
  if (raw == null || raw.isEmpty) return;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return;
    setUserHardwareDb([
      for (final item in decoded)
        if (item is Map<String, dynamic>) HardwareSpec.fromJson(item),
    ]);
  } catch (_) {
    // Uszkodzony zapis użytkownika nie blokuje bazy wbudowanej.
  }
}

Future<void> saveUserHardwareDb() => LocalStore.set(
  _userModelsKey,
  jsonEncode(userHardwareDb.map((m) => m.toJson()).toList()),
);

Future<void> addUserHardwareSpec(HardwareSpec spec) async {
  upsertUserHardwareSpec(spec);
  await saveUserHardwareDb();
}

Future<bool> deleteUserHardwareSpec(String manufacturer, String model) async {
  final removed = removeUserHardwareSpec(manufacturer, model);
  if (removed) await saveUserHardwareDb();
  return removed;
}

/// Status propozycji do wspólnej bazy, zapisywany lokalnie per model:
/// klucz „producent|model” -> {status: przygotowana/wysłana, date}.
/// Sama propozycja trafia do repozytorium jako zgłoszenie do
/// zatwierdzenia przez właściciela; aplikacja nie zapisuje bezpośrednio
/// do wspólnej bazy.
Future<Map<String, Map<String, String>>> loadSharedDbProposals() async {
  final raw = await LocalStore.get(_proposalsKey);
  if (raw == null || raw.isEmpty) return {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return {};
    return {
      for (final e in decoded.entries)
        if (e.value is Map<String, dynamic>)
          e.key: {
            for (final f in (e.value as Map<String, dynamic>).entries)
              f.key: '${f.value}',
          },
    };
  } catch (_) {
    return {};
  }
}

String sharedProposalKey(String manufacturer, String model) =>
    '$manufacturer|$model'.toLowerCase();

Future<void> markSharedDbProposal(
  String manufacturer,
  String model, {
  required String status,
  required String date,
}) async {
  final proposals = await loadSharedDbProposals();
  proposals[sharedProposalKey(manufacturer, model)] = {
    'status': status,
    'date': date,
  };
  await LocalStore.set(_proposalsKey, jsonEncode(proposals));
}
