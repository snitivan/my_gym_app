import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/matrix.dart';
import '../core/program.dart';
import '../core/serialization.dart';
import '../data/calendar_fill.dart';
import '../data/database.dart';
import '../data/excel_export.dart';
import '../data/file_save.dart';
import '../data/repository.dart';
import 'providers.dart';
import 'program_editor_screen.dart';
import 'workout_screen.dart';

/// Экран программы: матрица весов по неделям, ввод якорей, правки ячеек,
/// длина цикла, сохранение и история версий.
class ProgramScreen extends ConsumerStatefulWidget {
  const ProgramScreen({super.key, required this.program});

  final Program program;

  @override
  ConsumerState<ProgramScreen> createState() => _ProgramScreenState();
}

class _ProgramScreenState extends ConsumerState<ProgramScreen> {
  late Program _program;
  bool _dirty = false;
  // Контроллеры диалогов живут до dispose экрана: диалог ещё анимируется
  // закрытием, когда код уже продолжает выполнение.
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

  @override
  void initState() {
    super.initState();
    _program = widget.program;
    _loadMeta();
  }

  ProgramMeta? _meta;
  WorkoutDraftRow? _draft;

  Future<void> _loadMeta() async {
    final repo = ref.read(repositoryProvider);
    final meta = await repo.programMeta(_program.id);
    final draft = await repo.draftByKey(_program.id);
    if (!mounted) return;
    setState(() {
      _meta = meta;
      _draft = draft;
    });
  }

  Future<void> _continueDraft() async {
    final draft = _draft;
    if (draft == null) return;
    (int, int)? solo;
    try {
      final j = jsonDecode(draft.stateJson) as Map<String, dynamic>;
      final s = j['solo'] as List<dynamic>?;
      if (s != null) {
        solo = ((s[0] as num).toInt(), (s[1] as num).toInt());
      }
    } catch (_) {}
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WorkoutScreen(
        program: _program,
        initialWeek: draft.week,
        initialDayIndex: draft.dayIndex,
        solo: solo,
        date: draft.date,
        resume: true,
      ),
    ));
    await _reloadProgram();
  }

  /// После тренировки/соло программа могла измениться (неделя упражнения).
  Future<void> _reloadProgram() async {
    final updated =
        await ref.read(repositoryProvider).program(_program.id);
    if (!mounted || updated == null) return;
    setState(() => _program = updated);
    await _loadMeta();
  }

  Future<void> _archive() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Отправить «${_program.name}» в архив?'),
        content: const Text(
            'Программа исчезнет из активного списка; журнал и рекорды '
            'останутся. Вернуть можно из архива.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('В архив'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(repositoryProvider).archiveProgram(_program.id);
    ref.invalidate(programsProvider);
    await _loadMeta();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Программа в архиве')),
    );
  }

  void _update(Program next) {
    setState(() {
      _program = next;
      _dirty = true;
    });
  }

  Program _withWeeks(int weeks) {
    final p = _program;
    return Program(
      id: p.id,
      name: p.name,
      weeks: weeks,
      restDaysAfter: p.restDaysAfter,
      description: p.description,
      days: p.days,
    );
  }

  Program _mapSlots(
      ExerciseSlot Function(int dayIndex, int slotIndex, ExerciseSlot slot) f) {
    final p = _program;
    return Program(
      id: p.id,
      name: p.name,
      weeks: p.weeks,
      restDaysAfter: p.restDaysAfter,
      description: p.description,
      days: [
        for (var d = 0; d < p.days.length; d++)
          ProgramDay(name: p.days[d].name, slots: [
            for (var s = 0; s < p.days[d].slots.length; s++)
              f(d, s, p.days[d].slots[s]),
          ]),
      ],
    );
  }

  ExerciseSlot _copySlot(
    ExerciseSlot slot, {
    double? anchor,
    bool clearAnchor = false,
    MatrixOverrides? overrides,
  }) =>
      ExerciseSlot(
        exercise: slot.exercise,
        scheme: slot.scheme,
        anchor: clearAnchor ? null : (anchor ?? slot.anchor),
        overrides: overrides ?? slot.overrides,
        percentOf: slot.percentOf,
        note: slot.note,
      );

  void _setAnchor(String exerciseId, double? anchor) {
    _update(_mapSlots((d, s, slot) =>
        slot.exercise.id == exerciseId && slot.percentOf == null
            ? _copySlot(slot, anchor: anchor, clearAnchor: anchor == null)
            : slot));
  }

  void _setOverride(
      int dayIndex, int slotIndex, int week, MatrixColumn column, double? weight) {
    _update(_mapSlots((d, s, slot) {
      if (d != dayIndex || s != slotIndex) return slot;
      final overrides = Map<(int, MatrixColumn), double>.of(slot.overrides);
      if (weight == null) {
        overrides.remove((week, column));
      } else {
        overrides[(week, column)] = weight;
      }
      return _copySlot(slot, overrides: overrides);
    }));
  }

  Future<void> _fillCalendarDialog() async {
    const wdNames = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    var startDate = DateTime.now();
    var hour = 18;
    var minute = 0;
    var replace = true;
    final weekdays = [
      for (var i = 0; i < _program.days.length; i++)
        _program.days[i].weekday ??
            weekdayFromName(_program.days[i].name) ??
            ((DateTime.now().weekday + i - 1) % 7 + 1),
    ];
    final dayHours = [
      for (final day in _program.days) day.hour ?? 18,
    ];
    final dayMinutes = [
      for (final day in _program.days) day.minute ?? 0,
    ];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Заполнить календарь по датам'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                        'Дата старта: ${startDate.day.toString().padLeft(2, '0')}.'
                        '${startDate.month.toString().padLeft(2, '0')}.'
                        '${startDate.year}'),
                    trailing: const Icon(Icons.event),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: startDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        setDialogState(() => startDate = picked);
                      }
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                        'Время: ${hour.toString().padLeft(2, '0')}:'
                        '${minute.toString().padLeft(2, '0')}'),
                    trailing: const Icon(Icons.access_time),
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay(hour: hour, minute: minute),
                      );
                      if (picked != null) {
                        setDialogState(() {
                          hour = picked.hour;
                          minute = picked.minute;
                        });
                      }
                    },
                  ),
                  for (var i = 0; i < _program.days.length; i++)
                    Row(
                      children: [
                        Expanded(child: Text(_program.days[i].name)),
                        DropdownButton<int>(
                          value: weekdays[i],
                          items: [
                            for (var wd = 1; wd <= 7; wd++)
                              DropdownMenuItem(
                                  value: wd, child: Text(wdNames[wd - 1])),
                          ],
                          onChanged: (v) => setDialogState(
                              () => weekdays[i] = v ?? weekdays[i]),
                        ),
                        TextButton(
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: ctx,
                              initialTime: TimeOfDay(
                                  hour: dayHours[i], minute: dayMinutes[i]),
                            );
                            if (picked != null) {
                              setDialogState(() {
                                dayHours[i] = picked.hour;
                                dayMinutes[i] = picked.minute;
                              });
                            }
                          },
                          child: Text(
                              '${dayHours[i].toString().padLeft(2, '0')}:'
                              '${dayMinutes[i].toString().padLeft(2, '0')}'),
                        ),
                      ],
                    ),
                  CheckboxListTile(
                    value: replace,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Заменить существующие планы программы'),
                    onChanged: (v) =>
                        setDialogState(() => replace = v ?? true),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Заполнить'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final program = Program(
      id: _program.id,
      name: _program.name,
      weeks: _program.weeks,
      restDaysAfter: _program.restDaysAfter,
      description: _program.description,
      days: [
        for (var i = 0; i < _program.days.length; i++)
          ProgramDay(
            name: _program.days[i].name,
            weekday: weekdays[i],
            hour: dayHours[i],
            minute: dayMinutes[i],
            slots: _program.days[i].slots,
          ),
      ],
    );
    final repo = ref.read(repositoryProvider);
    await repo.saveProgram(program, versionLabel: 'дни недели для календаря');
    final count = await fillCalendar(repo, program, startDate, hour, minute,
        replaceExisting: replace);
    if (!mounted) return;
    setState(() => _program = program);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('В календарь добавлено тренировок: $count')),
    );
  }

  Future<void> _exportExcel() async {
    final bytes = exportProgramXlsx(_program);
    final safeName =
        _program.name.replaceAll(RegExp(r'[^\wа-яА-ЯёЁ -]'), '_');
    final path = await saveBytes(bytes, '$safeName.xlsx');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Excel сохранён: $path')),
    );
  }

  Future<void> _openEditor() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProgramEditorScreen(program: _program),
    ));
    final updated =
        await ref.read(repositoryProvider).program(_program.id);
    if (!mounted || updated == null) return;
    setState(() {
      _program = updated;
      _dirty = false;
    });
  }

  Future<void> _openSolo(int d, int s) async {
    final saved = await ref
        .read(repositoryProvider)
        .setting('currentWeek:${_program.id}');
    final week = int.tryParse(saved ?? '') ?? 1;
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WorkoutScreen(
          program: _program, initialWeek: week, solo: (d, s)),
    ));
    await _reloadProgram();
  }

  Future<void> _openWorkout() async {
    final saved = await ref
        .read(repositoryProvider)
        .setting('currentWeek:${_program.id}');
    final week = int.tryParse(saved ?? '') ?? 1;
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WorkoutScreen(program: _program, initialWeek: week),
    ));
    await _reloadProgram();
  }

  Future<void> _save() async {
    await ref
        .read(repositoryProvider)
        .saveProgram(_program, versionLabel: 'правка');
    ref.invalidate(programsProvider);
    if (!mounted) return;
    setState(() => _dirty = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Программа сохранена')),
    );
  }

  Future<void> _showVersions() async {
    final rows =
        await ref.read(repositoryProvider).programVersionRows(_program.id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Версии программы'),
        children: [
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Пока нет сохранённых версий'),
            ),
          for (final row in rows)
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(ctx);
                _update(decodeProgram(row.structureJson));
              },
              child: Text(
                '${row.createdAt.toString().substring(0, 16)}'
                '${row.label.isEmpty ? '' : ' • ${row.label}'}',
              ),
            ),
        ],
      ),
    );
  }

  Future<double?> _editNumber({
    required String title,
    required String label,
    required String helper,
    double? current,
  }) async {
    final controller = _newController(_fmtNullable(current));
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType:
              const TextInputType.numberWithOptions(decimal: true, signed: true),
          decoration: InputDecoration(labelText: label, helperText: helper),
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
    final text = controller.text.trim().replaceAll(',', '.');
    if (saved != true) return current;
    if (text.isEmpty) return null;
    return double.tryParse(text) ?? current;
  }

  Future<void> _editAnchor(Exercise exercise) async {
    final current = _program.days
        .expand((d) => d.slots)
        .firstWhere((s) => s.exercise.id == exercise.id && s.percentOf == null)
        .anchor;
    final value = await _editNumber(
      title: exercise.name,
      label: 'Якорь: рабочий вес 5-й недели, кг',
      helper: 'Пусто — убрать якорь',
      current: current,
    );
    if (value != current) _setAnchor(exercise.id, value);
  }

  Future<void> _editCell(
      int d, int s, int week, MatrixColumn column, double? current) async {
    final slot = _program.days[d].slots[s];
    final value = await _editNumber(
      title: '${slot.exercise.name} • неделя $week',
      label: 'Вес, кг',
      helper: 'Пусто — сбросить правку к расчёту',
      current: current,
    );
    if (value != current) _setOverride(d, s, week, column, value);
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  String _fmtNullable(double? v) => v == null ? '' : _fmt(v);

  Widget _headerCell(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Text(text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.bold)),
      );

  Widget _weightCell(
      int d, int s, int week, MatrixColumn column, double? weight) {
    final overridden =
        _program.days[d].slots[s].overrides.containsKey((week, column));
    return InkWell(
      onTap: () => _editCell(d, s, week, column, weight),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Text(
          weight == null ? '—' : _fmt(weight),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: overridden ? FontWeight.bold : FontWeight.normal,
            color: overridden ? Theme.of(context).colorScheme.primary : null,
          ),
        ),
      ),
    );
  }

  Widget _buildSlot(int d, int s, List<List<List<SlotPrescription>>> resolved) {
    final slot = _program.days[d].slots[s];
    final computed = slot.scheme.matrix &&
        (slot.anchor != null || slot.percentOf != null);
    if (!computed) {
      return Card(
        child: ListTile(
          title: Text(slot.exercise.name),
          subtitle: Text(
            '${slot.scheme.sets}×${slot.scheme.reps}'
            '${slot.weekOffset != 0 ? ' • сдвиг недели ${slot.weekOffset > 0 ? '+' : ''}${slot.weekOffset}' : ''}'
            '${slot.note != null ? ' • ${slot.note}' : ''}',
          ),
        ),
      );
    }
    final reps = slot.scheme.reps;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(slot.exercise.name,
                      style: Theme.of(context).textTheme.titleSmall),
                ),
                IconButton(
                  tooltip: 'Тренировать отдельно',
                  icon: const Icon(Icons.play_circle_outline, size: 20),
                  onPressed: () => _openSolo(d, s),
                ),
                if (slot.percentOf == null)
                  TextButton.icon(
                    onPressed: () => _editAnchor(slot.exercise),
                    icon: const Icon(Icons.edit, size: 16),
                    label: Text(slot.anchor == null
                        ? 'задать якорь'
                        : 'якорь ${_fmt(slot.anchor!)}'),
                  )
                else
                  Text(
                    '${(slot.percentOf!.fraction * 100).round()}% от Пн',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
            if (slot.weekOffset != 0)
              Text(
                'Сдвиг недели ${slot.weekOffset > 0 ? '+' : ''}'
                '${slot.weekOffset} (неделя упражнения = неделя программы '
                '${slot.weekOffset > 0 ? '+' : '−'} ${slot.weekOffset.abs()})',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (slot.note != null)
              Text(slot.note!, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Table(
                defaultColumnWidth: const FixedColumnWidth(72),
                border: TableBorder.all(
                    color: Theme.of(context).colorScheme.outlineVariant),
                children: [
                  TableRow(children: [
                    _headerCell('Неделя'),
                    _headerCell('1×$reps'),
                    _headerCell('1×$reps'),
                    _headerCell('3×$reps'),
                  ]),
                  for (var w = 1; w <= _program.weeks; w++)
                    TableRow(children: [
                      _headerCell('$w'),
                      _weightCell(d, s, w, MatrixColumn.warmup1,
                          resolved[w - 1][d][s].weights[0]),
                      _weightCell(d, s, w, MatrixColumn.warmup2,
                          resolved[w - 1][d][s].weights[1]),
                      _weightCell(d, s, w, MatrixColumn.work,
                          resolved[w - 1][d][s].weights[2]),
                    ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolved = [
      for (var w = 1; w <= _program.weeks; w++) resolveWeek(_program, w),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_program.name),
        actions: [
          IconButton(
            onPressed: _fillCalendarDialog,
            icon: const Icon(Icons.event_available),
            tooltip: 'Заполнить календарь по датам',
          ),
          IconButton(
            onPressed: _exportExcel,
            icon: const Icon(Icons.download),
            tooltip: 'Экспорт в Excel',
          ),
          IconButton(
            onPressed: _openEditor,
            icon: const Icon(Icons.edit),
            tooltip: 'Редактор / комбинатор',
          ),
          IconButton(
            onPressed: _openWorkout,
            icon: const Icon(Icons.fitness_center),
            tooltip: 'Тренировка',
          ),
          IconButton(
            onPressed: _archive,
            icon: const Icon(Icons.archive_outlined),
            tooltip: 'В архив',
          ),
          IconButton(
            onPressed: _showVersions,
            icon: const Icon(Icons.history),
            tooltip: 'Версии программы',
          ),
          IconButton(
            onPressed: _dirty ? _save : null,
            icon: const Icon(Icons.save),
            tooltip: 'Сохранить',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_draft != null)
            Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: ListTile(
                leading: const Icon(Icons.play_circle_outline),
                title: const Text('Незавершённая тренировка'),
                subtitle: Text(
                    'Неделя ${_draft!.week} • день ${_draft!.dayIndex + 1}'),
                trailing: FilledButton(
                  onPressed: _continueDraft,
                  child: const Text('Продолжить'),
                ),
              ),
            ),
          if (_meta?.startedAt != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Цикл: старт '
                '${_meta!.startedAt!.day.toString().padLeft(2, '0')}.'
                '${_meta!.startedAt!.month.toString().padLeft(2, '0')}.'
                '${_meta!.startedAt!.year}'
                '${_meta?.completedAt != null ? ' • завершён '
                    '${_meta!.completedAt!.day.toString().padLeft(2, '0')}.'
                    '${_meta!.completedAt!.month.toString().padLeft(2, '0')}.'
                    '${_meta!.completedAt!.year}' : ''}'
                '${_meta?.archivedAt != null ? ' • в архиве' : ''}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Row(
            children: [
              Text('Недель: ${_program.weeks}'),
              IconButton(
                onPressed: _program.weeks > 5
                    ? () => _update(_withWeeks(_program.weeks - 1))
                    : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              IconButton(
                onPressed: _program.weeks < 26
                    ? () => _update(_withWeeks(_program.weeks + 1))
                    : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          for (var d = 0; d < _program.days.length; d++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_program.days[d].name,
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            for (var s = 0; s < _program.days[d].slots.length; s++)
              _buildSlot(d, s, resolved),
          ],
        ],
      ),
    );
  }
}
