import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

const _v1Sql = '''
CREATE TABLE programs (
  id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, weeks INTEGER NOT NULL,
  rest_days_after INTEGER NOT NULL DEFAULT 0, description TEXT NOT NULL DEFAULT '',
  structure_json TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
CREATE TABLE program_versions (
  id INTEGER PRIMARY KEY AUTOINCREMENT, program_id TEXT NOT NULL REFERENCES programs (id),
  structure_json TEXT NOT NULL, label TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL);
CREATE TABLE workouts (
  id INTEGER PRIMARY KEY AUTOINCREMENT, program_id TEXT NOT NULL, week INTEGER NOT NULL,
  day_index INTEGER NOT NULL, date INTEGER NOT NULL, notes TEXT NOT NULL DEFAULT '');
CREATE TABLE set_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT, workout_id INTEGER NOT NULL REFERENCES workouts (id),
  exercise_id TEXT NOT NULL, set_index INTEGER NOT NULL,
  planned_weight REAL NULL, weight REAL NULL, reps INTEGER NULL);
CREATE TABLE settings (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL);
''';

class _V1User implements QueryExecutorUser {
  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

void main() {
  test('миграция v1→v2 сохраняет данные и добавляет новые поля/таблицы',
      () async {
    final dir = Directory.systemTemp.createTempSync('drift_migration');
    final file = File('${dir.path}/v1.sqlite');
    final raw = NativeDatabase(file);
    await raw.ensureOpen(_V1User());
    // схема v1, как её создала предыдущая версия приложения
    for (final statement in _v1Sql.split(';')) {
      if (statement.trim().isEmpty) continue;
      await raw.runCustom(statement, []);
    }
    await raw.runCustom('PRAGMA user_version = 1', []);
    await raw.runCustom(
        "INSERT INTO workouts (program_id, week, day_index, date, notes) "
        "VALUES ('p', 5, 0, 1765000000, '')",
        []);
    await raw.runCustom(
        "INSERT INTO set_logs (workout_id, exercise_id, set_index, weight, reps) "
        "VALUES (1, 'bench', 2, 85, 5)",
        []);
    await raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    final repo = GymRepository(db);

    // старые данные на месте
    final sets = await repo.setsForWorkout(1);
    expect(sets.length, 1);
    expect(sets.single.weight, 85);
    expect(sets.single.forced, isFalse);

    // новые возможности работают после миграции
    await repo.updateSetLog(1, forced: true);
    expect((await repo.setsForWorkout(1)).single.forced, isTrue);
    await repo.logWorkout(
      programId: 'p',
      week: 6,
      dayIndex: 0,
      date: DateTime(2026, 12, 7),
      sets: const [LoggedSet(exerciseId: 'bench', setIndex: 2, weight: 87.5, reps: 5)],
      comments: {'bench': 'пошло легче'},
    );
    final workouts = await repo.workouts();
    expect(workouts.length, 2);
    expect(await repo.commentsForWorkout(workouts.first.id),
        {'bench': 'пошло легче'});
    await repo.addMaxTest(
        exerciseId: 'bench', weight: 100, reps: 1, date: DateTime(2026, 12, 7));
    expect(await repo.maxTests(), hasLength(1));
    await db.close();
    dir.deleteSync(recursive: true);
  });
}
