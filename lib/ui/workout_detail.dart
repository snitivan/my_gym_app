import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/presets.dart';
import '../core/program.dart';
import '../data/database.dart';
import '../data/repository.dart';
import 'providers.dart';
import 'video_player_dialog.dart';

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
                if (photos.any((p) =>
                    p.exerciseId == exerciseId && p.kind != 'video'))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in photos.where((p) =>
                            p.exerciseId == exerciseId && p.kind != 'video'))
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
                if (photos.any((p) =>
                    p.exerciseId == exerciseId && p.kind == 'video'))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in photos.where((p) =>
                            p.exerciseId == exerciseId && p.kind == 'video'))
                          ActionChip(
                            avatar:
                                const Icon(Icons.play_circle_outline, size: 18),
                            label: const Text('Видео'),
                            onPressed: () =>
                                showVideoPlayerDialog(ctx, p.bytes),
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
        TextButton(
          onPressed: () =>
              _saveAsTemplate(ctx, repo, workout, program, sets),
          child: const Text('Как шаблон'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Закрыть'),
        ),
      ],
    ),
  );
}

/// Сохраняет структуру завершённой тренировки как шаблон: по упражнению —
/// число сетов, повторения и вес самого тяжёлого сета. Шаблон сразу
/// появляется в секции «Шаблоны тренировок» на главном экране.
Future<void> _saveAsTemplate(BuildContext context, GymRepository repo,
    WorkoutRow workout, Program? program, List<SetLogRow> sets) async {
  final order = <String>[];
  final byExercise = <String, List<SetLogRow>>{};
  for (final s in sets) {
    if (s.weight == null && s.reps == null) continue;
    if (!byExercise.containsKey(s.exerciseId)) order.add(s.exerciseId);
    byExercise.putIfAbsent(s.exerciseId, () => []).add(s);
  }
  final slots = <ExerciseSlot>[];
  for (final id in order) {
    final logs = byExercise[id]!;
    var heaviest = logs.first;
    for (final l in logs) {
      if ((l.weight ?? 0) > (heaviest.weight ?? 0)) heaviest = l;
    }
    Exercise? exercise;
    for (final e in Exercises.all) {
      if (e.id == id) {
        exercise = e;
        break;
      }
    }
    if (exercise == null) continue;
    slots.add(ExerciseSlot(
      exercise: exercise,
      scheme: SetScheme(sets: logs.length, reps: '${heaviest.reps ?? 5}'),
      fixedWeight: heaviest.weight,
    ));
  }
  if (slots.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Нет записанных подходов для шаблона')),
    );
    return;
  }
  final name = '${program?.name ?? 'Тренировка'} • ${fmtDate(workout.date)}';
  final template = Program(
    id: 'template-${DateTime.now().millisecondsSinceEpoch}',
    name: name,
    weeks: 1,
    days: [ProgramDay(name: 'Шаблон', slots: slots)],
  );
  await repo.saveTemplate(template);
  if (!context.mounted) return;
  ProviderScope.containerOf(context, listen: false)
      .invalidate(templatesProvider);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Шаблон «$name» сохранён на главном экране')),
  );
}
