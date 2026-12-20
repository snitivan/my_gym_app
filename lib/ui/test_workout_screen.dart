import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/matrix.dart';
import '../core/presets.dart';
import '../core/program.dart';
import '../core/records.dart';
import '../core/test_workout.dart';
import '../data/database.dart';
import 'providers.dart';
import 'workout_detail.dart';
import 'workout_screen.dart';

String _fmt(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  final s = v.toStringAsFixed(2);
  return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
}

class _StepEdit {
  _StepEdit(this.step, this.weight);

  final TestWorkoutStep step;
  final TextEditingController weight;
}

/// Тренировка с замером 1RM: рекомендации, разминочная пирамида и попытки
/// под цель, запуск обычной тренировки и отдельный журнал замеров
/// (результат, цель и собственный вес тела на момент замера).
class TestWorkoutScreen extends ConsumerStatefulWidget {
  const TestWorkoutScreen({super.key, required this.date});

  final DateTime date;

  @override
  ConsumerState<TestWorkoutScreen> createState() => _TestWorkoutScreenState();
}

class _TestWorkoutScreenState extends ConsumerState<TestWorkoutScreen> {
  String _exerciseId = Exercises.bench.id;
  final _targetController = TextEditingController();
  List<_StepEdit> _steps = [];
  List<TestWorkoutRow> _journal = [];
  final List<TextEditingController> _dialogControllers = [];

  TextEditingController _newController([String text = '']) {
    final controller = TextEditingController(text: text);
    _dialogControllers.add(controller);
    return controller;
  }

  Exercise get _exercise =>
      Exercises.all.firstWhere((e) => e.id == _exerciseId);

  double? get _target =>
      double.tryParse(_targetController.text.trim().replaceAll(',', '.'));

  @override
  void initState() {
    super.initState();
    _loadJournal();
    _suggestTarget();
  }

  @override
  void dispose() {
    _targetController.dispose();
    for (final s in _steps) {
      s.weight.dispose();
    }
    for (final controller in _dialogControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadJournal() async {
    final rows = await ref.read(repositoryProvider).testWorkouts();
    if (!mounted) return;
    setState(() => _journal = rows);
  }

  /// Цель 1RM: последний замер упражнения, иначе лучший расчётный 1RM
  /// из истории подходов.
  Future<void> _suggestTarget() async {
    final repo = ref.read(repositoryProvider);
    final tests = await repo.maxTests(exerciseId: _exerciseId);
    double? suggestion;
    if (tests.isNotEmpty) {
      suggestion = epley1Rm(tests.first.weight, tests.first.reps);
    } else {
      final best = bestEstimated1Rm(await repo.setsForExercise(_exerciseId));
      if (best != null) suggestion = epley1Rm(best.weight, best.reps);
    }
    if (!mounted) return;
    if (suggestion != null) {
      // цель тоже должна набираться блинами: округляем под кратность зала
      suggestion = roundToIncrement(suggestion, _exercise.effectiveIncrement);
      _targetController.text = _fmt(suggestion);
    }
    _regenerateSteps();
  }

  void _regenerateSteps() {
    final target = _target;
    for (final s in _steps) {
      s.weight.dispose();
    }
    if (target == null || target <= 0) {
      setState(() => _steps = []);
      return;
    }
    final plan =
        testWorkoutPlan(target, increment: _exercise.effectiveIncrement);
    setState(() {
      _steps = [
        for (final step in plan)
          _StepEdit(step, TextEditingController(text: _fmt(step.weight))),
      ];
    });
  }

  String _exerciseName(String id) {
    for (final e in Exercises.all) {
      if (e.id == id) return e.name;
    }
    return id;
  }

  Future<void> _start() async {
    final target = _target;
    if (target == null || target <= 0 || _steps.isEmpty) return;
    final plannedSets = <PlannedSet>[];
    for (final s in _steps) {
      final weight =
          double.tryParse(s.weight.text.trim().replaceAll(',', '.'));
      if (weight == null || weight <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Проверьте вес: ${s.step.label}')),
        );
        return;
      }
      plannedSets.add(PlannedSet(
        weight: weight,
        reps: s.step.reps,
        warmup: s.step.warmup,
      ));
    }
    final program = Program(
      id: 'unique-test-${DateTime.now().millisecondsSinceEpoch}',
      name: 'Замер 1RM: ${_exercise.name}',
      weeks: 1,
      days: [
        ProgramDay(name: 'Замер 1RM', slots: [
          ExerciseSlot(
            exercise: _exercise,
            scheme: SetScheme(sets: plannedSets.length, reps: '1'),
            plannedSets: plannedSets,
          ),
        ]),
      ],
    );
    final repo = ref.read(repositoryProvider);
    await repo.saveProgram(program, versionLabel: 'замер 1RM');
    await repo.archiveProgram(program.id);
    ref.invalidate(programsProvider);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WorkoutScreen(
        program: program,
        initialWeek: 1,
        date: widget.date,
      ),
    ));
    await _afterWorkout(program, target);
  }

  /// После завершения тренировки: лучший успешный подход предлагается
  /// записать в журнал замеров (и в замеры 1RM для расчёта якоря).
  Future<void> _afterWorkout(Program program, double target) async {
    final repo = ref.read(repositoryProvider);
    final workouts = await repo.workouts(programId: program.id);
    if (workouts.isEmpty || !mounted) return;
    final workout = workouts.first;
    final sets = await repo.setsForWorkout(workout.id);
    final successful = sets
        .where((s) => s.weight != null && s.reps != null && s.reps! >= 1)
        .toList();
    if (successful.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Нет записанных подходов — замер не сохранён')),
      );
      return;
    }
    successful.sort((a, b) {
      final byWeight = b.weight!.compareTo(a.weight!);
      return byWeight != 0 ? byWeight : b.reps!.compareTo(a.reps!);
    });
    final best = successful.first;
    final journal = await repo.testWorkouts();
    double? lastBodyWeight;
    for (final row in journal) {
      if (row.bodyWeight != null) {
        lastBodyWeight = row.bodyWeight;
        break;
      }
    }
    if (!mounted) return;
    final weightController = _newController(_fmt(best.weight!));
    final repsController = _newController('${best.reps}');
    final bodyWeightController =
        _newController(lastBodyWeight == null ? '' : _fmt(lastBodyWeight));
    final noteController = _newController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Замер: ${_exercise.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Лучший подход тренировки. Запись сохранится в журнал '
              'тренировок-замеров и в замеры 1RM.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            TextField(
              controller: weightController,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Вес, кг'),
            ),
            TextField(
              controller: repsController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Повторения'),
            ),
            TextField(
              controller: bodyWeightController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Собственный вес, кг',
                helperText: 'Вес тела на момент замера',
              ),
            ),
            TextField(
              controller: noteController,
              decoration: const InputDecoration(labelText: 'Заметка'),
            ),
          ],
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
    if (saved != true || !mounted) return;
    final weight =
        double.tryParse(weightController.text.trim().replaceAll(',', '.'));
    final reps = int.tryParse(repsController.text.trim());
    final bodyWeight = double.tryParse(
        bodyWeightController.text.trim().replaceAll(',', '.'));
    if (weight == null || reps == null || reps < 1) return;
    await repo.addTestWorkout(
      date: workout.date,
      exerciseId: _exerciseId,
      target1Rm: target,
      resultWeight: weight,
      resultReps: reps,
      bodyWeight: bodyWeight,
      note: noteController.text.trim(),
      workoutId: workout.id,
    );
    await repo.addMaxTest(
      exerciseId: _exerciseId,
      weight: weight,
      reps: reps,
      date: workout.date,
      note: 'замер 1RM',
    );
    await _loadJournal();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Замер сохранён в журнал')),
    );
  }

  Future<void> _openJournalEntry(TestWorkoutRow row) async {
    final repo = ref.read(repositoryProvider);
    final workoutId = row.workoutId;
    if (workoutId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Тренировка удалена из истории')),
      );
      return;
    }
    final workouts = await repo.workouts();
    WorkoutRow? workout;
    for (final w in workouts) {
      if (w.id == workoutId) {
        workout = w;
        break;
      }
    }
    if (workout == null || !mounted) return;
    final program = await repo.program(workout.programId);
    if (!mounted) return;
    await showWorkoutDetail(context, repo, workout, program);
  }

  Future<void> _deleteJournalEntry(TestWorkoutRow row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить запись замера?'),
        content: const Text(
            'Запись журнала удалится. Сама тренировка в общей истории '
            'останется.'),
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
    await ref.read(repositoryProvider).deleteTestWorkout(row.id);
    await _loadJournal();
  }

  @override
  Widget build(BuildContext context) {
    // смена кратности в настройках пересчитывает пирамиду без перезахода
    ref.listen(programsProvider, (_, _) => _regenerateSteps());
    return Scaffold(
      appBar: AppBar(title: const Text('Тренировка с замером 1RM')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButton<String>(
            value: _exerciseId,
            isExpanded: true,
            items: [
              for (final e in Exercises.all)
                DropdownMenuItem(value: e.id, child: Text(e.name)),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() => _exerciseId = v);
              _regenerateSteps();
              _suggestTarget();
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _targetController,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Цель 1RM, кг',
              helperText:
                  'Из последнего замера или истории подходов; можно изменить',
            ),
            onChanged: (_) => _regenerateSteps(),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Как выполнять',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  const Text(
                    '• Общая разминка 5–10 мин (кардио, суставы), затем '
                    'пирамида ниже. Разминочные подходы — не до отказа.\n'
                    '• Отдых: 2–3 мин между разминочными, 4–5 мин перед '
                    'попытками.\n'
                    '• Не больше 3 попыток. Если первая пошла тяжело — '
                    'вес не повышать.\n'
                    '• Страхующий или ограничители обязательны '
                    '(жим/присед).\n'
                    '• После замера тяжёлый добор не делать.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_steps.isEmpty)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Введите цель 1RM — пирамида рассчитается сама.'),
            )
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Пирамида и попытки',
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    for (final s in _steps)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${s.step.label} • ${s.step.reps} повт.'
                                '${s.step.warmup ? '' : ' • максимум'}',
                                style: s.step.warmup
                                    ? null
                                    : Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                              ),
                            ),
                            SizedBox(
                              width: 96,
                              child: TextField(
                                controller: s.weight,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  suffixText: 'кг',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 24),
          Text('Журнал тренировок-замеров',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (_journal.isEmpty)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Замеров пока нет — проведите первую тренировку.'),
            ),
          for (final row in _journal)
            Card(
              child: ListTile(
                dense: true,
                title: Text('${fmtDate(row.date)} • '
                    '${_exerciseName(row.exerciseId)}'),
                subtitle: Text(
                  'Результат: ${_fmt(row.resultWeight)} кг × ${row.resultReps}'
                  ' • 1RM (Эпли): '
                  '${_fmt(epley1Rm(row.resultWeight, row.resultReps))} кг'
                  '${row.bodyWeight == null ? '' : ' • вес тела '
                      '${_fmt(row.bodyWeight!)} кг'}'
                  '${row.note.isEmpty ? '' : ' • ${row.note}'}',
                ),
                onTap: () => _openJournalEntry(row),
                trailing: IconButton(
                  tooltip: 'Удалить запись',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () => _deleteJournalEntry(row),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _steps.isEmpty ? null : _start,
            child: const Text('Начать тренировку'),
          ),
        ),
      ),
    );
  }
}
