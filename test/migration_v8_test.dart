import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

const _v7Sql = '''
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
CREATE TABLE test_workouts (
  id INTEGER PRIMARY KEY AUTOINCREMENT, date INTEGER NOT NULL, exercise_id TEXT NOT NULL,
  target1_rm REAL NULL, result_weight REAL NOT NULL, result_reps INTEGER NOT NULL,
  body_weight REAL NULL, note TEXT NOT NULL DEFAULT '',
  workout_id INTEGER NULL REFERENCES workouts (id));
''';

class _V7User implements QueryExecutorUser {
  @override
  int get schemaVersion => 7;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

void main() {
  test('миграция v7→v8: mode добавляется, старые записи = 1rm', () async {
    final dir = Directory.systemTemp.createTempSync('drift_migration_v8');
    final file = File('${dir.path}/v7.sqlite');
    final raw = NativeDatabase(file);
    await raw.ensureOpen(_V7User());
    for (final statement in _v7Sql.split(';')) {
      if (statement.trim().isEmpty) continue;
      await raw.runCustom(statement, []);
    }
    await raw.runCustom('PRAGMA user_version = 7', []);
    await raw.runCustom(
        "INSERT INTO test_workouts (date, exercise_id, result_weight, result_reps) "
        "VALUES (1765000000, 'bench', 125, 1)",
        []);
    await raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    final repo = GymRepository(db);

    final old = await repo.testWorkouts();
    expect(old.single.mode, '1rm');
    expect(old.single.resultWeight, 125);

    await repo.addTestWorkout(
      date: DateTime(2026, 12, 21),
      exerciseId: 'bench',
      resultWeight: 60,
      resultReps: 5,
      mode: '5rm',
    );
    final rows = await repo.testWorkouts();
    expect(rows.first.mode, '5rm');
    expect(rows.first.resultReps, 5);

    await db.close();
    dir.deleteSync(recursive: true);
  });
}
