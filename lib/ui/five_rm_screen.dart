import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/matrix.dart';
import '../core/presets.dart';
import '../core/program.dart';
import '../core/records.dart';
import '../core/test_workout.dart';
import '../data/calendar_fill.dart';
import '../data/database.dart';
import 'program_screen.dart';
import 'providers.dart';
import 'workout_screen.dart';

String _fmt(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  final s = v.toStringAsFixed(2);
  return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
}

class _ExercisePick {
  _ExercisePick(this.exercise, this.dayName, this.target);

  final Exercise exercise;
  final String dayName;
  final TextEditingController target;
  bool checked = true;
}

/// Сессия замера 5RM для старта цикла без истории: упражнения выбранного
/// этапа (дни 1/2/…) с возможностью комбинирования. Без истории поиск веса
/// идёт с пустого грифа; лучший чистый сет ×5 = якорь матрицы. После
/// сохранения — выбор: создать этап с якорями и календарём или только журнал.
class FiveRmScreen extends ConsumerStatefulWidget {
  const FiveRmScreen({super.key, required this.date});

  final DateTime date;

  @override
  ConsumerState<FiveRmScreen> createState() => _FiveRmScreenState();
}

class _FiveRmScreenState extends ConsumerState<FiveRmScreen> {
  Program _preset = StagePresets.stage1;
  List<_ExercisePick> _picks = [];
  final List<TextEditingController> _dialogControllers = [];

  TextEditingController _newController([String text = '']) {
    final controller = TextEditingController(text: text);
    _dialogControllers.add(controller);
    return controller;
  }

  @override
  void initState() {
    super.initState();
    _rebuildPicks();
    _suggestTargets();
  }

  @override
  void dispose() {
    for (final p in _picks) {
      p.target.dispose();
    }
    for (final c in _dialogControllers) {
      c.dispose();
    }
    super.dispose();
  }

  /// Матричные упражнения пресета по дням; процентные слоты не замеряются
  /// (вес связан с другим упражнением), дубли упражнений объединяются.
  void _rebuildPicks() {
    for (final p in _picks) {
      p.target.dispose();
    }
    final seen = <String>{};
    _picks = [
      for (final day in _preset.days)
        for (final slot in day.slots)
          if (slot.scheme.matrix &&
              slot.percentOf == null &&
              seen.add(slot.exercise.id))
            _ExercisePick(slot.exercise, day.name, TextEditingController()),
    ];
  }

  Future<void> _suggestTargets() async {
    final repo = ref.read(repositoryProvider);
    for (final p in _picks) {
      final sets = await repo.setsForExercise(p.exercise.id);
      if (!mounted) return;
      double? suggestion;
      final fives = sets.where((s) => s.reps >= 5);
      if (fives.isNotEmpty) {
        suggestion = heaviestSet(fives)!.weight;
      } else if (sets.isNotEmpty) {
        final best = bestEstimated1Rm(sets)!;
        suggestion = anchorFromTest(best.weight, best.reps);
      }
      if (suggestion != null) {
        p.target.text =
            _fmt(roundToIncrement(suggestion, p.exercise.effectiveIncrement));
      }
    }
    if (mounted) setState(() {});
  }

  double? _targetOf(_ExercisePick p) =>
      double.tryParse(p.target.text.trim().replaceAll(',', '.'));

  List<TestWorkoutStep> _stepsFor(_ExercisePick p) {
    final target = _targetOf(p);
    return target == null || target <= 0
        ? testWorkoutSearch(increment: p.exercise.effectiveIncrement)
        : testWorkoutPlan(target,
            increment: p.exercise.effectiveIncrement, kind: TestKind.rm5);
  }

  Future<void> _start() async {
    final picked = _picks.where((p) => p.checked).toList();
    if (picked.isEmpty) return;
    final program = Program(
      id: 'unique-5rm-${DateTime.now().millisecondsSinceEpoch}',
      name: 'Замер 5RM: ${_preset.name}',
      weeks: 1,
      days: [
        ProgramDay(name: 'Замер 5RM', slots: [
          for (final p in picked)
            ExerciseSlot(
              exercise: p.exercise,
              scheme: SetScheme(sets: _stepsFor(p).length, reps: '5'),
              plannedSets: [
                for (final s in _stepsFor(p))
                  PlannedSet(
                    weight: s.weight,
                    reps: s.reps,
                    warmup: s.warmup,
                    restSeconds: s.restAfterSeconds,
                  ),
              ],
            ),
        ]),
      ],
    );
    final repo = ref.read(repositoryProvider);
    await repo.saveProgram(program, versionLabel: 'замер 5RM');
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
    await _afterWorkout(program, picked);
  }

  Future<void> _afterWorkout(Program program, List<_ExercisePick> picked) async {
    final repo = ref.read(repositoryProvider);
    final workouts = await repo.workouts(programId: program.id);
    if (workouts.isEmpty || !mounted) return;
    final workout = workouts.first;
    final sets = await repo.setsForWorkout(workout.id);
    final bestByExercise = <String, SetLogRow>{};
    for (final s in sets) {
      if (s.weight == null || s.reps == null || s.reps! < 5) continue;
      final cur = bestByExercise[s.exerciseId];
      if (cur == null ||
          s.weight! > cur.weight! ||
          (s.weight == cur.weight && s.reps! > cur.reps!)) {
        bestByExercise[s.exerciseId] = s;
      }
    }
    if (bestByExercise.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Нет чистых сетов ×5 — замеры не сохранены')),
      );
      return;
    }
    final journal = await repo.testWorkouts();
    double? lastBodyWeight;
    for (final row in journal) {
      if (row.bodyWeight != null) {
        lastBodyWeight = row.bodyWeight;
        break;
      }
    }
    if (!mounted) return;
    final weightControllers = <String, TextEditingController>{};
    final repsControllers = <String, TextEditingController>{};
    for (final p in picked) {
      final best = bestByExercise[p.exercise.id];
      if (best == null) continue;
      weightControllers[p.exercise.id] = _newController(_fmt(best.weight!));
      repsControllers[p.exercise.id] = _newController('${best.reps}');
    }
    final bodyWeightController =
        _newController(lastBodyWeight == null ? '' : _fmt(lastBodyWeight));
    final noteController = _newController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Замеры 5RM: лучшие чистые сеты ×5'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final p in picked)
                if (weightControllers.containsKey(p.exercise.id)) ...[
                  Text(p.exercise.name,
                      style: Theme.of(ctx).textTheme.titleSmall),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: weightControllers[p.exercise.id],
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration:
                              const InputDecoration(labelText: 'Вес, кг'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: repsControllers[p.exercise.id],
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Повторения'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('${p.exercise.name}: нет сета ×5 — пропущено',
                        style: Theme.of(ctx).textTheme.bodySmall),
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
    final bodyWeight = double.tryParse(
        bodyWeightController.text.trim().replaceAll(',', '.'));
    final measured = <String, double>{};
    for (final p in picked) {
      final wc = weightControllers[p.exercise.id];
      final rc = repsControllers[p.exercise.id];
      if (wc == null || rc == null) continue;
      final weight = double.tryParse(wc.text.trim().replaceAll(',', '.'));
      final reps = int.tryParse(rc.text.trim());
      if (weight == null || reps == null || reps < 5) continue;
      measured[p.exercise.id] = weight;
      await repo.addMaxTest(
        exerciseId: p.exercise.id,
        weight: weight,
        reps: reps,
        date: workout.date,
        note: 'замер 5RM',
      );
      await repo.addTestWorkout(
        date: workout.date,
        exerciseId: p.exercise.id,
        target1Rm: _targetOf(p),
        resultWeight: weight,
        resultReps: reps,
        bodyWeight: bodyWeight,
        note: noteController.text.trim(),
        workoutId: workout.id,
        mode: '5rm',
      );
    }
    if (measured.isEmpty || !mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Замеры сохранены в журнал'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'create'),
            child: Text('Создать ${_preset.name} с якорями и календарём'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'journal'),
            child: const Text('Оставить только журнал'),
          ),
        ],
      ),
    );
    if (choice != 'create' || !mounted) return;
    final programNew = Program(
      id: 'five-rm-${DateTime.now().millisecondsSinceEpoch}',
      name: _preset.name,
      weeks: _preset.weeks,
      restDaysAfter: _preset.restDaysAfter,
      description: _preset.description,
      days: [
        for (final day in _preset.days)
          ProgramDay(name: day.name, weekday: day.weekday, hour: day.hour,
              minute: day.minute, slots: [
            for (final slot in day.slots)
              ExerciseSlot(
                exercise: slot.exercise,
                scheme: slot.scheme,
                anchor: measured[slot.exercise.id] ?? slot.anchor,
                overrides: slot.overrides,
                percentOf: slot.percentOf,
                note: slot.note,
                weekOffset: slot.weekOffset,
                plannedSets: slot.plannedSets,
              ),
          ]),
      ],
    );
    await repo.saveProgram(programNew, versionLabel: 'якоря из замера 5RM');
    final count =
        await fillCalendar(repo, programNew, widget.date, 18, 0);
    ref.invalidate(programsProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Программа создана, тренировок в календаре: $count')),
    );
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => ProgramScreen(program: programNew),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Замер 5RM для старта цикла')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButton<String>(
            value: _preset.id,
            isExpanded: true,
            items: [
              for (final p in StagePresets.all)
                DropdownMenuItem(value: p.id, child: Text(p.name)),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                _preset =
                    StagePresets.all.firstWhere((p) => p.id == v);
                _rebuildPicks();
              });
              _suggestTargets();
            },
          ),
          const SizedBox(height: 8),
          Text(
            'Отметьте упражнения сессии (дни 1 и 2 и т.д. можно '
            'комбинировать). Пустая цель = поиск веса с нуля: пустой гриф и '
            'ступени +4 шага блинов, дальше добавляйте подходы кнопкой «+».',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          for (final p in _picks)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: p.checked,
                      title: Text(p.exercise.name),
                      subtitle: Text(p.dayName),
                      onChanged: (v) =>
                          setState(() => p.checked = v ?? false),
                    ),
                    if (p.checked)
                      TextField(
                        controller: p.target,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Цель 5RM, кг (пусто = с нуля)',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    if (p.checked)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          _stepsFor(p)
                              .map((s) => '${_fmt(s.weight)}×${s.reps}')
                              .join(' → '),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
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
                    '• Без истории начинайте с пустого грифа: техника важнее '
                    'веса. Отдых 2–3 мин между подходами.\n'
                    '• Пятёрка идёт чисто и быстро — добавьте подход («+») '
                    'или вес; тяжело/медленно — остановитесь.\n'
                    '• Лучший чистый сет ×5 без помощи = якорь матрицы '
                    '(рабочий вес 3×5 на 5-й неделе).\n'
                    '• Не доводите до отказа с развалом техники; страхующий '
                    'или ограничители обязательны (жим/присед).\n'
                    '• После сессии тяжёлый добор не делать.',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _picks.any((p) => p.checked) ? _start : null,
            child: const Text('Начать сессию замеров'),
          ),
        ),
      ),
    );
  }
}
