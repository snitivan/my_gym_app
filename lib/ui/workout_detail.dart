import 'package:material_ui/material_ui.dart';

import '../core/program.dart';
import '../data/database.dart';
import '../data/repository.dart';

String fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

String fmtTime(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String fmtWeight(double? v) => v == null
    ? '—'
    : '${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString()} кг';

String exerciseName(Program? program, String exerciseId) {
  if (program != null) {
    for (final day in program.days) {
      for (final slot in day.slots) {
        if (slot.exercise.id == exerciseId) return slot.exercise.name;
      }
    }
  }
  return exerciseId;
}

/// Состав тренировки по матрице: «упражнение: разогрев1/разогрев2/рабочий × повторы».
List<String> sessionLines(Program program, int week, int dayIndex) {
  if (dayIndex < 0 || dayIndex >= program.days.length) return const [];
  final resolved = resolveWeek(program, week)[dayIndex];
  return [
    for (final p in resolved)
      '${p.slot.exercise.name}: '
      '${p.weights.every((w) => w == null) ? 'свой вес' : p.weights.take(3).map((w) => w == null ? '—' : (w == w.roundToDouble() ? w.toStringAsFixed(0) : w.toString())).join('/')}'
      ' × ${p.slot.scheme.reps}',
  ];
}

/// Детали выполненной тренировки: сеты план/факт, комментарии, заметка.
Future<void> showWorkoutDetail(BuildContext context, GymRepository repo,
    WorkoutRow workout, Program? program) async {
  final sets = await repo.setsForWorkout(workout.id);
  final comments = await repo.commentsForWorkout(workout.id);
  if (!context.mounted) return;
  final exerciseIds = <String>[];
  for (final s in sets) {
    if (!exerciseIds.contains(s.exerciseId)) exerciseIds.add(s.exerciseId);
  }
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${fmtDate(workout.date)} • неделя ${workout.week}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final exerciseId in exerciseIds) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    exerciseName(program, exerciseId),
                    style: Theme.of(ctx).textTheme.titleSmall,
                  ),
                ),
                for (final s in sets.where((s) => s.exerciseId == exerciseId))
                  Text(
                    'сет ${s.setIndex + 1}: '
                    'план ${fmtWeight(s.plannedWeight)}'
                    ' → факт ${fmtWeight(s.weight)}'
                    ' × ${s.reps ?? '—'}'
                    '${s.forced ? ' • зачтено' : ''}',
                  ),
                if (comments[exerciseId] != null)
                  Text(
                    'Комментарий: ${comments[exerciseId]}',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
              ],
              if (workout.notes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(workout.notes),
                ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Закрыть'),
        ),
      ],
    ),
  );
}
