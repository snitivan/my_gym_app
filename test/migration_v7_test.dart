import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

const _v6Sql = '''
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
  forced INTEGER NOT NULL DEFAULT 0, is_work INTEGER NULL);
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
CREATE TABLE exercise_photos (
  id INTEGER PRIMARY KEY AUTOINCREMENT, draft_key TEXT NULL,
  workout_id INTEGER NULL REFERENCES workouts (id), exercise_id TEXT NOT NULL,
  bytes BLOB NOT NULL, created_at INTEGER NOT NULL);
CREATE TABLE workout_drafts (
  key TEXT NOT NULL PRIMARY KEY, program_id TEXT NOT NULL, week INTEGER NOT NULL,
  day_index INTEGER NOT NULL, date INTEGER NULL, state_json TEXT NOT NULL,
  updated_at INTEGER NOT NULL);
''';

class _V6User implements QueryExecutorUser {
  @override
  int get schemaVersion => 6;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

void main() {
  test('миграция v6→v7: данные целы, журнал тренировок-замеров работает',
      () async {
    final dir = Directory.systemTemp.createTempSync('drift_migration_v7');
    final file = File('${dir.path}/v6.sqlite');
    final raw = NativeDatabase(file);
    await raw.ensureOpen(_V6User());
    for (final statement in _v6Sql.split(';')) {
      if (statement.trim().isEmpty) continue;
      await raw.runCustom(statement, []);
    }
    await raw.runCustom('PRAGMA user_version = 6', []);
    await raw.runCustom(
        "INSERT INTO workouts (program_id, week, day_index, date, notes) "
        "VALUES ('p', 5, 0, 1765000000, '')",
        []);
    await raw.runCustom(
        "INSERT INTO set_logs (workout_id, exercise_id, set_index, weight, reps, forced, is_work) "
        "VALUES (1, 'bench', 2, 85, 5, 1, 1)",
        []);
    await raw.runCustom(
        "INSERT INTO max_tests (exercise_id, weight, reps, date, note) "
        "VALUES ('bench', 110, 4, 1765000000, '')",
        []);
    await raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    final repo = GymRepository(db);

    // старые данные на месте
    final old = await repo.setsForWorkout(1);
    expect(old.single.weight, 85);
    expect(old.single.isWork, isTrue);
    expect((await repo.maxTests(exerciseId: 'bench')).single.weight, 110);

    // новая таблица после миграции
    expect(await repo.testWorkouts(), isEmpty);
    await repo.addTestWorkout(
      date: DateTime(2026, 12, 20),
      exerciseId: 'bench',
      target1Rm: 125,
      resultWeight: 125,
      resultReps: 1,
      bodyWeight: 90,
      workoutId: 1,
    );
    final rows = await repo.testWorkouts();
    expect(rows.single.bodyWeight, 90);
    expect(rows.single.workoutId, 1);

    await db.close();
    dir.deleteSync(recursive: true);
  });
}
