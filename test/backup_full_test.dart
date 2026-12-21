import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/backup.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

void main() {
  test('полный бэкап v2: замеры, комментарии, планы, шаблоны и медиа',
      () async {
    final db1 = AppDatabase.forTesting(NativeDatabase.memory());
    final repo1 = GymRepository(db1);
    final program = Program(
      id: 'full-backup',
      name: 'Полный бэкап',
      weeks: 13,
      days: [
        ProgramDay(name: 'День 1', slots: [
          ExerciseSlot(
            exercise: Exercises.bench,
            scheme: const SetScheme(sets: 3, reps: '5'),
            anchor: 85,
          ),
        ]),
      ],
    );
    await repo1.saveProgram(program);
    await repo1.archiveProgram(program.id);
    final workoutId = await repo1.logWorkout(
      programId: program.id,
      week: 1,
      dayIndex: 0,
      date: DateTime(2026, 12, 21),
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 0, weight: 85, reps: 5),
      ],
      comments: const {'bench': 'тяжело'},
    );
    await repo1.addMaxTest(
      exerciseId: 'bench',
      weight: 125,
      reps: 1,
      date: DateTime(2026, 12, 21),
      note: 'замер 1RM',
    );
    await repo1.addTestWorkout(
      date: DateTime(2026, 12, 21),
      exerciseId: 'bench',
      resultWeight: 60,
      resultReps: 5,
      mode: '5rm',
      workoutId: workoutId,
    );
    await repo1.addPlan(
      programId: program.id,
      week: 2,
      dayIndex: 0,
      date: DateTime(2026, 12, 28, 18),
    );
    final videoBytes = Uint8List.fromList([9, 8, 7, 6]);
    await repo1.addPhoto(
      workoutId: workoutId,
      exerciseId: 'bench',
      bytes: videoBytes,
      kind: 'video',
    );
    await repo1.addPhoto(
      workoutId: workoutId,
      exerciseId: 'bench',
      bytes: Uint8List.fromList([1, 2]),
    );
    await repo1.saveTemplate(Program(
      id: 'template-backup',
      name: 'Шаблон бэкапа',
      weeks: 1,
      days: [
        ProgramDay(name: 'Шаблон', slots: [
          ExerciseSlot(
            exercise: Exercises.squat,
            scheme: const SetScheme(sets: 3, reps: '5'),
            fixedWeight: 100,
          ),
        ]),
      ],
    ));
    await repo1.setSetting('weightIncrement', '2.5');

    final json = await exportBackupJson(db1);
    expect(jsonDecode(json)['version'], 2);

    final db2 = AppDatabase.forTesting(NativeDatabase.memory());
    await importBackupJson(db2, json);
    final repo2 = GymRepository(db2);

    expect((await repo2.maxTests()).single.weight, 125);
    expect((await repo2.testWorkouts()).single.mode, '5rm');
    expect((await repo2.allPlans()).single.week, 2);
    expect((await repo2.templates()).single.name, 'Шаблон бэкапа');
    expect(await repo2.setting('weightIncrement'), '2.5');
    expect(await repo2.commentsForWorkout(workoutId), {'bench': 'тяжело'});
    expect((await repo2.programMeta(program.id))?.archivedAt, isNotNull);

    final media = await repo2.photosForWorkout(workoutId);
    expect(media, hasLength(2));
    final video = media.firstWhere((m) => m.kind == 'video');
    expect(video.bytes, videoBytes);
    expect(media.firstWhere((m) => m.kind == 'photo').bytes, [1, 2]);

    await db1.close();
    await db2.close();
  });

  test('импорт старого бэкапа v1 остаётся совместимым', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    const v1 = '{"version":1,"programs":[],"workouts":[],"setLogs":[],'
        '"settings":[{"key":"weightIncrement","value":"1"}]}';
    await importBackupJson(db, v1);
    final repo = GymRepository(db);
    expect(await repo.setting('weightIncrement'), '1');
    expect(await repo.templates(), isEmpty);
    expect(await repo.maxTests(), isEmpty);
    await db.close();
  });
}
