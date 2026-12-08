import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/program.dart';
import '../data/database.dart';
import 'providers.dart';

String _formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

String _fmtNum(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

String _fmtWeight(double? v) => v == null ? '—' : '${_fmtNum(v)} кг';

DateTime? _parseDate(String text) {
  final parts = text.trim().split('.');
  if (parts.length != 3) return null;
  final d = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final y = int.tryParse(parts[2]);
  if (d == null || m == null || y == null) return null;
  try {
    return DateTime(y, m, d);
  } catch (_) {
    return null;
  }
}

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  List<WorkoutRow> _workouts = [];
  Map<String, Program> _programs = {};
  bool _loading = true;
  final List<TextEditingController> _dialogControllers = [];

  TextEditingController _newController([String text = '']) {
    final controller = TextEditingController(text: text);
    _dialogControllers.add(controller);
    return controller;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _dialogControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    final workouts = await repo.workouts();
    final programs = await repo.programs(includeArchived: true);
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
    final repo = ref.read(repositoryProvider);
    final sets = await repo.setsForWorkout(workout.id);
    final comments = await repo.commentsForWorkout(workout.id);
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

  Future<void> _editWorkout(WorkoutRow workout) async {
    final repo = ref.read(repositoryProvider);
    final sets = await repo.setsForWorkout(workout.id);
    final program = _programs[workout.programId];
    if (!mounted) return;
    final dateController = _newController(_formatDate(workout.date));
    final notesController = _newController(workout.notes);
    final weightControllers = {
      for (final s in sets)
        s.id: _newController(s.weight == null ? '' : _fmtNum(s.weight!)),
    };
    final repsControllers = {
      for (final s in sets) s.id: _newController(s.reps?.toString() ?? ''),
    };
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Редактирование тренировки'),
        content: SizedBox(
          width: 480,
          child: ListView(
            shrinkWrap: true,
            children: [
              TextField(
                controller: dateController,
                decoration:
                    const InputDecoration(labelText: 'Дата (дд.мм.гггг)'),
              ),
              TextField(
                controller: notesController,
                decoration:
                    const InputDecoration(labelText: 'Заметка тренировки'),
              ),
              for (final s in sets)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          '${_exerciseName(program, s.exerciseId)} '
                          'сет ${s.setIndex + 1}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: weightControllers[s.id],
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration:
                              const InputDecoration(labelText: 'Вес', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: repsControllers[s.id],
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Повт.', isDense: true),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (saved != true) return;
    await repo.updateWorkoutMeta(
      workout.id,
      date: _parseDate(dateController.text) ?? workout.date,
      notes: notesController.text,
    );
    for (final s in sets) {
      await repo.updateSetLog(
        s.id,
        weight: double.tryParse(
            weightControllers[s.id]!.text.trim().replaceAll(',', '.')),
        reps: int.tryParse(repsControllers[s.id]!.text.trim()),
      );
    }
    await _load();
  }

  Future<void> _deleteWorkout(WorkoutRow workout) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить тренировку ${_formatDate(workout.date)}?'),
        content: const Text('Сеты и комментарии этой тренировки будут удалены.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(repositoryProvider).deleteWorkout(workout.id);
    await _load();
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Очистить всю историю?'),
        content: const Text(
            'Все тренировки, сеты и комментарии будут удалены безвозвратно. '
            'Программы и рекорды-замеры останутся.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Очистить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(repositoryProvider).clearWorkouts();
    await _load();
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
          IconButton(
            onPressed: _workouts.isEmpty ? null : _clearAll,
            icon: const Icon(Icons.delete_sweep),
            tooltip: 'Очистить историю',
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
                          onTap: () => _showWorkout(workout),
                          trailing: PopupMenuButton<String>(
                            onSelected: (action) {
                              if (action == 'edit') _editWorkout(workout);
                              if (action == 'delete') _deleteWorkout(workout);
                            },
                            itemBuilder: (ctx) => [
                              const PopupMenuItem(
                                  value: 'edit', child: Text('Изменить')),
                              const PopupMenuItem(
                                  value: 'delete', child: Text('Удалить')),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}
