import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/core/serialization.dart';
import 'package:my_gym_app/data/backup.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

void main() {
  test('бэкап: экспорт и импорт в чистую БД сохраняют всё', () async {
    final db1 = AppDatabase.forTesting(NativeDatabase.memory());
    final repo1 = GymRepository(db1);
    final program = Program(
      id: 'backup-test',
      name: 'Бэкап тест',
      weeks: 14,
      days: [
        for (final day in StagePresets.stage1.days)
          ProgramDay(name: day.name, slots: [
            for (final slot in day.slots)
              ExerciseSlot(
                exercise: slot.exercise,
                scheme: slot.scheme,
                anchor: slot.exercise.id == 'bench' ? 85 : null,
              ),
          ]),
      ],
    );
    await repo1.saveProgram(program);
    final program2 = Program(
      id: program.id,
      name: program.name,
      weeks: program.weeks,
      restDaysAfter: program.restDaysAfter,
      description: 'вторая версия',
      days: program.days,
    );
    await repo1.saveProgram(program2, versionLabel: 'вторая');
    await repo1.logWorkout(
      programId: 'backup-test',
      week: 5,
      dayIndex: 0,
      date: DateTime(2026, 12, 6),
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 2, plannedWeight: 85, weight: 85, reps: 5),
        LoggedSet(exerciseId: 'bench', setIndex: 3, plannedWeight: 85, weight: 82.5, reps: 4),
      ],
    );
    await repo1.setSetting('currentWeek:backup-test', '6');

    final json = await exportBackupJson(db1);

    final db2 = AppDatabase.forTesting(NativeDatabase.memory());
    await importBackupJson(db2, json);
    final repo2 = GymRepository(db2);

    final restored = await repo2.program('backup-test');
    expect(restored, isNotNull);
    expect(encodeProgram(restored!), encodeProgram(program2));
    expect((await repo2.programVersions('backup-test')).length, 2);
    final workouts = await repo2.workouts();
    expect(workouts.length, 1);
    expect(workouts.single.week, 5);
    final sets = await repo2.setsForWorkout(workouts.single.id);
    expect(sets.length, 2);
    expect(sets[1].weight, 82.5);
    expect(sets[1].reps, 4);
    expect(await repo2.setting('currentWeek:backup-test'), '6');

    await db1.close();
    await db2.close();
  });

  test('импорт чужой версии бэкапа отклоняется', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    expect(
      () => importBackupJson(db, '{"version": 99}'),
      throwsFormatException,
    );
    await db.close();
  });
}
