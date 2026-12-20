import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/core/serialization.dart';
import 'package:my_gym_app/core/test_workout.dart';
import 'package:my_gym_app/data/backup.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

void main() {
  test('лестница замера 1RM: проценты, округление, отдых, 3 попытки', () {
    final steps = testWorkoutPlan(125, increment: 2.5);
    // 2 подхода с грифом + 6 ступеней лестницы + 3 попытки
    expect(steps.length, 11);
    expect(steps[0].weight, 20);
    expect(steps[0].reps, 10);
    expect(steps[0].warmup, isTrue);
    expect(steps[0].restAfterSeconds, 60);
    expect(steps[1].weight, 20);

    final warmup = steps.where((s) => s.warmup).toList();
    expect(warmup.length, 8);
    // 32/48/64/76/84/90% от 125 с округлением до 2.5
    expect([for (final s in warmup.skip(2)) s.weight],
        [40, 60, 80, 95, 105, 112.5]);
    expect([for (final s in warmup.skip(2)) s.reps], [5, 5, 3, 2, 1, 1]);
    expect([for (final s in warmup.skip(2)) s.restAfterSeconds],
        [75, 90, 120, 150, 180, 180]);

    final attempts = steps.where((s) => !s.warmup).toList();
    expect(attempts.length, 3);
    expect([for (final s in attempts) s.weight], [120, 125, 127.5]);
    expect([for (final s in attempts) s.reps], [1, 1, 1]);
    expect(attempts[1].label, 'Попытка 2 = 1RM');
    expect(attempts[2].optional, isTrue);
    expect(attempts[0].restAfterSeconds, 270);
  });

  test('лестница 5RM: компактная, попытки по 5 повторений', () {
    final steps = testWorkoutPlan(100, increment: 2.5, kind: TestKind.rm5);
    // гриф ×5 ×2 + 60%×5 + 80%×3 + 3 попытки ×5
    expect(steps.length, 7);
    expect(steps[0].reps, 5);
    expect(steps[2].weight, 60);
    expect(steps[2].reps, 5);
    expect(steps[3].weight, 80);
    expect(steps[3].reps, 3);
    final attempts = steps.where((s) => !s.warmup).toList();
    expect([for (final s in attempts) s.weight], [95, 100, 105]);
    expect([for (final s in attempts) s.reps], [5, 5, 5]);
    expect(attempts[1].label, 'Попытка 2 = 5RM');
    expect(attempts[2].optional, isTrue);
  });

  test('поиск 5RM с нуля: гриф и ступени +4 шага блинов, все ×5', () {
    final steps = testWorkoutSearch(increment: 2.5);
    expect([for (final s in steps) s.weight], [20, 30, 40, 50, 60]);
    expect([for (final s in steps) s.reps], [5, 5, 5, 5, 5]);
    expect(steps.every((s) => !s.warmup), isTrue);
    expect(steps.first.restAfterSeconds, 120);
    final inc1 = testWorkoutSearch(increment: 1);
    expect([for (final s in inc1) s.weight], [20, 24, 28, 32, 36]);
  });

  test('пирамида: низкая цель не даёт ступеней ниже грифа, попытки растут',
      () {
    final steps = testWorkoutPlan(30, increment: 2.5);
    // два подхода с грифом одинаковы, дальше веса строго растут
    for (var i = 2; i < steps.length; i++) {
      expect(steps[i].weight, greaterThan(steps[i - 1].weight));
    }
    final attempts = steps.where((s) => !s.warmup).toList();
    expect(attempts.length, 3);
    expect(attempts.first.weight, greaterThanOrEqualTo(28.8));
  });

  test('лестница: шаг 0 — точные проценты без округления', () {
    final steps = testWorkoutPlan(125, increment: 0);
    final warmup = steps.where((s) => s.warmup).skip(2).toList();
    expect([for (final s in warmup) s.weight],
        [40, 60, 80, 95, 105, 112.5]);
    final attempts = steps.where((s) => !s.warmup).toList();
    expect([for (final s in attempts) s.weight], [120, 125, 127.5]);
  });

  test('plannedSets: сериализация и расчёт весов', () {
    final program = Program(
      id: 'test-1rm',
      name: 'Замер',
      weeks: 1,
      days: [
        ProgramDay(name: 'Замер', slots: [
          ExerciseSlot(
            exercise: Exercises.bench,
            scheme: const SetScheme(sets: 3, reps: '1'),
            plannedSets: const [
              PlannedSet(weight: 20, reps: 10, warmup: true, restSeconds: 60),
              PlannedSet(weight: 100, reps: 1),
              PlannedSet(reps: 1),
            ],
          ),
        ]),
      ],
    );
    final restored = decodeProgram(encodeProgram(program));
    final slot = restored.days[0].slots[0];
    expect(slot.plannedSets, isNotNull);
    expect(slot.plannedSets!.length, 3);
    expect(slot.plannedSets![0].weight, 20);
    expect(slot.plannedSets![0].reps, 10);
    expect(slot.plannedSets![0].warmup, isTrue);
    expect(slot.plannedSets![0].restSeconds, 60);
    expect(slot.plannedSets![1].restSeconds, isNull);
    expect(slot.plannedSets![1].warmup, isFalse);
    expect(slot.plannedSets![2].weight, isNull);

    final weights = resolveWeek(restored, 1)[0][0].weights;
    expect(weights, [20, 100, null]);

    // старый JSON без plannedSets читается как раньше
    final legacy = decodeProgram(encodeProgram(Program(
      id: 'legacy',
      name: 'legacy',
      weeks: 1,
      days: [
        ProgramDay(name: 'd', slots: [
          ExerciseSlot(
            exercise: Exercises.bench,
            scheme: const SetScheme(sets: 3, reps: '5'),
            fixedWeight: 60,
          ),
        ]),
      ],
    )));
    expect(legacy.days[0].slots[0].plannedSets, isNull);
  });

  test('бэкап: журнал тренировок-замеров переживает экспорт/импорт',
      () async {
    final db1 = AppDatabase.forTesting(NativeDatabase.memory());
    final repo1 = GymRepository(db1);
    final workoutId = await repo1.logWorkout(
      programId: 'unique-test-1',
      week: 1,
      dayIndex: 0,
      date: DateTime(2026, 12, 20),
      sets: const [
        LoggedSet(
            exerciseId: 'bench', setIndex: 9, weight: 125, reps: 1,
            isWork: true),
      ],
    );
    await repo1.addTestWorkout(
      date: DateTime(2026, 12, 20),
      exerciseId: 'bench',
      target1Rm: 125,
      resultWeight: 125,
      resultReps: 1,
      bodyWeight: 90.5,
      note: 'после недели отдыха',
      workoutId: workoutId,
    );
    await repo1.addTestWorkout(
      date: DateTime(2026, 12, 21),
      exerciseId: 'bench',
      resultWeight: 60,
      resultReps: 5,
      workoutId: workoutId,
      mode: '5rm',
    );

    final json = await exportBackupJson(db1);
    final db2 = AppDatabase.forTesting(NativeDatabase.memory());
    await importBackupJson(db2, json);
    final repo2 = GymRepository(db2);

    final rows = await repo2.testWorkouts();
    expect(rows.length, 2);
    final rm1 = rows.firstWhere((r) => r.mode == '1rm');
    expect(rm1.resultWeight, 125);
    expect(rm1.resultReps, 1);
    expect(rm1.target1Rm, 125);
    expect(rm1.bodyWeight, 90.5);
    expect(rm1.note, 'после недели отдыха');
    expect(rm1.workoutId, workoutId);
    final rm5 = rows.firstWhere((r) => r.mode == '5rm');
    expect(rm5.resultWeight, 60);
    expect(rm5.resultReps, 5);

    // удаление тренировки из истории оставляет запись журнала без ссылки
    await repo2.deleteWorkout(workoutId);
    final after = await repo2.testWorkouts();
    expect(after.length, 2);
    expect(after.every((r) => r.workoutId == null), isTrue);

    await db1.close();
    await db2.close();
  });
}
