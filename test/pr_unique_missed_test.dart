import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/main.dart';
import 'package:my_gym_app/ui/providers.dart';

Program _program(String id, String name) => Program(
      id: id,
      name: name,
      weeks: 13,
      days: [
        ProgramDay(name: 'Пн', slots: [
          ExerciseSlot(
              exercise: Exercises.bench,
              scheme: SetScheme.matrix5x5,
              anchor: 85),
        ]),
      ],
    );

void main() {
  testWidgets('уникальная тренировка участвует в рекордах с источником',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program('main', 'Основная'));
    await repo.logWorkout(
      programId: 'main',
      week: 5,
      dayIndex: 0,
      date: DateTime(2026, 12, 6),
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 2, weight: 85, reps: 5),
      ],
    );
    await repo.saveProgram(_program('unique-1', 'Уникальная тренировка'));
    await repo.archiveProgram('unique-1');
    await repo.logWorkout(
      programId: 'unique-1',
      week: 1,
      dayIndex: 0,
      date: DateTime(2026, 12, 7),
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 0, weight: 100, reps: 5),
      ],
    );

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byIcon(Icons.emoji_events));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.textContaining('Макс вес: 100 кг × 5'), findsOneWidget);
    expect(find.textContaining('Источник: Уникальная тренировка'),
        findsOneWidget);
  });

  testWidgets('пропущенный план переносится одним тапом «На завтра»',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program('main', 'Основная'));
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1, 18, 0);
    await repo.addPlan(
        programId: 'main', week: 5, dayIndex: 0, date: yesterday);

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    if (find.text('Пропущенные тренировки').evaluate().isNotEmpty) {
      await tester.tap(find.text('Позже'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.byIcon(Icons.calendar_month));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Пропущенные'), findsOneWidget);
    await tester.tap(find.text('На завтра'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final plans = await repo.allPlans();
    expect(plans.length, 1);
    expect(plans.single.date.day, now.day + 1);
    expect(find.text('Пропущенных планов нет.'), findsOneWidget);
  });
}
