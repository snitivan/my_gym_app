import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/program.dart';
import '../data/database.dart';
import 'providers.dart';

String _formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

String _fmtWeight(double? v) => v == null
    ? '—'
    : '${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString()} кг';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  List<WorkoutRow> _workouts = [];
  Map<String, Program> _programs = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    final workouts = await repo.workouts();
    final programs = await repo.programs();
    if (!mounted) return;
    setState(() {
      _workouts = workouts;
      _programs = {for (final p in programs) p.id: p};
      _loading = false;
    });
  }

  String _exerciseName(Program? program, String exerciseId) {
    if (program != null) {
      for (final day in program.days) {
        for (final slot in day.slots) {
          if (slot.exercise.id == exerciseId) return slot.exercise.name;
        }
      }
    }
    return exerciseId;
  }

  String _dayName(WorkoutRow workout) {
    final program = _programs[workout.programId];
    if (program != null &&
        workout.dayIndex >= 0 &&
        workout.dayIndex < program.days.length) {
      return program.days[workout.dayIndex].name;
    }
    return 'день ${workout.dayIndex + 1}';
  }

  Future<void> _showWorkout(WorkoutRow workout) async {
    final sets =
        await ref.read(repositoryProvider).setsForWorkout(workout.id);
    final program = _programs[workout.programId];
    if (!mounted) return;
    final exerciseIds = <String>[];
    for (final s in sets) {
      if (!exerciseIds.contains(s.exerciseId)) exerciseIds.add(s.exerciseId);
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${_formatDate(workout.date)} • неделя ${workout.week}'),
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
                      _exerciseName(program, exerciseId),
                      style: Theme.of(ctx).textTheme.titleSmall,
                    ),
                  ),
                  for (final s
                      in sets.where((s) => s.exerciseId == exerciseId))
                    Text(
                      'сет ${s.setIndex + 1}: '
                      'план ${_fmtWeight(s.plannedWeight)}'
                      ' → факт ${_fmtWeight(s.weight)}'
                      ' × ${s.reps ?? '—'}',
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('История тренировок'),
        actions: [
          IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            tooltip: 'Обновить',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _workouts.isEmpty
              ? const Center(child: Text('Пока нет записанных тренировок'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final workout in _workouts)
                      Card(
                        child: ListTile(
                          title: Text(_formatDate(workout.date)),
                          subtitle: Text(
                            '${_programs[workout.programId]?.name ?? workout.programId}'
                            ' • неделя ${workout.week} • ${_dayName(workout)}',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _showWorkout(workout),
                        ),
                      ),
                  ],
                ),
    );
  }
}
