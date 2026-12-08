import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/program.dart';
import '../core/progression.dart';
import '../data/database.dart';
import '../data/repository.dart';
import '../data/rest_notification.dart';
import 'providers.dart';

class _SetEntry {
  double? weight;
  int? reps;
  bool forced = false;
}

/// Экран «Сегодня»: предписанные веса на неделю, запись факта, таймер отдыха,
/// завершение с правилом прогрессии. Поддерживает отдельную тренировку одного
/// упражнения (solo), дополнительные подходы, комментарии и зачёт с меньшим
/// числом повторений.
class WorkoutScreen extends ConsumerStatefulWidget {
  const WorkoutScreen({
    super.key,
    required this.program,
    this.initialWeek = 1,
    this.initialDayIndex = 0,
    this.solo,
    this.date,
  });

  final Program program;
  final int initialWeek;
  final int initialDayIndex;

  /// (день, слот) — тренировать только это упражнение отдельно.
  final (int, int)? solo;

  /// Дата записи (из календаря можно добавить тренировку задним числом).
  final DateTime? date;

  @override
  ConsumerState<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends ConsumerState<WorkoutScreen>
    with WidgetsBindingObserver {
  late int _week = widget.initialWeek.clamp(1, widget.program.weeks);
  late int _dayIndex = widget.solo?.$1 ??
      widget.initialDayIndex
          .clamp(0, widget.program.days.isEmpty ? 0 : widget.program.days.length - 1);
  final Map<(int, int), _SetEntry> _logs = {};
  final Map<int, int> _extra = {};
  final Map<int, TextEditingController> _commentControllers = {};
  Timer? _restTimer;
  int _restSeconds = 0;
  DateTime? _restEndsAt;
  int _restWarmup = 180;
  int _restWork = 300;
  // Контроллеры диалогов живут до dispose экрана: диалог ещё анимируется
  // закрытием, когда код уже продолжает выполнение.
  final List<TextEditingController> _dialogControllers = [];

  TextEditingController _newController([String text = '']) {
    final controller = TextEditingController(text: text);
    _dialogControllers.add(controller);
    return controller;
  }

  List<int> get _visibleSlots {
    final solo = widget.solo;
    if (solo != null) return [solo.$2];
    final day = widget.program.days[_dayIndex];
    return [for (var s = 0; s < day.slots.length; s++) s];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadRestSettings();
  }

  Future<void> _loadRestSettings() async {
    final repo = ref.read(repositoryProvider);
    final warmup = int.tryParse(await repo.setting('restWarmup') ?? '');
    final work = int.tryParse(await repo.setting('restWork') ?? '');
    if (!mounted) return;
    setState(() {
      _restWarmup = warmup ?? 180;
      _restWork = work ?? 300;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Таймер НЕ останавливается в фоне и при блокировке экрана: отсчёт привязан
    // к настенному времени, при возврате синхронизируем отображение.
    if (state == AppLifecycleState.resumed && _restEndsAt != null) {
      _syncRest();
      _ensureTicker();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _restTimer?.cancel();
    cancelRestEnd();
    for (final controller in _dialogControllers) {
      controller.dispose();
    }
    for (final controller in _commentControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  int _targetReps(String reps) {
    final plain = int.tryParse(reps);
    if (plain != null) return plain;
    final range = reps.split('-');
    if (range.length == 2) return int.tryParse(range[0]) ?? 1;
    return 1; // 'max' — до отказа, любой записанный результат считается
  }

  bool _isWorkSet(SetScheme scheme, int setIndex) =>
      !scheme.matrix || setIndex >= scheme.sets - 3;

  bool _setDone(int slotIndex, int setIndex) {
    final entry = _logs[(slotIndex, setIndex)];
    if (entry == null) return false;
    if (entry.forced) return true;
    if (entry.reps == null) return false;
    final scheme = widget.program.days[_dayIndex].slots[slotIndex].scheme;
    return entry.reps! >= _targetReps(scheme.reps);
  }

  /// Прогрессия считается только по матричным (основным) упражнениям;
  /// пресс/икры/вис по книге можно исключать при перегрузе.
  bool _allWorkSetsCompleted() {
    final day = widget.program.days[_dayIndex];
    for (final s in _visibleSlots) {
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
        if (log == null) return false;
        if (!log.forced && (log.reps == null || log.reps! < target)) {
          return false;
        }
      }
    }
    return true;
  }

  void _startRest({required bool work}) {
    final seconds = work ? _restWork : _restWarmup;
    _restEndsAt = clock.now().add(Duration(seconds: seconds));
    setState(() => _restSeconds = seconds);
    _ensureTicker();
    scheduleRestEnd(_restEndsAt!);
  }

  void _ensureTicker() {
    _restTimer?.cancel();
    _restTimer = Timer.periodic(const Duration(seconds: 1), (_) => _syncRest());
  }

  void _syncRest() {
    final endsAt = _restEndsAt;
    if (endsAt == null) return;
    final remaining =
        (endsAt.difference(clock.now()).inMilliseconds / 1000).ceil();
    if (remaining <= 0) {
      _restTimer?.cancel();
      _restEndsAt = null;
      cancelRestEnd();
      if (mounted) setState(() => _restSeconds = 0);
    } else if (mounted && remaining != _restSeconds) {
      setState(() => _restSeconds = remaining);
    }
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  Future<void> _logSet(int slotIndex, int setIndex, double? planned) async {
    final slot = widget.program.days[_dayIndex].slots[slotIndex];
    final entry = _logs[(slotIndex, setIndex)];
    final weightController = _newController(entry?.weight != null
        ? _fmt(entry!.weight!)
        : (planned == null ? '' : _fmt(planned)));
    final repsController = _newController(
        entry?.reps?.toString() ?? _targetReps(slot.scheme.reps).toString());
    var forced = entry?.forced ?? false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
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
              CheckboxListTile(
                value: forced,
                contentPadding: EdgeInsets.zero,
                title: const Text('Зачесть выполненным'),
                subtitle: const Text(' даже с меньшим числом повторений'),
                onChanged: (v) =>
                    setDialogState(() => forced = v ?? false),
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
      ),
    );
    if (saved == true) {
      final weight =
          double.tryParse(weightController.text.trim().replaceAll(',', '.'));
      final reps = int.tryParse(repsController.text.trim());
      setState(() {
        _logs[(slotIndex, setIndex)] = _SetEntry()
          ..weight = weight
          ..reps = reps
          ..forced = forced;
      });
      _startRest(work: _isWorkSet(slot.scheme, setIndex));
    }
  }

  Future<void> _finish() async {
    final program = widget.program;
    final resolved = resolveWeek(program, _week);
    final day = program.days[_dayIndex];
    final repo = ref.read(repositoryProvider);
    final solo = widget.solo;

    final sets = <LoggedSet>[];
    for (final s in _visibleSlots) {
      final total = day.slots[s].scheme.sets + (_extra[s] ?? 0);
      for (var i = 0; i < total; i++) {
        final entry = _logs[(s, i)];
        sets.add(LoggedSet(
          exerciseId: day.slots[s].exercise.id,
          setIndex: i,
          plannedWeight: i < resolved[_dayIndex][s].weights.length
              ? resolved[_dayIndex][s].weights[i]
              : resolved[_dayIndex][s].weights.last,
          weight: entry?.weight,
          reps: entry?.reps,
          forced: entry?.forced ?? false,
        ));
      }
    }
    final comments = <String, String>{
      for (final s in _visibleSlots)
        day.slots[s].exercise.id: _commentControllers[s]?.text ?? '',
    };

    final completed = _allWorkSetsCompleted();
    var pastFailures = 0;
    if (!completed && solo == null) {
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

    final workoutDate = widget.date ?? DateTime.now();
    await repo.logWorkout(
      programId: program.id,
      week: _week,
      dayIndex: _dayIndex,
      date: workoutDate,
      sets: sets,
      comments: comments,
    );
    await repo.setCycleStart(program.id, workoutDate);
    // выполненный план снимается вместе с напоминанием
    final removedPlans = await repo.deletePlansFor(
        program.id, _week, _dayIndex, workoutDate);
    for (final planId in removedPlans) {
      await cancelPlanNotification(planId);
    }
    // выполнение раньше срока: будущий план этого дня снимается, а остальные
    // планы сдвигаются согласно настройке earlyShiftMode
    var shiftedDays = 0;
    var shiftedOne = false;
    var shiftMode = 'all';
    if (solo == null) {
      shiftMode = await repo.setting('earlyShiftMode') ?? 'all';
      final sameSlot = await repo.plansForProgramWeekDay(
          program.id, _week, _dayIndex);
      for (final p in sameSlot) {
        final planDay = DateTime(p.date.year, p.date.month, p.date.day);
        final workoutDay =
            DateTime(workoutDate.year, workoutDate.month, workoutDate.day);
        final delta = planDay.difference(workoutDay).inDays;
        if (delta <= 0) continue;
        await repo.deletePlan(p.id);
        await cancelPlanNotification(p.id);
        final later = await repo.plansAfter(program.id, p.date);
        final List<PlannedWorkoutRow> toShift;
        int shiftDays;
        switch (shiftMode) {
          case 'none':
            toShift = const [];
            shiftDays = 0;
          case 'weeks':
            shiftDays = (delta ~/ 7) * 7;
            toShift = shiftDays > 0 ? later : const [];
          case 'one':
            shiftDays = delta;
            toShift = later.isEmpty ? const [] : [later.first];
            shiftedOne = true;
          default:
            shiftDays = delta;
            toShift = later;
        }
        for (final o in toShift) {
          final when = o.date.subtract(Duration(days: shiftDays));
          await repo.updatePlan(o.id, date: when);
          await cancelPlanNotification(o.id);
          await schedulePlanNotification(
            o.id,
            when,
            'Тренировка запланирована',
            '${program.name} • неделя ${o.week} • '
            '${program.days[o.dayIndex].name}',
          );
        }
        shiftedDays = shiftDays;
      }
    }
    final cycleDone = solo == null &&
        action == ProgressionAction.advanceWeek &&
        _week >= program.weeks &&
        _dayIndex >= program.days.length - 1;
    if (cycleDone) {
      await repo.completeCycle(program.id, workoutDate);
    }
    cancelRestEnd();
    ref.invalidate(programsProvider);

    var (title, message) = solo != null
        ? (
            'Упражнение записано',
            '${day.slots[solo.$2].exercise.name}: ${sets.length} сетов '
                'записано в журнал. Неделя программы не изменена.',
          )
        : program.id.startsWith('unique-')
            ? (
                'Тренировка записана',
                'Уникальная тренировка сохранена в журнал и архив.',
              )
            : switch (action) {
            ProgressionAction.advanceWeek => _week >= program.weeks
                ? (
                    'Цикл завершён!',
                    'Программа отправлена в архив. Отдых '
                        '${program.restDaysAfter} дней, затем новый цикл '
                        'с новыми якорями (архив → «Новый цикл»).',
                  )
                : _dayIndex < program.days.length - 1
                    ? (
                        'Неделя выполнена!',
                        'Осталась тренировка «${program.days[_dayIndex + 1].name}» '
                            'недели $_week. Неделя сменится после неё.',
                      )
                    : (
                        'Неделя выполнена!',
                        'Следующая неделя: ${_week + 1}. Веса вырастут по матрице.',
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
    if (shiftedDays > 0) {
      final suffix = shiftedOne
          ? 'Следующая тренировка сдвинута на $shiftedDays дн. раньше.'
          : shiftMode == 'weeks'
              ? 'Расписание сдвинуто на ${shiftedDays ~/ 7} нед. раньше.'
              : 'Расписание сдвинуто на $shiftedDays дн. раньше.';
      message = '$message $suffix';
    }
    if (solo == null) {
      // Неделя программы растёт только после последнего дня недели.
      final nextWeek = action == ProgressionAction.advanceWeek &&
              _dayIndex >= program.days.length - 1
          ? (_week + 1).clamp(1, program.weeks)
          : _week;
      await repo.setSetting('currentWeek:${program.id}', '$nextWeek');
    }
    if (!mounted) return;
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
    if (setIndex >= scheme.sets) {
      label = 'Доп. подход ${setIndex - scheme.sets + 1}';
    } else if (scheme.matrix) {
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
              ' × ${entry.reps ?? '—'}'
              '${entry.forced ? ' • зачтено' : ''}',
            ),
      onTap: () => _logSet(slotIndex, setIndex, planned),
    );
  }

  Widget _exerciseCard(int s, List<double?> weights) {
    final slot = widget.program.days[_dayIndex].slots[s];
    final extraCount = _extra[s] ?? 0;
    final commentController = _commentControllers.putIfAbsent(
        s, () => TextEditingController());
    final workWeight = weights.length > 2 ? weights[2] : null;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Text(
              slot.exercise.name,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          if (slot.weekOffset != 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'Сдвиг недели ${slot.weekOffset > 0 ? '+' : ''}'
                '${slot.weekOffset} → тренируется неделя '
                '${_week + slot.weekOffset}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (slot.note != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                slot.note!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          for (var i = 0; i < slot.scheme.sets + extraCount; i++)
            _setRow(
              s,
              i,
              i < weights.length ? weights[i] : workWeight,
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: commentController,
              decoration: const InputDecoration(
                labelText: 'Комментарий к упражнению',
                isDense: true,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () => setState(() => _extra[s] = extraCount + 1),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Добавить подход'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final program = widget.program;
    final resolved = resolveWeek(program, _week);
    final restText =
        '${_restSeconds ~/ 60}:${(_restSeconds % 60).toString().padLeft(2, '0')}';
    if (program.days.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text('Тренировка • неделя $_week')),
        body: const Center(
            child: Text('В программе нет дней — добавьте их в редакторе')),
      );
    }
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.solo != null
              ? 'Отдельно • неделя $_week'
              : 'Тренировка • неделя $_week')),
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
                      });
                    },
                  ),
                ),
                if (widget.solo == null) ...[
                  const SizedBox(width: 16),
                  Expanded(
                    child: DropdownButton<int>(
                      value: _dayIndex,
                      isExpanded: true,
                      items: [
                        for (var d = 0; d < program.days.length; d++)
                          DropdownMenuItem(
                              value: d, child: Text(program.days[d].name)),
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
                      _restEndsAt = null;
                      cancelRestEnd();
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
                for (final s in _visibleSlots)
                  _exerciseCard(s, resolved[_dayIndex][s].weights),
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
