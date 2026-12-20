import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/core/records.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/main.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  test('anchorFromTest: 5RM — сам вес, иначе обратный Эпли', () {
    expect(anchorFromTest(100, 5), 100);
    expect(anchorFromTest(100, 3), closeTo(94.2857, 0.001));
    expect(anchorFromTest(100, 1), closeTo(85.7143, 0.001));
  });

  testWidgets('замер 5RM применяется как якорь программы', (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(const Program(
      id: 'anchor-prog',
      name: 'Тест якоря',
      weeks: 13,
      days: [
        ProgramDay(name: 'Пн', slots: [
          ExerciseSlot(
              exercise: Exercises.bench,
              scheme: SetScheme.matrix5x5,
              anchor: 85),
        ]),
      ],
    ));
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byIcon(Icons.emoji_events));
    await tester.pump();
    await tester.tap(find.byTooltip('Калькулятор и замеры'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Жим лёжа').last);
    await tester.pump();
    // умолчания калькулятора: 100 кг × 5 → якорь 100
    expect(find.text('Якорь: 100 кг'), findsOneWidget);

    await tester.ensureVisible(find.text('Применить как якорь'));
    await tester.pump();
    await tester.tap(find.text('Применить как якорь'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Тест якоря'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final updated = await repo.program('anchor-prog');
    expect(updated!.days[0].slots[0].anchor, 100);

    // замер на 3 повторения даёт расчётный 5RM
    await tester.enterText(
        find.widgetWithText(TextField, 'Повторения'), '3');
    await tester.pump();
    expect(find.textContaining('Якорь: 94.3 кг'), findsOneWidget);
  });

  testWidgets('из замера создаётся новая программа этапа 1', (tester) async {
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

    await tester.tap(find.byIcon(Icons.emoji_events));
    await tester.pump();
    await tester.tap(find.byTooltip('Калькулятор и замеры'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Жим лёжа').last);
    await tester.pump();
    await tester.ensureVisible(find.text('Применить как якорь'));
    await tester.pump();
    await tester.tap(find.text('Применить как якорь'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Новая программа (этап 1)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final programs = await repo.programs();
    expect(programs.length, 1);
    expect(programs.single.name, contains('Из замера'));
    final bench = programs.single.days[0].slots
        .firstWhere((s) => s.exercise.id == 'bench');
    expect(bench.anchor, 100);
  });
}
