import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/program.dart';
import '../data/database.dart';
import '../data/rest_notification.dart';
import 'providers.dart';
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
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  Map<DateTime, List<WorkoutRow>> _byDay = {};
  Map<DateTime, List<PlannedWorkoutRow>> _plansByDay = {};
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
    final programs = await repo.programs(includeArchived: true);
    final plans = await repo.allPlans();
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
      _loading = false;
    });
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
                                ' • неделя ${p.week} • день ${p.dayIndex + 1}',
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Удалить план',
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () async {
                              Navigator.pop(ctx);
                              await ref.read(repositoryProvider).deletePlan(p.id);
                              await cancelPlanNotification(p.id);
                              await _load();
                              if (mounted) _openDay(day);
                            },
                          ),
                        ],
                      ),
                      if (_programs[p.programId] != null)
                        for (final line in sessionLines(
                            _programs[p.programId]!, p.week, p.dayIndex))
                          Text(line,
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
                        ' • неделя ${p.week} • день ${p.dayIndex + 1}\n'
                        '${(_programs[p.programId] == null ? <String>[] : sessionLines(_programs[p.programId]!, p.week, p.dayIndex)).join('\n')}',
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
                      trailing: IconButton(
                        tooltip: 'Удалить план',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await ref.read(repositoryProvider).deletePlan(p.id);
                          await cancelPlanNotification(p.id);
                          await _load();
                        },
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
