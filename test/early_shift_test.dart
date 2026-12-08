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

late DateTime _now;
DateTime _at(int days) =>
    DateTime(_now.year, _now.month, _now.day + days, 18, 0);

Future<GymRepository> _setup(
    WidgetTester tester, String mode, List<int> planDays) async {
  tester.view.physicalSize = const Size(800, 2200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final repo = GymRepository(db);
  await repo.saveProgram(_program());
  await repo.setSetting('earlyShiftMode', mode);
  _now = DateTime.now();
  await repo.addPlan(
      programId: 'shift-test', week: 1, dayIndex: 0, date: _at(planDays[0]));
  await repo.addPlan(
      programId: 'shift-test', week: 1, dayIndex: 1, date: _at(planDays[1]));
  await repo.addPlan(
      programId: 'shift-test', week: 2, dayIndex: 0, date: _at(planDays[2]));
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: MaterialApp(
      home: WorkoutScreen(program: _program(), initialWeek: 1),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return repo;
}

Future<void> _finish(WidgetTester tester) async {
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
}

void main() {
  testWidgets('режим all: все планы сдвигаются на дельту', (tester) async {
    final repo = await _setup(tester, 'all', [2, 4, 9]);
    await _finish(tester);
    expect(find.textContaining('Расписание сдвинуто на 2 дн. раньше'),
        findsOneWidget);
    final plans = await repo.allPlans();
    expect(plans.length, 2);
    expect(plans[0].date, _at(2));
    expect(plans[1].date, _at(7));
    await tester.pump(const Duration(seconds: 301));
  });

  testWidgets('режим none: остальные планы не двигаются', (tester) async {
    final repo = await _setup(tester, 'none', [2, 4, 9]);
    await _finish(tester);
    expect(find.textContaining('сдвинут'), findsNothing);
    final plans = await repo.allPlans();
    expect(plans.length, 2);
    expect(plans[0].date, _at(4));
    expect(plans[1].date, _at(9));
    await tester.pump(const Duration(seconds: 301));
  });

  testWidgets('режим one: сдвигается только следующая тренировка',
      (tester) async {
    final repo = await _setup(tester, 'one', [2, 4, 9]);
    await _finish(tester);
    expect(find.textContaining('Следующая тренировка сдвинута на 2 дн.'),
        findsOneWidget);
    final plans = await repo.allPlans();
    expect(plans.length, 2);
    expect(plans[0].date, _at(2));
    expect(plans[1].date, _at(9));
    await tester.pump(const Duration(seconds: 301));
  });

  testWidgets('режим weeks: сдвиг только на целые недели', (tester) async {
    final repo = await _setup(tester, 'weeks', [9, 11, 16]);
    await _finish(tester);
    expect(find.textContaining('Расписание сдвинуто на 1 нед. раньше'),
        findsOneWidget);
    final plans = await repo.allPlans();
    expect(plans.length, 2);
    expect(plans[0].date, _at(4));
    expect(plans[1].date, _at(9));
    await tester.pump(const Duration(seconds: 301));
  });

  testWidgets('режим weeks: дельта меньше недели не двигает планы',
      (tester) async {
    final repo = await _setup(tester, 'weeks', [2, 4, 9]);
    await _finish(tester);
    final plans = await repo.allPlans();
    expect(plans.length, 2);
    expect(plans[0].date, _at(4));
    expect(plans[1].date, _at(9));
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
