import 'dart:convert';

import 'hardware_db.dart';
import 'online_spec.dart';

/// Eksport/import lokalnej bazy użytkownika i propozycje do wspólnej bazy.
///
/// Plik eksportu zawiera tylko producenta, model, specyfikację, źródło
/// producenta i datę — żadnych danych klienta, haseł ani sieci.
/// Specyfikacja pochodzi wyłącznie ze strony producenta: wpis z linkiem
/// spoza oficjalnej domeny producenta jest przy imporcie odrzucany.

const userDbExportKind = 'montersieci-baza-uzytkownika';
const userDbExportVersion = 1;
const sharedDbRepo = 'damianjasiak86-sketch/montersieci-wifi-tester';

String userDbExportFileName(DateTime date) =>
    'montersieci-baza-${date.toIso8601String().substring(0, 10)}.json';

String exportUserDbJson(List<HardwareSpec> models, {DateTime? exportedAt}) {
  final at = exportedAt ?? DateTime.now();
  return const JsonEncoder.withIndent('  ').convert({
    'app': 'MonterSieci: WiFi Tester',
    'kind': userDbExportKind,
    'version': userDbExportVersion,
    'exportedAt': at.toIso8601String().substring(0, 10),
    'models': models.map((m) => m.toJson()).toList(),
  });
}

class UserDbImportResult {
  const UserDbImportResult({
    required this.merged,
    required this.added,
    required this.updated,
    required this.rejected,
    required this.reasons,
  });

  /// Lokalna baza po imporcie (istniejące wpisy + przyjęte z pliku).
  final List<HardwareSpec> merged;
  final int added;
  final int updated;
  final int rejected;
  final List<String> reasons;

  String get message {
    final parts = [
      'dodano $added',
      'zaktualizowano $updated',
      'odrzucono $rejected',
    ];
    final why = reasons.isEmpty ? '' : ' Powody: ${reasons.join('; ')}.';
    return 'Import bazy: ${parts.join(', ')}.$why';
  }
}

String _keyOf(String manufacturer, String model) =>
    '$manufacturer|$model'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9|]'), '');

HardwareSpec? _parseImported(Object? item, List<String> reasons) {
  if (item is! Map<String, dynamic>) {
    reasons.add('wpis nie jest obiektem JSON');
    return null;
  }
  String field(String key) {
    final v = item[key];
    return v is String ? v.trim() : '';
  }

  String? optField(String key) {
    final v = field(key);
    return v.isEmpty ? null : v;
  }

  final manufacturer = field('manufacturer');
  final model = field('model');
  if (manufacturer.isEmpty || model.isEmpty) {
    reasons.add('wpis bez producenta albo modelu');
    return null;
  }
  if (item['isFirmware'] == true) {
    reasons.add('$manufacturer $model: to oprogramowanie, nie model sprzętu');
    return null;
  }
  final wifi = field('wifiGeneration');
  final bands = field('bandsAndSpeeds');
  var ports = field('ports');
  if (ports.isEmpty) {
    final lan = field('lanPorts');
    final wan = field('wanPorts');
    ports = [
      if (lan.isNotEmpty) '$lan LAN',
      if (wan.isNotEmpty) '$wan WAN',
    ].join(', ');
  }
  final firmware = optField('firmware');
  if (wifi.isEmpty && bands.isEmpty && ports.isEmpty && firmware == null) {
    reasons.add('$manufacturer $model: brak pól specyfikacji');
    return null;
  }
  final url = field('manufacturerUrl');
  if (url.isNotEmpty &&
      !isManufacturerUrl(url, manufacturer: manufacturer, model: model)) {
    reasons.add('$manufacturer $model: źródło spoza strony producenta ($url)');
    return null;
  }
  final pdfUrl = optField('pdfUrl');
  if (pdfUrl != null &&
      !isManufacturerUrl(pdfUrl, manufacturer: manufacturer, model: model)) {
    reasons.add('$manufacturer $model: PDF spoza strony producenta ($pdfUrl)');
    return null;
  }
  final aliasesRaw = item['aliases'];
  final aliases = <String>[
    if (aliasesRaw is List)
      for (final a in aliasesRaw)
        if (a is String && a.trim().isNotEmpty) a.trim(),
  ];
  return HardwareSpec(
    manufacturer: manufacturer,
    model: model,
    wifiGeneration: wifi,
    bandsAndSpeeds: bands,
    ports: ports,
    poe: optField('poe'),
    power: optField('power'),
    dimensions: optField('dimensions'),
    antennas: optField('antennas'),
    weight: optField('weight'),
    operatingTemperature: optField('operatingTemperature'),
    pdfUrl: pdfUrl,
    firmware: firmware,
    userAdded: true,
    addedAt: optField('addedAt'),
    sourceNote:
        optField('sourceNote') ??
        'dodane przez montera, specyfikacja ze strony producenta',
    defaultPanel: field('defaultPanel'),
    manufacturerUrl: url,
    aliases: aliases,
  );
}

/// Importuje plik eksportu do lokalnej bazy. Duplikat dokładnego modelu
/// aktualizuje wpis, nie dubluje. Błędne wpisy są odrzucane z powodem,
/// a nie cały plik; uszkodzony JSON rzuca FormatException.
UserDbImportResult importUserDbJson(
  String raw, {
  required List<HardwareSpec> existing,
}) {
  final decoded = jsonDecode(raw);
  final List<dynamic> modelsRaw;
  if (decoded is Map<String, dynamic>) {
    final models = decoded['models'];
    if (models is! List) {
      throw const FormatException('Plik nie zawiera listy modeli (models)');
    }
    modelsRaw = models;
  } else if (decoded is List) {
    modelsRaw = decoded;
  } else {
    throw const FormatException('Plik bazy nie jest obiektem ani listą JSON');
  }
  if (modelsRaw.length > 500) {
    throw const FormatException('Podejrzanie duża liczba modeli w pliku');
  }
  final byKey = <String, HardwareSpec>{
    for (final m in existing) _keyOf(m.manufacturer, m.model): m,
  };
  var added = 0;
  var updated = 0;
  var rejected = 0;
  final reasons = <String>[];
  for (final item in modelsRaw) {
    final before = reasons.length;
    final spec = _parseImported(item, reasons);
    if (spec == null) {
      rejected++;
      if (reasons.length == before) reasons.add('nieprawidłowy wpis');
      continue;
    }
    final key = _keyOf(spec.manufacturer, spec.model);
    if (byKey.containsKey(key)) {
      updated++;
    } else {
      added++;
    }
    byKey[key] = spec;
  }
  return UserDbImportResult(
    merged: byKey.values.toList(),
    added: added,
    updated: updated,
    rejected: rejected,
    reasons: reasons,
  );
}

/// Propozycja wpisu do wspólnej bazy. Bez danych klienta i bez hasła;
/// zatwierdza właściciel repozytorium, aplikacja niczego sama nie zapisuje
/// do wspólnej bazy.
class SharedDbProposal {
  const SharedDbProposal({
    required this.spec,
    required this.preparedAt,
    required this.body,
    required this.issueUrl,
  });

  final HardwareSpec spec;
  final String preparedAt;
  final String body;
  final String issueUrl;
}

SharedDbProposal buildSharedDbProposal(HardwareSpec spec, {DateTime? at}) {
  final date = (at ?? DateTime.now()).toIso8601String().substring(0, 10);
  String line(String label, String? value) =>
      (value == null || value.trim().isEmpty) ? '' : '- $label: $value\n';
  final body =
      'Propozycja wpisu do wspólnej bazy sprzętu MonterSieci.\n\n'
      '- Producent: ${spec.manufacturer}\n'
      '- Model: ${spec.model}\n'
      '${line('Generacja WiFi', spec.wifiGeneration)}'
      '${line('Pasma i prędkości', spec.bandsAndSpeeds)}'
      '${line('Porty LAN', spec.lanPorts)}'
      '${line('Porty WAN', spec.wanPorts)}'
      '${line('Porty', spec.ports)}'
      '${line('PoE', spec.poe)}'
      '${line('Zasilanie', spec.power)}'
      '${line('Wymiary', spec.dimensions)}'
      '${line('Anteny', spec.antennas)}'
      '${line('Waga', spec.weight)}'
      '${line('Temperatura pracy', spec.operatingTemperature)}'
      '${line('Oprogramowanie', spec.firmware)}'
      '${line('Domyślny adres panelu', spec.defaultPanel)}'
      '- Źródło producenta: ${spec.manufacturerUrl}\n'
      '${line('PDF producenta (datasheet/instrukcja)', spec.pdfUrl)}'
      '- Data pobrania specyfikacji: ${spec.addedAt ?? date}\n'
      '- Data propozycji: $date\n\n'
      'Specyfikacja pochodzi ze strony/PDF producenta. Propozycja czeka na '
      'sprawdzenie i zatwierdzenie przez właściciela repozytorium; '
      'raz w miesiącu zatwierdzone wpisy trafiają do aktualizacji '
      'wspólnej bazy.\n\n'
      '```json\n${const JsonEncoder.withIndent('  ').convert(spec.toJson())}\n```\n';
  final title = 'Baza sprzętu: ${spec.displayName}';
  final issueUrl = Uri.https('github.com', '/$sharedDbRepo/issues/new', {
    'title': title,
    'body': body,
  }).toString();
  return SharedDbProposal(
    spec: spec,
    preparedAt: date,
    body: body,
    issueUrl: issueUrl,
  );
}

/// Czy wpis nadaje się do wysłania do wspólnej bazy: musi mieć źródło
/// na oficjalnej stronie producenta.
bool canProposeToSharedDb(HardwareSpec spec) =>
    spec.manufacturerUrl.isNotEmpty &&
    isManufacturerUrl(
      spec.manufacturerUrl,
      manufacturer: spec.manufacturer,
      model: spec.model,
    );
