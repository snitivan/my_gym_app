import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/data/backup.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

void main() {
  test('бэкап сохраняет фото и признаки сетов; импорт очищает черновики',
      () async {
    final source = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = GymRepository(source);
    final workoutId = await repo.logWorkout(
      programId: 'p',
      week: 5,
      dayIndex: 0,
      date: DateTime(2026, 12, 12),
      sets: const [
        LoggedSet(
            exerciseId: 'bench',
            setIndex: 0,
            weight: 85,
            reps: 4,
            forced: true,
            isWork: true),
      ],
    );
    await repo.addPhoto(
      workoutId: workoutId,
      exerciseId: 'bench',
      bytes: Uint8List.fromList([1, 2, 3, 4]),
    );
    final json = await exportBackupJson(source);
    await source.close();

    final target = AppDatabase.forTesting(NativeDatabase.memory());
    final targetRepo = GymRepository(target);
    await targetRepo.saveDraft(
      key: 'stale',
      programId: 'stale',
      week: 1,
      dayIndex: 0,
      stateJson: '{}',
    );
    await importBackupJson(target, json);

    final sets = await targetRepo.setsForWorkout(workoutId);
    expect(sets.single.forced, isTrue);
    expect(sets.single.isWork, isTrue);
    final photos = await targetRepo.photosForWorkout(workoutId);
    expect(photos.single.bytes, [1, 2, 3, 4]);
    expect(await targetRepo.allDrafts(), isEmpty);
    await target.close();
  });
}
