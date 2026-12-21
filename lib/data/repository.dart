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
    this.forced = false,
    this.isWork = false,
  });

  final String exerciseId;
  final int setIndex;
  final double? plannedWeight;
  final double? weight;
  final int? reps;

  /// Зачёт выполненным при меньшем числе повторений (галочка).
  final bool forced;

  /// Рабочий сет матрицы — по нему проверяется завершение недели.
  final bool isWork;
}

/// Даты жизни цикла программы.
class ProgramMeta {
  const ProgramMeta({this.startedAt, this.completedAt, this.archivedAt});

  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime? archivedAt;
}

class GymRepository {
  GymRepository(this.db);

  final AppDatabase db;

  Future<List<Program>> programs({bool includeArchived = false}) async {
    final query = db.select(db.programs);
    if (!includeArchived) {
      query.where((t) => t.archivedAt.isNull());
    }
    final rows = await query.get();
    return [for (final row in rows) decodeProgram(row.structureJson)];
  }

  Future<ProgramMeta?> programMeta(String id) async {
    final row = await (db.select(db.programs)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null) return null;
    return ProgramMeta(
      startedAt: row.startedAt,
      completedAt: row.completedAt,
      archivedAt: row.archivedAt,
    );
  }

  Future<List<(Program, ProgramMeta)>> archivedPrograms() async {
    final rows = await (db.select(db.programs)
          ..where((t) => t.archivedAt.isNotNull())
          ..orderBy([(t) => OrderingTerm.desc(t.archivedAt)]))
        .get();
    return [
      for (final row in rows)
        (
          decodeProgram(row.structureJson),
          ProgramMeta(
            startedAt: row.startedAt,
            completedAt: row.completedAt,
            archivedAt: row.archivedAt,
          ),
        ),
    ];
  }

  Future<void> setCycleStart(String id, DateTime date) async {
    final row = await (db.select(db.programs)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null || row.startedAt != null) return;
    await (db.update(db.programs)..where((t) => t.id.equals(id)))
        .write(ProgramsCompanion(startedAt: Value(date)));
  }

  Future<void> completeCycle(String id, DateTime date) async {
    await (db.update(db.programs)..where((t) => t.id.equals(id)))
        .write(ProgramsCompanion(
      completedAt: Value(date),
      archivedAt: Value(date),
    ));
  }

  Future<void> archiveProgram(String id) async {
    await (db.update(db.programs)..where((t) => t.id.equals(id)))
        .write(ProgramsCompanion(archivedAt: Value(DateTime.now())));
  }

  Future<void> unarchiveProgram(String id) async {
    await (db.update(db.programs)..where((t) => t.id.equals(id)))
        .write(const ProgramsCompanion(archivedAt: Value(null)));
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

  /// Удаляет программу вместе с её планами в календаре и черновиками.
  /// Возвращает id удалённых планов — вызывающий код отменяет их напоминания.
  /// Журнал и рекорды остаются.
  Future<List<int>> deleteProgram(String id) async {
    final planIds = await deletePlansForProgram(id);
    final drafts = await (db.select(db.workoutDrafts)
          ..where((t) => t.programId.equals(id)))
        .get();
    for (final draft in drafts) {
      await deleteDraft(draft.key);
    }
    await (db.delete(db.programVersions)
          ..where((t) => t.programId.equals(id)))
        .go();
    await (db.delete(db.programs)..where((t) => t.id.equals(id))).go();
    return planIds;
  }

  Future<int> logWorkout({
    required String programId,
    required int week,
    required int dayIndex,
    required DateTime date,
    String notes = '',
    required List<LoggedSet> sets,
    Map<String, String> comments = const {},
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
              forced: Value(set.forced),
              isWork: Value(set.isWork),
            ));
      }
      for (final entry in comments.entries) {
        if (entry.value.trim().isEmpty) continue;
        await db.into(db.exerciseComments).insert(
            ExerciseCommentsCompanion.insert(
              workoutId: workoutId,
              exerciseId: entry.key,
              comment: entry.value.trim(),
            ));
      }
      return workoutId;
    });
  }

  Future<Map<String, String>> commentsForWorkout(int workoutId) async {
    final rows = await (db.select(db.exerciseComments)
          ..where((t) => t.workoutId.equals(workoutId)))
        .get();
    return {for (final r in rows) r.exerciseId: r.comment};
  }

  Future<void> deleteWorkout(int id) async {
    await (db.update(db.testWorkouts)
          ..where((t) => t.workoutId.equals(id)))
        .write(const TestWorkoutsCompanion(workoutId: Value(null)));
    await (db.delete(db.setLogs)..where((t) => t.workoutId.equals(id))).go();
    await (db.delete(db.exerciseComments)
          ..where((t) => t.workoutId.equals(id)))
        .go();
    await (db.delete(db.exercisePhotos)
          ..where((t) => t.workoutId.equals(id)))
        .go();
    await (db.delete(db.workouts)..where((t) => t.id.equals(id))).go();
  }

  Future<void> clearWorkouts() async {
    await db
        .update(db.testWorkouts)
        .write(const TestWorkoutsCompanion(workoutId: Value(null)));
    await db.delete(db.setLogs).go();
    await db.delete(db.exerciseComments).go();
    await db.delete(db.exercisePhotos).go();
    await db.delete(db.workoutDrafts).go();
    await db.delete(db.workouts).go();
  }

  Future<void> updateWorkoutMeta(int id,
      {DateTime? date, String? notes}) async {
    await (db.update(db.workouts)..where((t) => t.id.equals(id))).write(
        WorkoutsCompanion(
      date: date == null ? const Value.absent() : Value(date),
      notes: notes == null ? const Value.absent() : Value(notes),
    ));
  }

  Future<void> updateSetLog(int id,
      {double? weight, int? reps, bool? forced}) async {
    await (db.update(db.setLogs)..where((t) => t.id.equals(id))).write(
        SetLogsCompanion(
      weight: Value(weight),
      reps: Value(reps),
      forced: forced == null ? const Value.absent() : Value(forced),
    ));
  }

  Future<int> addMaxTest({
    required String exerciseId,
    required double weight,
    required int reps,
    required DateTime date,
    String note = '',
  }) =>
      db.into(db.maxTests).insert(MaxTestsCompanion.insert(
            exerciseId: exerciseId,
            weight: weight,
            reps: reps,
            date: date,
            note: Value(note),
          ));

  Future<List<MaxTestRow>> maxTests({String? exerciseId}) {
    final query = db.select(db.maxTests)
      ..orderBy([(t) => OrderingTerm.desc(t.date)]);
    if (exerciseId != null) {
      query.where((t) => t.exerciseId.equals(exerciseId));
    }
    return query.get();
  }

  Future<void> deleteMaxTest(int id) =>
      (db.delete(db.maxTests)..where((t) => t.id.equals(id))).go();

  // ---- журнал тренировок-замеров 1RM ----

  Future<int> addTestWorkout({
    required DateTime date,
    required String exerciseId,
    double? target1Rm,
    required double resultWeight,
    required int resultReps,
    double? bodyWeight,
    String note = '',
    int? workoutId,
    String mode = '1rm',
  }) =>
      db.into(db.testWorkouts).insert(TestWorkoutsCompanion.insert(
            date: date,
            exerciseId: exerciseId,
            target1Rm: Value(target1Rm),
            resultWeight: resultWeight,
            resultReps: resultReps,
            bodyWeight: Value(bodyWeight),
            note: Value(note),
            workoutId: Value(workoutId),
            mode: Value(mode),
          ));

  Future<List<TestWorkoutRow>> testWorkouts({String? exerciseId}) {
    final query = db.select(db.testWorkouts)
      ..orderBy([(t) => OrderingTerm.desc(t.date)]);
    if (exerciseId != null) {
      query.where((t) => t.exerciseId.equals(exerciseId));
    }
    return query.get();
  }

  Future<void> deleteTestWorkout(int id) =>
      (db.delete(db.testWorkouts)..where((t) => t.id.equals(id))).go();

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
          programId: row.readTable(db.workouts).programId,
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

  // ---- шаблоны разовых тренировок ----

  Future<List<Program>> templates() async {
    final rows = await (db.select(db.workoutTemplates)
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .get();
    return [for (final row in rows) decodeProgram(row.structureJson)];
  }

  Future<void> saveTemplate(Program template) async {
    final json = encodeProgram(template);
    final now = DateTime.now();
    final existing = await (db.select(db.workoutTemplates)
          ..where((t) => t.id.equals(template.id)))
        .getSingleOrNull();
    if (existing == null) {
      await db.into(db.workoutTemplates).insert(
          WorkoutTemplatesCompanion.insert(
            id: template.id,
            name: template.name,
            structureJson: json,
            createdAt: now,
            updatedAt: now,
          ));
    } else {
      await (db.update(db.workoutTemplates)
            ..where((t) => t.id.equals(template.id)))
          .write(WorkoutTemplatesCompanion(
        name: Value(template.name),
        structureJson: Value(json),
        updatedAt: Value(now),
      ));
    }
  }

  Future<void> deleteTemplate(String id) =>
      (db.delete(db.workoutTemplates)..where((t) => t.id.equals(id))).go();

  Future<String?> setting(String key) async {
    final row = await (db.select(db.settings)
          ..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setSetting(String key, String value) => db
      .into(db.settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));

  // ---- запланированные тренировки ----

  Future<int> addPlan({
    required String programId,
    required int week,
    required int dayIndex,
    required DateTime date,
    String note = '',
  }) =>
      db.into(db.plannedWorkouts).insert(PlannedWorkoutsCompanion.insert(
            programId: programId,
            week: week,
            dayIndex: dayIndex,
            date: date,
            note: Value(note),
          ));

  Future<void> updatePlan(int id,
      {DateTime? date, int? dayIndex, String? note}) async {
    await (db.update(db.plannedWorkouts)..where((t) => t.id.equals(id)))
        .write(PlannedWorkoutsCompanion(
      date: date == null ? const Value.absent() : Value(date),
      dayIndex: dayIndex == null ? const Value.absent() : Value(dayIndex),
      note: note == null ? const Value.absent() : Value(note),
    ));
  }

  Future<List<PlannedWorkoutRow>> allPlans() =>
      (db.select(db.plannedWorkouts)
            ..orderBy([(t) => OrderingTerm.asc(t.date)]))
          .get();

  Future<List<PlannedWorkoutRow>> plansForDay(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    return (db.select(db.plannedWorkouts)
          ..where((t) =>
              t.date.isBiggerOrEqualValue(start) &
              t.date.isSmallerThanValue(end))
          ..orderBy([(t) => OrderingTerm.asc(t.date)]))
        .get();
  }

  Future<List<PlannedWorkoutRow>> plansForProgramWeekDay(
          String programId, int week, int dayIndex) =>
      (db.select(db.plannedWorkouts)
            ..where((t) =>
                t.programId.equals(programId) &
                t.week.equals(week) &
                t.dayIndex.equals(dayIndex))
            ..orderBy([(t) => OrderingTerm.asc(t.date)]))
          .get();

  Future<List<PlannedWorkoutRow>> plansAfter(String programId, DateTime date) =>
      (db.select(db.plannedWorkouts)
            ..where((t) =>
                t.programId.equals(programId) &
                t.date.isBiggerThanValue(date))
            ..orderBy([(t) => OrderingTerm.asc(t.date)]))
          .get();

  Future<void> deletePlan(int id) =>
      (db.delete(db.plannedWorkouts)..where((t) => t.id.equals(id))).go();

  /// Удаляет все планы программы (для перегенерации календаря).
  Future<List<int>> deletePlansForProgram(String programId) async {
    final rows = await (db.select(db.plannedWorkouts)
          ..where((t) => t.programId.equals(programId)))
        .get();
    for (final row in rows) {
      await deletePlan(row.id);
    }
    return [for (final row in rows) row.id];
  }

  // ---- черновики незавершённых тренировок ----

  Future<void> saveDraft({
    required String key,
    required String programId,
    required int week,
    required int dayIndex,
    DateTime? date,
    required String stateJson,
  }) =>
      db.into(db.workoutDrafts).insertOnConflictUpdate(
          WorkoutDraftsCompanion.insert(
            key: key,
            programId: programId,
            week: week,
            dayIndex: dayIndex,
            date: Value(date),
            stateJson: stateJson,
            updatedAt: DateTime.now(),
          ));

  Future<WorkoutDraftRow?> draftByKey(String key) =>
      (db.select(db.workoutDrafts)..where((t) => t.key.equals(key)))
          .getSingleOrNull();

  Future<List<WorkoutDraftRow>> allDrafts() =>
      (db.select(db.workoutDrafts)
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
          .get();

  /// Удаляет черновик вместе с его фото (уже привязанные к журналу не трогает).
  Future<void> deleteDraft(String key) async {
    await (db.delete(db.exercisePhotos)
          ..where((t) => t.draftKey.equals(key)))
        .go();
    await (db.delete(db.workoutDrafts)..where((t) => t.key.equals(key))).go();
  }

  // ---- фото упражнений ----

  Future<int> addPhoto({
    String? draftKey,
    int? workoutId,
    required String exerciseId,
    required Uint8List bytes,
    String kind = 'photo',
  }) =>
      db.into(db.exercisePhotos).insert(ExercisePhotosCompanion.insert(
            draftKey: Value(draftKey),
            workoutId: Value(workoutId),
            exerciseId: exerciseId,
            bytes: bytes,
            createdAt: DateTime.now(),
            kind: Value(kind),
          ));

  Future<List<ExercisePhotoRow>> photosForDraft(String draftKey) =>
      (db.select(db.exercisePhotos)
            ..where((t) => t.draftKey.equals(draftKey))
            ..orderBy([(t) => OrderingTerm.asc(t.id)]))
          .get();

  Future<List<ExercisePhotoRow>> photosForWorkout(int workoutId) =>
      (db.select(db.exercisePhotos)
            ..where((t) => t.workoutId.equals(workoutId))
            ..orderBy([(t) => OrderingTerm.asc(t.id)]))
          .get();

  Future<void> deletePhoto(int id) =>
      (db.delete(db.exercisePhotos)..where((t) => t.id.equals(id))).go();

  /// Переносит фото черновика в запись журнала при завершении тренировки.
  Future<void> attachPhotosToWorkout(String draftKey, int workoutId) =>
      (db.update(db.exercisePhotos)
            ..where((t) => t.draftKey.equals(draftKey)))
          .write(ExercisePhotosCompanion(
        workoutId: Value(workoutId),
        draftKey: const Value(null),
      ));

  /// Снимает планы, совпавшие с выполненной тренировкой (день календарный).
  Future<List<int>> deletePlansFor(
      String programId, int week, int dayIndex, DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final rows = await (db.select(db.plannedWorkouts)
          ..where((t) =>
              t.programId.equals(programId) &
              t.week.equals(week) &
              t.dayIndex.equals(dayIndex) &
              t.date.isBiggerOrEqualValue(start) &
              t.date.isSmallerThanValue(end)))
        .get();
    for (final row in rows) {
      await deletePlan(row.id);
    }
    return [for (final row in rows) row.id];
  }
}
