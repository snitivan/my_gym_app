import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/main.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  testWidgets('уникальная тренировка: свои веса, запись в журнал и архив',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byIcon(Icons.calendar_month));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('6'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Уникальная'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // умолчания: жим 3×5, 60 кг
    await tester.tap(find.text('Создать и открыть'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Сет 1 • 60 кг × 5'), findsOneWidget);

    for (var n = 1; n <= 3; n++) {
      final finder = find.textContaining('Сет $n • 60 кг');
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Сохранить'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.text('Завершить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Тренировка записана'), findsOneWidget);

    final workouts = await repo.workouts();
    expect(workouts.length, 1);
    expect(workouts.single.date, DateTime(2026, 12, 6));
    expect(await repo.programs(), isEmpty);
    expect(await repo.archivedPrograms(), hasLength(1));
    await tester.pump(const Duration(seconds: 301));
  });
}
