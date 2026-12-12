import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/main.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('экран программ показывает пресеты этапов', (tester) async {
    await pumpApp(tester);

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Программы'),
      ),
      findsOneWidget,
    );
    expect(find.text('Создать из пресета'), findsOneWidget);
    expect(find.textContaining('Этап 1'), findsOneWidget);
    expect(find.textContaining('Этап 2'), findsOneWidget);
    expect(find.textContaining('Этап 3'), findsOneWidget);
  });

  testWidgets('создание программы из пресета: якорь 85 даёт матрицу жима',
      (tester) async {
    await pumpApp(tester);

    await tester.tap(find.textContaining('Этап 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // поле якоря может быть ниже видимой области (кнопка настройки дней)
    final anchorField = find.widgetWithText(TextField, 'Жим лёжа');
    await tester.scrollUntilVisible(anchorField, 100,
        scrollable: find.byType(Scrollable).first);
    await tester.pump();
    await tester.enterText(anchorField, '85');
    await tester.tap(find.text('Создать программу'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Этап 1 — базовый (2 дня/нед, 5×5)'),
      ),
      findsOneWidget,
    );
    // неделя 5: 68 / 77 / 85; 77 — ещё и рабочий вес недели 2, 85 — во многих неделях
    expect(find.text('68'), findsOneWidget);
    expect(find.text('77'), findsNWidgets(2));
    expect(find.text('85'), findsWidgets);
  });
}
