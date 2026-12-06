import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/program.dart';
import '../core/progression.dart';
import '../data/database.dart';
import '../data/repository.dart';
import 'providers.dart';

class _SetEntry {
  double? weight;
  int? reps;
}

/// Экран «Сегодня»: предписанные веса на неделю, запись факта, таймер отдыха,
/// завершение с правилом прогрессии (выполнил → следующая неделя, 3 неудачи → делоад).
class WorkoutScreen extends ConsumerStatefulWidget {
  const WorkoutScreen({
    super.key,
    required this.program,
    this.initialWeek = 1,
    this.initialDayIndex = 0,
  });

  final Program program;
  final int initialWeek;
  final int initialDayIndex;

  @override
  ConsumerState<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends ConsumerState<WorkoutScreen> {
  static const _restDefaultSeconds = 180;

  late int _week = widget.initialWeek.clamp(1, widget.program.weeks);
  late int _dayIndex = _initialDay();
  final Map<(int, int), _SetEntry> _logs = {};
  Timer? _restTimer;
  int _restSeconds = 0;

  int _initialDay() {
    final indices = effectiveDayIndices(widget.program, _week);
    if (indices.contains(widget.initialDayIndex)) return widget.initialDayIndex;
    return indices.isEmpty ? 0 : indices.first;
  }

  @override
  void dispose() {
    _restTimer?.cancel();
    super.dispose();
  }

  int _targetReps(String reps) {
    final plain = int.tryParse(reps);
    if (plain != null) return plain;
    final range = reps.split('-');
    if (range.length == 2) return int.tryParse(range[0]) ?? 1;
    return 1; // 'max' — до отказа, любой записанный результат считается
  }

  bool _setDone(int slotIndex, int setIndex) {
    final entry = _logs[(slotIndex, setIndex)];
    if (entry?.reps == null) return false;
    final scheme = widget.program.days[_dayIndex].slots[slotIndex].scheme;
    return entry!.reps! >= _targetReps(scheme.reps);
  }

  /// Прогрессия считается только по матричным (основным) упражнениям;
  /// пресс/икры/вис по книге можно исключать при перегрузе.
  bool _allWorkSetsCompleted() {
    final day = widget.program.days[_dayIndex];
    for (var s = 0; s < day.slots.length; s++) {
      final scheme = day.slots[s].scheme;
      if (!scheme.matrix) continue;
      for (var i = scheme.sets - 3; i < scheme.sets; i++) {
        if (!_setDone(s, i)) return false;
      }
    }
    return true;
  }

  bool _pastWorkSetsCompleted(
      Program program, int dayIndex, List<SetLogRow> logs) {
    final day = program.days[dayIndex];
    for (var s = 0; s < day.slots.length; s++) {
      final scheme = day.slots[s].scheme;
      if (!scheme.matrix) continue;
      final target = _targetReps(scheme.reps);
      for (var i = scheme.sets - 3; i < scheme.sets; i++) {
        SetLogRow? log;
        for (final l in logs) {
          if (l.exerciseId == day.slots[s].exercise.id && l.setIndex == i) {
            log = l;
            break;
          }
        }
        if (log?.reps == null || log!.reps! < target) return false;
      }
    }
    return true;
  }

  void _startRest() {
    _restTimer?.cancel();
    setState(() => _restSeconds = _restDefaultSeconds);
    _restTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_restSeconds <= 1) {
        timer.cancel();
        setState(() => _restSeconds = 0);
      } else {
        setState(() => _restSeconds--);
      }
    });
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  Future<void> _logSet(int slotIndex, int setIndex, double? planned) async {
    final slot = widget.program.days[_dayIndex].slots[slotIndex];
    final entry = _logs[(slotIndex, setIndex)];
    final weightController = TextEditingController(
      text: entry?.weight != null
          ? _fmt(entry!.weight!)
          : (planned == null ? '' : _fmt(planned)),
    );
    final repsController = TextEditingController(
      text: entry?.reps?.toString() ?? _targetReps(slot.scheme.reps).toString(),
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${slot.exercise.name} • сет ${setIndex + 1}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: weightController,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Вес, кг',
                helperText: 'Пусто — свой вес / без отягощения',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: repsController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Повторения'),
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
    if (saved == true) {
      final weight =
          double.tryParse(weightController.text.trim().replaceAll(',', '.'));
      final reps = int.tryParse(repsController.text.trim());
      setState(() {
        _logs[(slotIndex, setIndex)] = _SetEntry()
          ..weight = weight
          ..reps = reps;
      });
      _startRest();
    }
    weightController.dispose();
    repsController.dispose();
  }

  Future<void> _finish() async {
    final program = widget.program;
    final resolved = resolveWeek(program, _week);
    final pos = effectiveDayIndices(program, _week).indexOf(_dayIndex);
    final day = program.days[_dayIndex];
    final repo = ref.read(repositoryProvider);

    final sets = <LoggedSet>[];
    for (var s = 0; s < day.slots.length; s++) {
      for (var i = 0; i < day.slots[s].scheme.sets; i++) {
        final entry = _logs[(s, i)];
        sets.add(LoggedSet(
          exerciseId: day.slots[s].exercise.id,
          setIndex: i,
          plannedWeight: resolved[pos][s].weights[i],
          weight: entry?.weight,
          reps: entry?.reps,
        ));
      }
    }

    final completed = _allWorkSetsCompleted();
    var pastFailures = 0;
    if (!completed) {
      final past = await repo.workouts(programId: program.id);
      for (final workout in past
          .where((w) => w.week == _week && w.dayIndex == _dayIndex)) {
        final logs = await repo.setsForWorkout(workout.id);
        if (_pastWorkSetsCompleted(program, workout.dayIndex, logs)) break;
        pastFailures++;
        if (pastFailures >= 2) break;
      }
    }
    final action = decideProgression(
      allWorkSetsCompleted: completed,
      consecutiveFailures: completed ? 0 : pastFailures + 1,
    );

    await repo.logWorkout(
      programId: program.id,
      week: _week,
      dayIndex: _dayIndex,
      date: DateTime.now(),
      sets: sets,
    );
    final nextWeek = action == ProgressionAction.advanceWeek
        ? (_week + 1).clamp(1, program.weeks)
        : _week;
    await repo.setSetting('currentWeek:${program.id}', '$nextWeek');
    ref.invalidate(programsProvider);
    if (!mounted) return;

    final (title, message) = switch (action) {
      ProgressionAction.advanceWeek => (
          'Неделя выполнена!',
          _week >= program.weeks
              ? 'Цикл завершён. Отдых ${program.restDaysAfter} дней, '
                  'затем новый цикл с новыми якорями.'
              : 'Следующая неделя: ${_week + 1}. Веса вырастут по матрице.',
        ),
      ProgressionAction.repeatWeek => (
          'Неделя не завершена',
          'Не все рабочие сеты сделаны. Повторите неделю $_week '
              'на следующей тренировке.',
        ),
      ProgressionAction.deload => (
          'Пора на делоад',
          '3 неудачи подряд. Снизьте якоря незавершённых упражнений '
              'на 10% в экране программы и повторите неделю.',
        ),
    };
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  Widget _setRow(int slotIndex, int setIndex, double? planned) {
    final slot = widget.program.days[_dayIndex].slots[slotIndex];
    final entry = _logs[(slotIndex, setIndex)];
    final done = _setDone(slotIndex, setIndex);
    final scheme = slot.scheme;
    final String label;
    if (scheme.matrix) {
      label = setIndex < scheme.sets - 3
          ? 'Разогрев ${setIndex + 1}'
          : 'Рабочий ${setIndex - (scheme.sets - 3) + 1}';
    } else {
      label = 'Сет ${setIndex + 1}';
    }
    final weightText = planned == null ? 'свой вес' : '${_fmt(planned)} кг';
    return ListTile(
      dense: true,
      leading: Icon(
        done ? Icons.check_circle : Icons.radio_button_unchecked,
        color: done ? Colors.green : null,
      ),
      title: Text('$label • $weightText × ${scheme.reps}'),
      subtitle: entry == null
          ? null
          : Text(
              'Факт: ${entry.weight == null ? 'свой вес' : '${_fmt(entry.weight!)} кг'}'
              ' × ${entry.reps ?? '—'}',
            ),
      onTap: () => _logSet(slotIndex, setIndex, planned),
    );
  }

  @override
  Widget build(BuildContext context) {
    final program = widget.program;
    final dayIndices = effectiveDayIndices(program, _week);
    final pos = dayIndices.indexOf(_dayIndex);
    final resolved = resolveWeek(program, _week);
    final day = program.days[_dayIndex];
    final restText =
        '${_restSeconds ~/ 60}:${(_restSeconds % 60).toString().padLeft(2, '0')}';
    if (pos < 0) {
      return Scaffold(
        appBar: AppBar(title: Text('Тренировка • неделя $_week')),
        body: const Center(
            child: Text('В программе нет дней — добавьте их в редакторе')),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text('Тренировка • неделя $_week')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButton<int>(
                    value: _week,
                    isExpanded: true,
                    items: [
                      for (var w = 1; w <= program.weeks; w++)
                        DropdownMenuItem(value: w, child: Text('Неделя $w')),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _week = value;
                        _logs.clear();
                        final indices = effectiveDayIndices(program, value);
                        if (!indices.contains(_dayIndex)) {
                          _dayIndex = indices.isEmpty ? 0 : indices.first;
                        }
                      });
                    },
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: DropdownButton<int>(
                    value: _dayIndex,
                    isExpanded: true,
                    items: [
                      for (final base in dayIndices)
                        DropdownMenuItem(
                            value: base, child: Text(program.days[base].name)),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _dayIndex = value;
                        _logs.clear();
                      });
                    },
                  ),
                ),
              ],
            ),
          ),
          if (_restSeconds > 0)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.secondaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(child: Text('Отдых $restText')),
                  TextButton(
                    onPressed: () {
                      _restTimer?.cancel();
                      setState(() => _restSeconds = 0);
                    },
                    child: const Text('Пропустить'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (var s = 0; s < day.slots.length; s++)
                  Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                          child: Text(
                            day.slots[s].exercise.name,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        if (day.slots[s].note != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              day.slots[s].note!,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        for (var i = 0; i < day.slots[s].scheme.sets; i++)
                          _setRow(s, i, resolved[pos][s].weights[i]),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _finish,
            child: const Text('Завершить тренировку'),
          ),
        ),
      ),
    );
  }
}
