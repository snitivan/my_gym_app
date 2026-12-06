import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/ui/providers.dart';
import 'package:my_gym_app/ui/workout_screen.dart';

Program _program() => Program(
      id: 'workout-test',
      name: 'Этап 1 тест',
      weeks: 13,
      restDaysAfter: 10,
      days: [
        for (final day in StagePresets.stage1.days)
          ProgramDay(name: day.name, slots: [
            for (final slot in day.slots)
              ExerciseSlot(
                exercise: slot.exercise,
                scheme: slot.scheme,
                anchor: switch (slot.exercise.id) {
                  'squat' => 107,
                  'bench' => 85,
                  'pulldown' => 75,
                  'deadlift' => 125,
                  'shrug' => 100,
                  'pullup' => 20,
                  'closegrip' => 97,
                  _ => null,
                },
              ),
          ]),
      ],
    );

void main() {
  late AppDatabase db;

  Future<void> pumpWorkout(WidgetTester tester, {int week = 5}) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        home: WorkoutScreen(program: _program(), initialWeek: week),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> logSet(WidgetTester tester, String rowLabel) async {
    final finder = find.textContaining(rowLabel);
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pump();
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
  }

  testWidgets('предписание недели 5 и запись сета с таймером отдыха',
      (tester) async {
    await pumpWorkout(tester);

    expect(find.textContaining('Разогрев 1 • 68 кг × 5'), findsOneWidget);
    expect(find.textContaining('Рабочий 1 • 85 кг × 5'), findsOneWidget);

    await logSet(tester, 'Рабочий 1 • 107 кг');
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.textContaining('Отдых'), findsOneWidget);
    expect(find.textContaining('Факт: 107 кг × 5'), findsOneWidget);

    await tester.tap(find.text('Пропустить'));
    await tester.pump();
    expect(find.textContaining('Отдых'), findsNothing);
  });

  testWidgets('незавершённая неделя → повтор, журнал сохраняется',
      (tester) async {
    await pumpWorkout(tester);
    await logSet(tester, 'Рабочий 1 • 107 кг');
    await tester.tap(find.text('Пропустить'));
    await tester.pump();

    await tester.tap(find.text('Завершить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Неделя не завершена'), findsOneWidget);
    final workouts = await db.select(db.workouts).get();
    expect(workouts.length, 1);
    expect(workouts.single.week, 5);
    expect(await db.select(db.setLogs).get(), hasLength(15)); // 3 упр × 5 сетов
  });

  testWidgets('ротация: неделя 2 = пятница + понедельник, процентный присед',
      (tester) async {
    final p = Program(
      id: 'rot-workout',
      name: 'Этап 2 ротация',
      weeks: 12,
      daysPerWeek: 2,
      days: [
        for (final day in StagePresets.stage2.days)
          ProgramDay(name: day.name, slots: [
            for (final slot in day.slots)
              ExerciseSlot(
                exercise: slot.exercise,
                scheme: slot.scheme,
                anchor: slot.exercise.id == 'squat' ? 100 : null,
                percentOf: slot.percentOf,
                note: slot.note,
              ),
          ]),
      ],
    );
    db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
          home: WorkoutScreen(program: p, initialWeek: 2, initialDayIndex: 2)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Пятница'), findsOneWidget);
    expect(find.textContaining('Рабочий 1 • 69 кг'), findsOneWidget);
  });

  testWidgets('все рабочие сеты → следующая неделя', (tester) async {
    await pumpWorkout(tester);
    for (final weight in ['107', '85', '75']) {
      for (var n = 1; n <= 3; n++) {
        await logSet(tester, 'Рабочий $n • $weight кг');
      }
    }

    await tester.tap(find.text('Завершить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Неделя выполнена!'), findsOneWidget);
    expect(find.textContaining('Следующая неделя: 6'), findsOneWidget);
    final setting = await (db.select(db.settings)
          ..where((t) => t.key.equals('currentWeek:workout-test')))
        .getSingleOrNull();
    expect(setting?.value, '6');

    // гасим таймер отдыха, чтобы не осталось pending-таймеров
    await tester.pump(const Duration(seconds: 181));
  });
}
