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

/// Состав тренировки: по упражнению — сеты с повторениями и весами
/// («1×5 (60 кг) + 1×5 (66 кг) + 3×5 (75 кг)») и комментарий упражнения.
List<String> sessionLines(Program program, int week, int dayIndex) {
  if (dayIndex < 0 || dayIndex >= program.days.length) return const [];
  final resolved = resolveWeek(program, week)[dayIndex];
  final lines = <String>[];
  for (final p in resolved) {
    final scheme = p.slot.scheme;
    final weights = p.weights;
    String weightAt(int i) {
      final v = i < weights.length ? weights[i] : weights.last;
      return v == null
          ? 'свой вес'
          : '${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString()} кг';
    }

    final parts = <String>[];
    if (scheme.matrix) {
      final warm = scheme.sets - 3;
      for (var i = 0; i < warm; i++) {
        parts.add('1×${scheme.reps} (${weightAt(i)})');
      }
      parts.add('3×${scheme.reps} (${weightAt(warm)})');
    } else {
      parts.add('${scheme.sets}×${scheme.reps} (${weightAt(0)})');
    }
    lines.add('${p.slot.exercise.name}: ${parts.join(' + ')}');
    if (p.slot.note != null) {
      lines.add('  Комментарий: ${p.slot.note}');
    }
  }
  return lines;
}

/// Детали выполненной тренировки: сеты план/факт, комментарии, заметка.
Future<void> showWorkoutDetail(BuildContext context, GymRepository repo,
    WorkoutRow workout, Program? program) async {
  final sets = await repo.setsForWorkout(workout.id);
  final comments = await repo.commentsForWorkout(workout.id);
  final photos = await repo.photosForWorkout(workout.id);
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
                if (photos.any((p) => p.exerciseId == exerciseId))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in photos
                            .where((p) => p.exerciseId == exerciseId))
                          GestureDetector(
                            onTap: () => showDialog<void>(
                              context: ctx,
                              builder: (photoCtx) => AlertDialog(
                                content: Image.memory(p.bytes),
                                actions: [
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(photoCtx),
                                    child: const Text('Закрыть'),
                                  ),
                                ],
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Image.memory(
                                p.bytes,
                                width: 64,
                                height: 64,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                      ],
                    ),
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
