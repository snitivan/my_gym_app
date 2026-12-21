import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

const _tablesCommon = '''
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

const _v8Sql = '''
$_tablesCommon
CREATE TABLE set_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT, workout_id INTEGER NOT NULL REFERENCES workouts (id),
  exercise_id TEXT NOT NULL, set_index INTEGER NOT NULL,
  planned_weight REAL NULL, weight REAL NULL, reps INTEGER NULL,
  forced INTEGER NOT NULL DEFAULT 0, is_work INTEGER NULL);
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
  workout_id INTEGER NULL REFERENCES workouts (id),
  mode TEXT NOT NULL DEFAULT '1rm');
''';

// v5: ещё нет exercise_photos / workout_drafts / test_workouts, set_logs без is_work
const _v5Sql = '''
$_tablesCommon
CREATE TABLE set_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT, workout_id INTEGER NOT NULL REFERENCES workouts (id),
  exercise_id TEXT NOT NULL, set_index INTEGER NOT NULL,
  planned_weight REAL NULL, weight REAL NULL, reps INTEGER NULL,
  forced INTEGER NOT NULL DEFAULT 0);
''';

class _VersionUser implements QueryExecutorUser {
  _VersionUser(this.schemaVersion);

  @override
  final int schemaVersion;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

Future<File> _seed(String sql, int version, String tag) async {
  final dir = Directory.systemTemp.createTempSync('drift_migration_$tag');
  final file = File('${dir.path}/$tag.sqlite');
  final raw = NativeDatabase(file);
  await raw.ensureOpen(_VersionUser(version));
  for (final statement in sql.split(';')) {
    if (statement.trim().isEmpty) continue;
    await raw.runCustom(statement, []);
  }
  await raw.runCustom('PRAGMA user_version = $version', []);
  await raw.close();
  return file;
}

void main() {
  test('миграция v8→v9: kind медиа добавляется, шаблоны работают', () async {
    final file = await _seed(_v8Sql, 8, 'v8');
    final raw = NativeDatabase(file);
    await raw.ensureOpen(_VersionUser(8));
    await raw.runCustom(
        "INSERT INTO exercise_photos (exercise_id, bytes, created_at) "
        "VALUES ('bench', x'0102', 1765000000)",
        []);
    await raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    final repo = GymRepository(db);

    final photos = await repo.photosForWorkout(0);
    expect(photos, isEmpty);
    final all = await db.select(db.exercisePhotos).get();
    expect(all.single.kind, 'photo');

    final template = Program(
      id: 'template-mig',
      name: 'Шаблон миграции',
      weeks: 1,
      days: [
        ProgramDay(name: 'Шаблон', slots: [
          ExerciseSlot(
            exercise: Exercises.bench,
            scheme: const SetScheme(sets: 3, reps: '5'),
            fixedWeight: 80,
          ),
        ]),
      ],
    );
    await repo.saveTemplate(template);
    final templates = await repo.templates();
    expect(templates.single.name, 'Шаблон миграции');

    await db.close();
    file.parent.deleteSync(recursive: true);
  });

  test('миграция v5→v9: exercise_photos создаётся сразу с kind', () async {
    final file = await _seed(_v5Sql, 5, 'v5');
    final db = AppDatabase.forTesting(NativeDatabase(file));
    final repo = GymRepository(db);

    final id = await repo.addPhoto(
      workoutId: null,
      exerciseId: 'bench',
      bytes: Uint8List.fromList([1, 2, 3]),
      kind: 'video',
    );
    final row = await (db.select(db.exercisePhotos)
          ..where((t) => t.id.equals(id)))
        .getSingle();
    expect(row.kind, 'video');

    await repo.saveTemplate(Program(
      id: 'template-v5',
      name: 'Из v5',
      weeks: 1,
      days: [
        ProgramDay(name: 'Шаблон', slots: [
          ExerciseSlot(
            exercise: Exercises.squat,
            scheme: const SetScheme(sets: 3, reps: '5'),
          ),
        ]),
      ],
    ));
    expect((await repo.templates()).single.id, 'template-v5');

    await db.close();
    file.parent.deleteSync(recursive: true);
  });
}
