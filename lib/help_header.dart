import 'package:material_ui/material_ui.dart';

/// Nagłówek sekcji z ikonką znaku zapytania. Długie wyjaśnienia metod
/// i ograniczeń są pod ?, a na ekranie zostają wartości i przyciski.
class HelpHeader extends StatelessWidget {
  const HelpHeader({
    super.key,
    required this.title,
    required this.helpTitle,
    required this.helpText,
    this.fontSize = 24,
  });

  final String title;
  final String helpTitle;
  final String helpText;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w800),
          ),
        ),
        IconButton(
          tooltip: 'Wyjaśnienie: $helpTitle',
          icon: const Icon(Icons.help_outline, color: Color(0xFF22D3EE)),
          onPressed: () => showModalBottomSheet<void>(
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
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              helpTitle,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Zamknij wyjaśnienie',
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        helpText,
                        style: const TextStyle(fontSize: 15, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
