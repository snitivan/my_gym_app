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

void main() {
  testWidgets('история, рекорды и удаление программы', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final program = Program(
      id: 'hist-test',
      name: 'Этап 1 история',
      weeks: 13,
      days: [
        for (final day in StagePresets.stage1.days)
          ProgramDay(name: day.name, slots: [
            for (final slot in day.slots)
              ExerciseSlot(
                exercise: slot.exercise,
                scheme: slot.scheme,
                anchor: switch (slot.exercise.id) {
                  'bench' => 85,
                  'squat' => 107,
                  _ => null,
                },
              ),
          ]),
      ],
    );
    await repo.saveProgram(program);
    await repo.logWorkout(
      programId: 'hist-test',
      week: 5,
      dayIndex: 0,
      date: DateTime(2026, 12, 6),
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 2, plannedWeight: 85, weight: 85, reps: 5),
        LoggedSet(exerciseId: 'bench', setIndex: 3, plannedWeight: 85, weight: 85, reps: 5),
        LoggedSet(exerciseId: 'bench', setIndex: 4, plannedWeight: 85, weight: 85, reps: 5),
        LoggedSet(exerciseId: 'squat', setIndex: 2, plannedWeight: 107, weight: 107, reps: 5),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // История: список и детали тренировки
    await tester.tap(find.byIcon(Icons.history));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('06.12.2026'), findsOneWidget);
    expect(find.textContaining('неделя 5'), findsOneWidget);
    await tester.tap(find.text('06.12.2026'));
    await tester.pump();
    expect(find.textContaining('план 85 кг → факт 85 кг × 5'), findsNWidgets(3));
    await tester.tap(find.text('Закрыть'));
    await tester.pump();

    // Рекорды: страница личных рекордов, затем калькулятор и график
    await tester.tap(find.byIcon(Icons.emoji_events));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('Макс вес: 85 кг'), findsOneWidget);
    expect(find.textContaining('Лучший 1RM (расчёт):'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Калькулятор и замеры'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CustomPaint), findsWidgets);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Удаление программы с подтверждением; журнал остаётся
    await tester.tap(find.byIcon(Icons.list_alt));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Этап 1 история'), findsOneWidget);
    final deleteFinder = find.byTooltip('Удалить программу');
    await tester.scrollUntilVisible(deleteFinder, 100,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(deleteFinder);
    await tester.pump();
    await tester.tap(find.text('Удалить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Этап 1 история'), findsNothing);
    expect(await repo.workouts(), hasLength(1));
  });
}
