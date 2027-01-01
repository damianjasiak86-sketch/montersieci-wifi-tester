import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montersieci_wifi_tester/help_header.dart';

void main() {
  testWidgets('ikonka ? otwiera i zamyka wyjaśnienie', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HelpHeader(
            title: 'Urządzenia w sieci',
            helpTitle: 'Jak działa skan urządzeń',
            helpText: 'Ograniczenia: izolacja klientów i VLAN.',
          ),
        ),
      ),
    );
    expect(find.text('Urządzenia w sieci'), findsOneWidget);
    expect(find.textContaining('izolacja klientów'), findsNothing);
    await tester.tap(find.byIcon(Icons.help_outline));
    await tester.pumpAndSettle();
    expect(find.text('Jak działa skan urządzeń'), findsOneWidget);
    expect(find.textContaining('izolacja klientów'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.textContaining('izolacja klientów'), findsNothing);
  });
}
