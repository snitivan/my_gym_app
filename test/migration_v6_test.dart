import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

const _v5Sql = '''
CREATE TABLE programs (
  id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, weeks INTEGER NOT NULL,
  rest_days_after INTEGER NOT NULL DEFAULT 0, description TEXT NOT NULL DEFAULT '',
  structure_json TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
  started_at INTEGER NULL, completed_at INTEGER NULL, archived_at INTEGER NULL);
CREATE TABLE program_versions (
  id INTEGER PRIMARY KEY AUTOINCREMENT, program_id TEXT NOT NULL REFERENCES programs (id),
  structure_json TEXT NOT NULL, label TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL);
CREATE TABLE workouts (
  id INTEGER PRIMARY KEY AUTOINCREMENT, program_id TEXT NOT NULL, week INTEGER NOT NULL,
  day_index INTEGER NOT NULL, date INTEGER NOT NULL, notes TEXT NOT NULL DEFAULT '');
CREATE TABLE set_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT, workout_id INTEGER NOT NULL REFERENCES workouts (id),
  exercise_id TEXT NOT NULL, set_index INTEGER NOT NULL,
  planned_weight REAL NULL, weight REAL NULL, reps INTEGER NULL,
  forced INTEGER NOT NULL DEFAULT 0);
CREATE TABLE exercise_comments (
  workout_id INTEGER NOT NULL REFERENCES workouts (id), exercise_id TEXT NOT NULL,
  comment TEXT NOT NULL, PRIMARY KEY (workout_id, exercise_id));
CREATE TABLE max_tests (
  id INTEGER PRIMARY KEY AUTOINCREMENT, exercise_id TEXT NOT NULL, weight REAL NOT NULL,
  reps INTEGER NOT NULL, date INTEGER NOT NULL, note TEXT NOT NULL DEFAULT '');
CREATE TABLE settings (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE planned_workouts (
  id INTEGER PRIMARY KEY AUTOINCREMENT, program_id TEXT NOT NULL, week INTEGER NOT NULL,
  day_index INTEGER NOT NULL, date INTEGER NOT NULL, note TEXT NOT NULL DEFAULT '');
''';

class _V5User implements QueryExecutorUser {
  @override
  int get schemaVersion => 5;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

void main() {
  test('миграция v5→v6: данные целы, isWork/фото/черновики работают',
      () async {
    final dir = Directory.systemTemp.createTempSync('drift_migration_v6');
    final file = File('${dir.path}/v5.sqlite');
    final raw = NativeDatabase(file);
    await raw.ensureOpen(_V5User());
    for (final statement in _v5Sql.split(';')) {
      if (statement.trim().isEmpty) continue;
      await raw.runCustom(statement, []);
    }
    await raw.runCustom('PRAGMA user_version = 5', []);
    await raw.runCustom(
        "INSERT INTO workouts (program_id, week, day_index, date, notes) "
        "VALUES ('p', 5, 0, 1765000000, '')",
        []);
    await raw.runCustom(
        "INSERT INTO set_logs (workout_id, exercise_id, set_index, weight, reps, forced) "
        "VALUES (1, 'bench', 2, 85, 5, 1)",
        []);
    await raw.runCustom(
        "INSERT INTO planned_workouts (program_id, week, day_index, date, note) "
        "VALUES ('p', 6, 0, 1765600000, 'заметка')",
        []);
    await raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    final repo = GymRepository(db);

    // старые данные на месте, isWork у старых записей не задан
    final old = await repo.setsForWorkout(1);
    expect(old.single.weight, 85);
    expect(old.single.forced, isTrue);
    expect(old.single.isWork, isNull);
    expect((await repo.allPlans()).single.note, 'заметка');

    // новые возможности после миграции
    await repo.logWorkout(
      programId: 'p',
      week: 6,
      dayIndex: 0,
      date: DateTime(2026, 12, 12),
      sets: const [
        LoggedSet(
            exerciseId: 'bench', setIndex: 0, weight: 87.5, reps: 5,
            isWork: true),
      ],
    );
    final workouts = await repo.workouts();
    final fresh = await repo.setsForWorkout(workouts.first.id);
    expect(fresh.single.isWork, isTrue);

    await repo.saveDraft(
      key: 'p',
      programId: 'p',
      week: 6,
      dayIndex: 0,
      stateJson: '{"week":6}',
    );
    expect((await repo.draftByKey('p'))?.week, 6);
    await repo.addPhoto(
      draftKey: 'p',
      exerciseId: 'bench',
      bytes: Uint8List.fromList([9, 8, 7]),
    );
    expect(await repo.photosForDraft('p'), hasLength(1));

    await db.close();
    dir.deleteSync(recursive: true);
  });
}
