import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/matrix.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/core/records.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

Program _stage1WithAnchors() => Program(
      id: 'my-stage1',
      name: 'Мой этап 1',
      weeks: 14,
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
                overrides: slot.exercise.id == 'squat'
                    ? const {(7, MatrixColumn.warmup1): 75}
                    : const {},
              ),
          ]),
      ],
    );

void main() {
  late AppDatabase db;
  late GymRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = GymRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('сохранение и загрузка программы с якорями и правками', () async {
    final program = _stage1WithAnchors();
    await repo.saveProgram(program);

    final loaded = await repo.program('my-stage1');
    expect(loaded, isNotNull);
    final monday = resolveWeek(loaded!, 7)[0];
    expect(monday[0].weights, [75, 104, 110, 110, 110]); // присед с правкой
    expect(monday[1].weights, [70, 82, 88, 88, 88]); // жим
    expect(loaded.weeks, 14);
  });

  test('версии: снимок только при изменении структуры', () async {
    final program = _stage1WithAnchors();
    await repo.saveProgram(program);
    await repo.saveProgram(program); // то же самое — версия не плодится
    expect((await repo.programVersions('my-stage1')).length, 1);

    final changed = Program(
      id: program.id,
      name: program.name,
      weeks: program.weeks,
      days: [
        ProgramDay(name: program.days[0].name, slots: [
          ExerciseSlot(
            exercise: Exercises.bench,
            scheme: SetScheme.matrix5x5,
            anchor: 90,
          ),
          ...program.days[0].slots.skip(1),
        ]),
        program.days[1],
      ],
    );
    await repo.saveProgram(changed, versionLabel: 'жим 90');
    final versions = await repo.programVersions('my-stage1');
    expect(versions.length, 2);
    expect(resolveWeek(versions.first, 5)[0][0].weights, [73, 82, 90, 90, 90]);
  });

  test('журнал: тренировка и сеты, рекорды по упражнению', () async {
    await repo.saveProgram(_stage1WithAnchors());
    final date = DateTime(2026, 12, 6);
    final workoutId = await repo.logWorkout(
      programId: 'my-stage1',
      week: 5,
      dayIndex: 0,
      date: date,
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 0, plannedWeight: 68, weight: 68, reps: 5),
        LoggedSet(exerciseId: 'bench', setIndex: 1, plannedWeight: 77, weight: 77, reps: 5),
        LoggedSet(exerciseId: 'bench', setIndex: 2, plannedWeight: 85, weight: 85, reps: 5),
        LoggedSet(exerciseId: 'bench', setIndex: 3, plannedWeight: 85, weight: 85, reps: 4),
        LoggedSet(exerciseId: 'bench', setIndex: 4, plannedWeight: 85), // не сделан
        LoggedSet(exerciseId: 'squat', setIndex: 2, plannedWeight: 107, weight: 107, reps: 5),
      ],
    );

    final workouts = await repo.workouts(programId: 'my-stage1');
    expect(workouts.length, 1);
    expect(workouts.single.week, 5);

    final sets = await repo.setsForWorkout(workoutId);
    expect(sets.length, 6);
    expect(sets.last.weight, isNull); // незаписанный сет

    final benchLogs = await repo.setsForExercise('bench');
    expect(benchLogs.length, 4); // только фактические
    expect(heaviestSet(benchLogs)!.weight, 85);
    expect(bestEstimated1Rm(benchLogs)!.weight, 85);
    expect(benchLogs.first.date, date);
  });

  test('настройки', () async {
    expect(await repo.setting('activeProgram'), isNull);
    await repo.setSetting('activeProgram', 'my-stage1');
    expect(await repo.setting('activeProgram'), 'my-stage1');
    await repo.setSetting('activeProgram', 'other');
    expect(await repo.setting('activeProgram'), 'other');
  });

  test('удаление программы вместе с версиями, журнал остаётся', () async {
    await repo.saveProgram(_stage1WithAnchors());
    await repo.logWorkout(
      programId: 'my-stage1',
      week: 1,
      dayIndex: 0,
      date: DateTime(2026, 12, 6),
      sets: const [LoggedSet(exerciseId: 'bench', setIndex: 2, weight: 75, reps: 5)],
    );
    await repo.deleteProgram('my-stage1');
    expect(await repo.program('my-stage1'), isNull);
    expect(await repo.programVersions('my-stage1'), isEmpty);
    expect(await repo.setsForExercise('bench'), hasLength(1));
  });
}
