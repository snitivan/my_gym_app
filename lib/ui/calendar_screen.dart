import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/program.dart';
import '../data/database.dart';
import '../data/rest_notification.dart';
import 'providers.dart';
import 'unique_workout_screen.dart';
import 'workout_detail.dart';
import 'workout_screen.dart';

const _monthNames = [
  'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь',
  'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь',
];
const _weekdayNames = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

String _fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

DateTime _dayKey(DateTime d) => DateTime(d.year, d.month, d.day);

/// Календарь тренировок: отметки дней, даты цикла, добавление тренировки
/// на выбранную дату (в том числе задним числом).
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key, this.active = true});

  /// Вкладка видима: при переключении на неё данные перезагружаются
  /// (вкладки живут в IndexedStack и иначе показывают устаревший список).
  final bool active;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  Map<DateTime, List<WorkoutRow>> _byDay = {};
  Map<DateTime, List<PlannedWorkoutRow>> _plansByDay = {};
  Map<String, Program> _programs = {};
  Map<int, String> _testModeByWorkout = {};
  bool _loading = true;
  final List<TextEditingController> _dialogControllers = [];

  TextEditingController _newController([String text = '']) {
    final controller = TextEditingController(text: text);
    _dialogControllers.add(controller);
    return controller;
  }

  @override
  void dispose() {
    for (final controller in _dialogControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  String _planDayName(PlannedWorkoutRow p) {
    final pr = _programs[p.programId];
    if (pr != null && p.dayIndex >= 0 && p.dayIndex < pr.days.length) {
      return pr.days[p.dayIndex].name;
    }
    return 'день ${p.dayIndex + 1}';
  }

  bool _isMissed(PlannedWorkoutRow p) {
    if (!p.date.isBefore(DateTime.now())) return false;
    final done = (_byDay[_dayKey(p.date)] ?? []).any((w) =>
        w.programId == p.programId &&
        w.week == p.week &&
        w.dayIndex == p.dayIndex);
    return !done;
  }

  PopupMenuButton<String> _planMenu(PlannedWorkoutRow p,
      {BuildContext? dialogCtx}) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert, size: 18),
      onSelected: (action) async {
        if (dialogCtx != null) Navigator.pop(dialogCtx);
        if (action == 'edit') await _editPlan(p);
        if (action == 'tomorrow') await _movePlanTomorrow(p);
        if (action == 'date') await _movePlanToDate(p);
        if (action == 'delete') {
          await ref.read(repositoryProvider).deletePlan(p.id);
          await cancelPlanNotification(p.id);
          await _load();
        }
      },
      itemBuilder: (ctx) => [
        const PopupMenuItem(value: 'edit', child: Text('Изменить план')),
        const PopupMenuItem(
            value: 'tomorrow', child: Text('Перенести на завтра')),
        const PopupMenuItem(value: 'date', child: Text('Перенести на дату…')),
        const PopupMenuItem(value: 'delete', child: Text('Удалить план')),
      ],
    );
  }

  Future<void> _movePlanTomorrow(PlannedWorkoutRow p) async {
    final now = DateTime.now();
    final when = DateTime(
        now.year, now.month, now.day + 1, p.date.hour, p.date.minute);
    final repo = ref.read(repositoryProvider);
    await repo.updatePlan(p.id, date: when);
    await cancelPlanNotification(p.id);
    final program = _programs[p.programId];
    await schedulePlanNotification(
      p.id,
      when,
      'Тренировка запланирована',
      '${program?.name ?? p.programId} • неделя ${p.week} • '
      '${_planDayName(p)}',
    );
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('План перенесён на ${_fmtDate(when)}')),
    );
  }

  Future<void> _movePlanToDate(PlannedWorkoutRow p) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: p.date.isBefore(now) ? now : p.date,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    final when = DateTime(
        picked.year, picked.month, picked.day, p.date.hour, p.date.minute);
    final repo = ref.read(repositoryProvider);
    await repo.updatePlan(p.id, date: when);
    await cancelPlanNotification(p.id);
    final program = _programs[p.programId];
    await schedulePlanNotification(
      p.id,
      when,
      'Тренировка запланирована',
      '${program?.name ?? p.programId} • неделя ${p.week} • '
      '${_planDayName(p)}',
    );
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('План перенесён на ${_fmtDate(when)}')),
    );
  }

  Future<void> _editPlan(PlannedWorkoutRow p) async {
    final program = _programs[p.programId];
    if (program == null) return;
    var date = DateTime(p.date.year, p.date.month, p.date.day);
    var time = TimeOfDay(hour: p.date.hour, minute: p.date.minute);
    var dayIndex = p.dayIndex;
    final noteController = _newController(p.note);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Изменить план'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Дата: ${_fmtDate(date)}'),
                trailing: const Icon(Icons.event),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: date,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) setDialogState(() => date = picked);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Время: ${time.format(ctx)}'),
                trailing: const Icon(Icons.access_time),
                onTap: () async {
                  final picked =
                      await showTimePicker(context: ctx, initialTime: time);
                  if (picked != null) setDialogState(() => time = picked);
                },
              ),
              DropdownButton<int>(
                value: dayIndex,
                isExpanded: true,
                items: [
                  for (var d = 0; d < program.days.length; d++)
                    DropdownMenuItem(
                        value: d, child: Text(program.days[d].name)),
                ],
                onChanged: (v) =>
                    setDialogState(() => dayIndex = v ?? dayIndex),
              ),
              TextField(
                controller: noteController,
                decoration:
                    const InputDecoration(labelText: 'Комментарий к плану'),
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
    if (confirmed != true || !mounted) return;
    final repo = ref.read(repositoryProvider);
    // замена целевого дня: если на выбранный день уже есть план той же
    // недели — дни обмениваются (пт ↔ пн)
    if (dayIndex != p.dayIndex) {
      final others = await repo.allPlans();
      for (final o in others) {
        if (o.id != p.id &&
            o.programId == p.programId &&
            o.week == p.week &&
            o.dayIndex == dayIndex) {
          await repo.updatePlan(o.id, dayIndex: p.dayIndex);
          await cancelPlanNotification(o.id);
          await schedulePlanNotification(
            o.id,
            o.date,
            'Тренировка запланирована',
            '${program.name} • неделя ${o.week} • '
            '${program.days[p.dayIndex].name}',
          );
        }
      }
    }
    final when =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    await repo.updatePlan(p.id,
        date: when, dayIndex: dayIndex, note: noteController.text.trim());
    await cancelPlanNotification(p.id);
    await schedulePlanNotification(
      p.id,
      when,
      'Тренировка запланирована',
      '${program.name} • неделя ${p.week} • ${program.days[dayIndex].name}',
    );
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('План обновлён')),
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CalendarScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _load();
  }

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    final workouts = await repo.workouts();
    final programs = await repo.programs(includeArchived: true);
    final plans = await repo.allPlans();
    final tests = await repo.testWorkouts();
    final byDay = <DateTime, List<WorkoutRow>>{};
    for (final w in workouts) {
      byDay.putIfAbsent(_dayKey(w.date), () => []).add(w);
    }
    final plansByDay = <DateTime, List<PlannedWorkoutRow>>{};
    for (final p in plans) {
      plansByDay.putIfAbsent(_dayKey(p.date), () => []).add(p);
    }
    if (!mounted) return;
    setState(() {
      _byDay = byDay;
      _plansByDay = plansByDay;
      _programs = {for (final p in programs) p.id: p};
      _testModeByWorkout = {
        for (final t in tests)
          if (t.workoutId != null) t.workoutId!: t.mode,
      };
      _loading = false;
    });
  }

  String _testLabel(WorkoutRow w) {
    final mode = _testModeByWorkout[w.id];
    if (mode == '5rm') return ' • Замер 5RM';
    if (mode == '1rm') return ' • Замер 1RM';
    return '';
  }

  Future<void> _openDay(DateTime day) async {
    final workouts = _byDay[day] ?? [];
    final plans = _plansByDay[day] ?? [];
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_fmtDate(day)),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (workouts.isEmpty && plans.isEmpty)
                const Text('Тренировок и планов в этот день нет.'),
              for (final w in workouts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: InkWell(
                    onTap: () {
                      Navigator.pop(ctx);
                      showWorkoutDetail(context, ref.read(repositoryProvider),
                          w, _programs[w.programId]);
                    },
                    child: Text(
                      '${_programs[w.programId]?.name ?? w.programId}'
                      ' • неделя ${w.week} • день ${w.dayIndex + 1}'
                      '${_testLabel(w)}'
                      ' — тап: данные тренировки',
                    ),
                  ),
                ),
              for (final p in plans)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () {
                                Navigator.pop(ctx);
                                final program = _programs[p.programId];
                                if (program == null) return;
                                Navigator.of(context).push(MaterialPageRoute(
                                  builder: (_) => WorkoutScreen(
                                    program: program,
                                    initialWeek: p.week,
                                    initialDayIndex: p.dayIndex,
                                    date: p.date,
                                  ),
                                ));
                              },
                              child: Text(
                                'План ${p.date.hour.toString().padLeft(2, '0')}:'
                                '${p.date.minute.toString().padLeft(2, '0')}'
                                ' • ${_programs[p.programId]?.name ?? p.programId}'
                                ' • неделя ${p.week} • ${_planDayName(p)}'
                                '${_isMissed(p) ? ' • пропущена' : ''}',
                              ),
                            ),
                          ),
                          _planMenu(p, dialogCtx: ctx),
                        ],
                      ),
                      if (_programs[p.programId] != null)
                        for (final line in sessionLines(
                            _programs[p.programId]!, p.week, p.dayIndex))
                          Text(line,
                              style: Theme.of(ctx).textTheme.bodySmall),
                      if (p.note.isNotEmpty)
                        Text('Комментарий: ${p.note}',
                            style: Theme.of(ctx).textTheme.bodySmall),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Закрыть'),
          ),
          FilledButton.tonal(
            onPressed: () {
              Navigator.pop(ctx);
              _planWorkout(day);
            },
            child: const Text('Запланировать'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _addWorkout(day);
            },
            child: const Text('Добавить тренировку'),
          ),
          FilledButton.tonal(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => UniqueWorkoutScreen(date: day),
              ));
            },
            child: const Text('Уникальная'),
          ),
        ],
      ),
    );
  }

  Future<void> _planWorkout(DateTime day) async {
    final programs = await ref.read(repositoryProvider).programs();
    if (!mounted || programs.isEmpty) return;
    var programId = programs.first.id;
    var week = 1;
    var dayIndex = 0;
    var time = const TimeOfDay(hour: 18, minute: 0);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final program = programs.firstWhere((p) => p.id == programId);
          return AlertDialog(
            title: Text('План на ${_fmtDate(day)}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<String>(
                  value: programId,
                  isExpanded: true,
                  items: [
                    for (final p in programs)
                      DropdownMenuItem(value: p.id, child: Text(p.name)),
                  ],
                  onChanged: (v) => setDialogState(() {
                    programId = v ?? programId;
                    week = 1;
                    dayIndex = 0;
                  }),
                ),
                DropdownButton<int>(
                  value: week.clamp(1, program.weeks),
                  isExpanded: true,
                  items: [
                    for (var w = 1; w <= program.weeks; w++)
                      DropdownMenuItem(value: w, child: Text('Неделя $w')),
                  ],
                  onChanged: (v) => setDialogState(() => week = v ?? week),
                ),
                DropdownButton<int>(
                  value: dayIndex.clamp(0, program.days.length - 1),
                  isExpanded: true,
                  items: [
                    for (var d = 0; d < program.days.length; d++)
                      DropdownMenuItem(
                          value: d, child: Text(program.days[d].name)),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => dayIndex = v ?? dayIndex),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Время: ${time.format(ctx)}'),
                  trailing: const Icon(Icons.access_time),
                  onTap: () async {
                    final picked = await showTimePicker(
                        context: ctx, initialTime: time);
                    if (picked != null) {
                      setDialogState(() => time = picked);
                    }
                  },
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
                child: const Text('Сохранить план'),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;
    final when =
        DateTime(day.year, day.month, day.day, time.hour, time.minute);
    final repo = ref.read(repositoryProvider);
    final id = await repo.addPlan(
        programId: programId, week: week, dayIndex: dayIndex, date: when);
    final program = programs.firstWhere((p) => p.id == programId);
    await schedulePlanNotification(
      id,
      when,
      'Тренировка запланирована',
      '${program.name} • неделя $week • ${program.days[dayIndex].name}',
    );
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(
              'Напоминание: ${_fmtDate(when)} в ${time.format(context)}')),
    );
  }

  Future<void> _addWorkout(DateTime day) async {
    final programs = await ref.read(repositoryProvider).programs();
    if (!mounted || programs.isEmpty) return;
    var programId = programs.first.id;
    var week = 1;
    var dayIndex = 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final program =
              programs.firstWhere((p) => p.id == programId);
          return AlertDialog(
            title: Text('Тренировка на ${_fmtDate(day)}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<String>(
                  value: programId,
                  isExpanded: true,
                  items: [
                    for (final p in programs)
                      DropdownMenuItem(value: p.id, child: Text(p.name)),
                  ],
                  onChanged: (v) => setDialogState(() {
                    programId = v ?? programId;
                    week = 1;
                    dayIndex = 0;
                  }),
                ),
                DropdownButton<int>(
                  value: week.clamp(1, program.weeks),
                  isExpanded: true,
                  items: [
                    for (var w = 1; w <= program.weeks; w++)
                      DropdownMenuItem(value: w, child: Text('Неделя $w')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => week = v ?? week),
                ),
                DropdownButton<int>(
                  value: dayIndex.clamp(0, program.days.length - 1),
                  isExpanded: true,
                  items: [
                    for (var d = 0; d < program.days.length; d++)
                      DropdownMenuItem(
                          value: d, child: Text(program.days[d].name)),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => dayIndex = v ?? dayIndex),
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
                child: const Text('Открыть тренировку'),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;
    final program = programs.firstWhere((p) => p.id == programId);
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WorkoutScreen(
        program: program,
        initialWeek: week,
        initialDayIndex: dayIndex,
        date: day,
      ),
    ));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final first = DateTime(_month.year, _month.month, 1);
    final offset = first.weekday - 1;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final today = _dayKey(DateTime.now());
    final now = DateTime.now();
    final futurePlans = [
      for (final list in _plansByDay.values) ...list,
    ]
      ..removeWhere((p) => p.date.isBefore(now))
      ..sort((a, b) => a.date.compareTo(b.date));
    final missedPlans = [
      for (final list in _plansByDay.values) ...list,
    ]
      ..removeWhere((p) => !_isMissed(p))
      ..sort((a, b) => a.date.compareTo(b.date));
    return Scaffold(
      appBar: AppBar(
        title: Text('${_monthNames[_month.month - 1]} ${_month.year}'),
        actions: [
          IconButton(
            onPressed: () => setState(() =>
                _month = DateTime(_month.year, _month.month - 1)),
            icon: const Icon(Icons.chevron_left),
            tooltip: 'Предыдущий месяц',
          ),
          IconButton(
            onPressed: () => setState(() =>
                _month = DateTime(_month.year, _month.month + 1)),
            icon: const Icon(Icons.chevron_right),
            tooltip: 'Следующий месяц',
          ),
          IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            tooltip: 'Обновить',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    for (final name in _weekdayNames)
                      Expanded(
                        child: Center(
                          child: Text(name,
                              style: Theme.of(context).textTheme.bodySmall),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                GridView.count(
                  crossAxisCount: 7,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    for (var i = 0; i < offset; i++) const SizedBox(),
                    for (var d = 1; d <= daysInMonth; d++)
                      Builder(builder: (context) {
                        final day = DateTime(_month.year, _month.month, d);
                        final workouts = _byDay[day] ?? [];
                        final isToday = day == today;
                        return InkWell(
                          onTap: () => _openDay(day),
                          child: Container(
                            margin: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: isToday
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context)
                                        .colorScheme
                                        .outlineVariant,
                                width: isToday ? 2 : 1,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text('$d'),
                                if (workouts.isNotEmpty)
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                if ((_plansByDay[day] ?? []).isNotEmpty)
                                  Icon(
                                    Icons.notifications_active,
                                    size: 12,
                                    color:
                                        Theme.of(context).colorScheme.tertiary,
                                  ),
                              ],
                            ),
                          ),
                        );
                      }),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Тап по дню — тренировки и планы этого дня. «Запланировать» '
                  '— напоминание в выбранные дату и время; колокольчик — день '
                  'с планом. Точка — день с тренировкой.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                Text('Ближайшие планы',
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                if (futurePlans.isEmpty)
                  const Text(
                      'Планов пока нет — создайте через тап по дню и '
                      '«Запланировать».'),
                for (final p in futurePlans)
                  Card(
                    child: ListTile(
                      title: Text('${fmtDate(p.date)} ${fmtTime(p.date)}'),
                      subtitle: Text(
                        '${_programs[p.programId]?.name ?? p.programId}'
                        ' • неделя ${p.week} • ${_planDayName(p)}\n'
                        '${(_programs[p.programId] == null ? <String>[] : sessionLines(_programs[p.programId]!, p.week, p.dayIndex)).join('\n')}'
                        '${p.note.isNotEmpty ? '\nКомментарий: ${p.note}' : ''}',
                      ),
                      isThreeLine: true,
                      onTap: () {
                        final program = _programs[p.programId];
                        if (program == null) return;
                        Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => WorkoutScreen(
                            program: program,
                            initialWeek: p.week,
                            initialDayIndex: p.dayIndex,
                            date: p.date,
                          ),
                        ));
                      },
                      trailing: _planMenu(p),
                    ),
                  ),
                const SizedBox(height: 16),
                Text('Пропущенные',
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                if (missedPlans.isEmpty)
                  const Text('Пропущенных планов нет.'),
                for (final p in missedPlans)
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          title: Text('${fmtDate(p.date)} ${fmtTime(p.date)}'),
                          subtitle: Text(
                            '${_programs[p.programId]?.name ?? p.programId}'
                            ' • неделя ${p.week} • ${_planDayName(p)}',
                          ),
                          trailing: _planMenu(p),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => _movePlanTomorrow(p),
                              child: const Text('На завтра'),
                            ),
                            TextButton(
                              onPressed: () => _movePlanToDate(p),
                              child: const Text('На дату…'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
