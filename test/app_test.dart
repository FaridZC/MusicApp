import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('abre en Música y cambia a Social', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MusicApp()));
    await tester.pumpAndSettle();

    expect(find.text('Rankings'), findsOneWidget);
    expect(find.text('Biblioteca'), findsOneWidget);

    await tester.tap(find.byTooltip('Ir a Social'));
    await tester.pumpAndSettle();

    expect(find.text('Mensajes'), findsOneWidget);
    expect(find.text('Tu historia'), findsOneWidget);
  });

  testWidgets('Ajustes permite cambiar el tema', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MusicApp()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Ajustes').first);
    await tester.pumpAndSettle();
    expect(find.text('Acid Olive'), findsOneWidget);

    await tester.tap(find.text('Coral'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('palette_id'), 'coral');
  });
}
