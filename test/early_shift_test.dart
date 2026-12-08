import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/calendar_fill.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/ui/providers.dart';
import 'package:my_gym_app/ui/workout_screen.dart';

Program _program() => Program(
      id: 'shift-test',
      name: 'Тест сдвига',
      weeks: 3,
      days: [
        ProgramDay(name: 'Пн', slots: [
          ExerciseSlot(
              exercise: Exercises.bench,
              scheme: SetScheme.matrix5x5,
              anchor: 85),
        ]),
        ProgramDay(name: 'Пт', slots: [
          ExerciseSlot(
              exercise: Exercises.bench,
              scheme: SetScheme.matrix5x5,
              anchor: 85),
        ]),
      ],
    );

void main() {
  testWidgets('выполнение раньше срока сдвигает остальное расписание',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program());
    final now = DateTime.now();
    DateTime at(int days) =>
        DateTime(now.year, now.month, now.day + days, 18, 0);
    await repo.addPlan(
        programId: 'shift-test', week: 1, dayIndex: 0, date: at(2));
    await repo.addPlan(
        programId: 'shift-test', week: 1, dayIndex: 1, date: at(4));
    await repo.addPlan(
        programId: 'shift-test', week: 2, dayIndex: 0, date: at(9));

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        home: WorkoutScreen(program: _program(), initialWeek: 1),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    for (var n = 1; n <= 3; n++) {
      final finder = find.textContaining('Рабочий $n • 75 кг');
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
    expect(find.textContaining('Расписание сдвинуто на 2 дн. раньше'),
        findsOneWidget);

    final plans = await repo.allPlans();
    expect(plans.length, 2);
    expect(plans[0].date, at(2)); // пятница была +4, стала +2
    expect(plans[1].date, at(7)); // понедельник был +9, стал +7
    await tester.pump(const Duration(seconds: 301));
  });

  test('у каждого дня своё время тренировок', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    final program = Program(
      id: 'time-test',
      name: 'Тест времени',
      weeks: 1,
      days: [
        ProgramDay(
            name: 'Пн',
            weekday: 1,
            hour: 10,
            minute: 30,
            slots: const [
              ExerciseSlot(
                  exercise: Exercises.bench, scheme: SetScheme.matrix5x5),
            ]),
        ProgramDay(
            name: 'Пт',
            weekday: 5,
            hour: 18,
            minute: 0,
            slots: const [
              ExerciseSlot(
                  exercise: Exercises.bench, scheme: SetScheme.matrix5x5),
            ]),
      ],
    );
    await repo.saveProgram(program);
    final now = DateTime.now();
    final nextWeek = DateTime(now.year, now.month, now.day + 7);
    final start = nextWeek.subtract(Duration(days: nextWeek.weekday - 1));
    final count = await fillCalendar(repo, program, start, 18, 0);
    expect(count, 2);
    final plans = await repo.allPlans();
    expect(plans[0].date.hour, 10);
    expect(plans[0].date.minute, 30);
    expect(plans[1].date.hour, 18);
  });
}
