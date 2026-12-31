import 'dart:convert';
import 'dart:io';

import 'package:montersieci_wifi_tester/hardware_db.dart';

/// Generuje data/hardware_db.json z bazy wbudowanej w kod aplikacji.
/// Uruchom po każdej zmianie lib/hardware_db.dart:
///   dart tools/generate_hardware_db.dart
void main() {
  final bundle = HardwareDbBundle(
    version: hardwareDbVersion,
    date: hardwareDbDate,
    models: hardwareDb,
  );
  final file = File('data/hardware_db.json');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(bundle.toJson())}\n',
  );
  stdout.writeln(
    'data/hardware_db.json: wersja ${bundle.version}, '
    '${bundle.models.length} modeli',
  );
}
