import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

void main() {
  test('удаление программы снимает её планы и черновики, журнал остаётся',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    final program = Program(
      id: 'del-test',
      name: 'Удаление',
      weeks: 2,
      days: [
        ProgramDay(name: 'Пн', slots: [
          ExerciseSlot(
              exercise: Exercises.bench,
              scheme: SetScheme.matrix5x5,
              anchor: 85),
        ]),
      ],
    );
    await repo.saveProgram(program);
    final plan1 = await repo.addPlan(
        programId: 'del-test',
        week: 1,
        dayIndex: 0,
        date: DateTime(2026, 12, 14, 18));
    final plan2 = await repo.addPlan(
        programId: 'del-test',
        week: 2,
        dayIndex: 0,
        date: DateTime(2026, 12, 21, 18));
    await repo.addPlan(
        programId: 'other',
        week: 1,
        dayIndex: 0,
        date: DateTime(2026, 12, 15, 18));
    await repo.saveDraft(
      key: 'del-test',
      programId: 'del-test',
      week: 1,
      dayIndex: 0,
      stateJson: '{}',
    );
    await repo.logWorkout(
      programId: 'del-test',
      week: 1,
      dayIndex: 0,
      date: DateTime(2026, 12, 7),
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 2, weight: 75, reps: 5),
      ],
    );

    final removed = await repo.deleteProgram('del-test');
    expect(removed, containsAll([plan1, plan2]));
    expect(removed.length, 2);
    final plans = await repo.allPlans();
    expect(plans.single.programId, 'other');
    expect(await repo.draftByKey('del-test'), isNull);
    expect(await repo.program('del-test'), isNull);
    expect(await repo.workouts(programId: 'del-test'), hasLength(1));
  });
}
