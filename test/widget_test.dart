import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/main.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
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
    // карточки разовых тренировок могут вытеснить пресеты за экран —
    // прокручиваем к каждому пункту перед проверкой
    for (final title in [
      'Создать из пресета',
      'Этап 1',
      'Этап 2',
      'Этап 3',
    ]) {
      final finder = find.textContaining(title);
      await tester.scrollUntilVisible(finder, 100,
          scrollable: find.byType(Scrollable).first);
      expect(finder, findsOneWidget);
    }
  });

  testWidgets('создание программы из пресета: якорь 85 даёт матрицу жима',
      (tester) async {
    await pumpApp(tester);

    final presetFinder = find.textContaining('Этап 1');
    await tester.scrollUntilVisible(presetFinder, 100,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(presetFinder);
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
