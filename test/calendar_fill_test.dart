import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/ui/anchor_setup_screen.dart';
import 'package:my_gym_app/ui/program_screen.dart';
import 'package:my_gym_app/ui/providers.dart';

Program _program() => Program(
      id: 'fill-test',
      name: 'Тест календаря',
      weeks: 2,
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
  test('scheduleDates: неделя от понедельника, даты не раньше старта', () {
    final program = Program(
      id: 's',
      name: 's',
      weeks: 2,
      days: [
        ProgramDay(name: 'Пн', slots: const []),
        ProgramDay(name: 'Пт', slots: const []),
      ],
    );
    // старт среда 09.12.2026 → понедельник недели 07.12
    final dates = scheduleDates(program, DateTime(2026, 12, 9));
    expect(dates, [
      (1, 1, DateTime(2026, 12, 11)),
      (2, 0, DateTime(2026, 12, 14)),
      (2, 1, DateTime(2026, 12, 18)),
    ]);
    expect(weekdayFromName('Понедельник'), 1);
    expect(weekdayFromName('пт'), 5);
    expect(weekdayFromName('День 1'), isNull);
  });

  testWidgets('заполнение календаря из экрана программы и замена планов',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program());
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(home: ProgramScreen(program: _program())),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byTooltip('Заполнить календарь по датам'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Заполнить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // прошедшие моменты не планируются: считаем ожидание от текущей даты
    int expectedPlans(Program program) {
      final now = DateTime.now();
      return scheduleDates(program, now).where((e) {
        final day = program.days[e.$2];
        final when = DateTime(e.$3.year, e.$3.month, e.$3.day,
            day.hour ?? 18, day.minute ?? 0);
        return !when.isBefore(now);
      }).length;
    }

    final expected = expectedPlans(_program());
    expect(await repo.allPlans(), hasLength(expected));

    // повторное заполнение с заменой не плодит дубли
    await tester.tap(find.byTooltip('Заполнить календарь по датам'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Заполнить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(await repo.allPlans(), hasLength(expected));
  });

  testWidgets('создание из пресета сразу раскладывает цикл в календарь',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(home: AnchorSetupScreen(preset: StagePresets.stage1)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text('Создать программу'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final programs = await repo.programs();
    expect(programs.length, 1);
    expect(programs.single.days.first.weekday, 1);
    expect(programs.single.days.last.weekday, 5);
    // 13 недель × 2 дня минус уже прошедшие моменты текущей недели
    final now = DateTime.now();
    final expected = scheduleDates(programs.single, now).where((e) {
      final day = programs.single.days[e.$2];
      final when = DateTime(e.$3.year, e.$3.month, e.$3.day,
          day.hour ?? 18, day.minute ?? 0);
      return !when.isBefore(now);
    }).length;
    expect(await repo.allPlans(), hasLength(expected));
  });
}
