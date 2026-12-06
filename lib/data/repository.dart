import 'package:drift/drift.dart';

import '../core/program.dart';
import '../core/records.dart';
import '../core/serialization.dart';
import 'database.dart';

/// Сет для записи в журнал: план и факт.
class LoggedSet {
  const LoggedSet({
    required this.exerciseId,
    required this.setIndex,
    this.plannedWeight,
    this.weight,
    this.reps,
  });

  final String exerciseId;
  final int setIndex;
  final double? plannedWeight;
  final double? weight;
  final int? reps;
}

class GymRepository {
  GymRepository(this.db);

  final AppDatabase db;

  Future<List<Program>> programs() async {
    final rows = await db.select(db.programs).get();
    return [for (final row in rows) decodeProgram(row.structureJson)];
  }

  Future<Program?> program(String id) async {
    final row = await (db.select(db.programs)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : decodeProgram(row.structureJson);
  }

  /// Сохраняет программу и снимает версию, если структура изменилась.
  Future<void> saveProgram(Program program, {String versionLabel = ''}) async {
    final json = encodeProgram(program);
    final now = DateTime.now();
    final existing = await (db.select(db.programs)
          ..where((t) => t.id.equals(program.id)))
        .getSingleOrNull();
    if (existing == null) {
      await db.into(db.programs).insert(ProgramsCompanion.insert(
            id: program.id,
            name: program.name,
            weeks: program.weeks,
            restDaysAfter: Value(program.restDaysAfter),
            description: Value(program.description),
            structureJson: json,
            createdAt: now,
            updatedAt: now,
          ));
    } else {
      await (db.update(db.programs)..where((t) => t.id.equals(program.id)))
          .write(ProgramsCompanion(
        name: Value(program.name),
        weeks: Value(program.weeks),
        restDaysAfter: Value(program.restDaysAfter),
        description: Value(program.description),
        structureJson: Value(json),
        updatedAt: Value(now),
      ));
    }

    final latest = await (db.select(db.programVersions)
          ..where((t) => t.programId.equals(program.id))
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(1))
        .getSingleOrNull();
    if (latest == null || latest.structureJson != json) {
      await db.into(db.programVersions).insert(ProgramVersionsCompanion.insert(
            programId: program.id,
            structureJson: json,
            label: Value(versionLabel),
            createdAt: now,
          ));
    }
  }

  /// Версии программы, новые первыми.
  Future<List<Program>> programVersions(String programId) async {
    final rows = await programVersionRows(programId);
    return [for (final row in rows) decodeProgram(row.structureJson)];
  }

  /// Версии с метаданными (дата, подпись) — для экрана истории.
  Future<List<ProgramVersionRow>> programVersionRows(String programId) =>
      (db.select(db.programVersions)
            ..where((t) => t.programId.equals(programId))
            ..orderBy([(t) => OrderingTerm.desc(t.id)]))
          .get();

  Future<void> deleteProgram(String id) async {
    await (db.delete(db.programVersions)
          ..where((t) => t.programId.equals(id)))
        .go();
    await (db.delete(db.programs)..where((t) => t.id.equals(id))).go();
  }

  Future<int> logWorkout({
    required String programId,
    required int week,
    required int dayIndex,
    required DateTime date,
    String notes = '',
    required List<LoggedSet> sets,
  }) {
    return db.transaction(() async {
      final workoutId = await db.into(db.workouts).insert(WorkoutsCompanion.insert(
            programId: programId,
            week: week,
            dayIndex: dayIndex,
            date: date,
            notes: Value(notes),
          ));
      for (final set in sets) {
        await db.into(db.setLogs).insert(SetLogsCompanion.insert(
              workoutId: workoutId,
              exerciseId: set.exerciseId,
              setIndex: set.setIndex,
              plannedWeight: Value(set.plannedWeight),
              weight: Value(set.weight),
              reps: Value(set.reps),
            ));
      }
      return workoutId;
    });
  }

  Future<List<WorkoutRow>> workouts({String? programId}) {
    final query = db.select(db.workouts)
      ..orderBy([(t) => OrderingTerm.desc(t.date)]);
    if (programId != null) {
      query.where((t) => t.programId.equals(programId));
    }
    return query.get();
  }

  Future<List<SetLogRow>> setsForWorkout(int workoutId) =>
      (db.select(db.setLogs)
            ..where((t) => t.workoutId.equals(workoutId))
            ..orderBy([(t) => OrderingTerm.asc(t.setIndex)]))
          .get();

  /// Фактические сеты упражнения для истории и рекордов.
  Future<List<SetLog>> setsForExercise(String exerciseId) async {
    final query = db.select(db.setLogs).join([
      innerJoin(db.workouts, db.workouts.id.equalsExp(db.setLogs.workoutId)),
    ])
      ..where(db.setLogs.exerciseId.equals(exerciseId) &
          db.setLogs.weight.isNotNull() &
          db.setLogs.reps.isNotNull());
    final rows = await query.get();
    return [
      for (final row in rows)
        SetLog(
          weight: row.readTable(db.setLogs).weight!,
          reps: row.readTable(db.setLogs).reps!,
          date: row.readTable(db.workouts).date,
        ),
    ];
  }

  /// Упражнения, по которым есть фактические записи (для экрана рекордов).
  Future<List<String>> loggedExerciseIds() async {
    final query = db.selectOnly(db.setLogs)
      ..addColumns([db.setLogs.exerciseId])
      ..where(db.setLogs.weight.isNotNull())
      ..groupBy([db.setLogs.exerciseId]);
    final rows = await query.get();
    return [for (final row in rows) row.read(db.setLogs.exerciseId)!];
  }

  Future<String?> setting(String key) async {
    final row = await (db.select(db.settings)
          ..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setSetting(String key, String value) => db
      .into(db.settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
}
