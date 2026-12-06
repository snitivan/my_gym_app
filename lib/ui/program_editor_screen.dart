import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/presets.dart';
import '../core/program.dart';
import 'providers.dart';

const _schemeChoices = <(String, SetScheme)>[
  ('5×5 по матрице', SetScheme.matrix5x5),
  ('5×6 по матрице', SetScheme.matrix5x6),
  ('2×20', SetScheme(sets: 2, reps: '20')),
  ('1×40-50', SetScheme(sets: 1, reps: '40-50')),
  ('1×max (до отказа)', SetScheme(sets: 1, reps: 'max')),
];

String _schemeLabel(SetScheme s) =>
    '${s.sets}×${s.reps}${s.matrix ? ' (матрица)' : ''}';

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

/// Редактор программы-комбинатора: дни и упражнения, ротация дней под
/// нужное число тренировок в неделю, процентные ссылки между упражнениями.
class ProgramEditorScreen extends ConsumerStatefulWidget {
  const ProgramEditorScreen({super.key, required this.program});

  final Program program;

  @override
  ConsumerState<ProgramEditorScreen> createState() =>
      _ProgramEditorScreenState();
}

class _ProgramEditorScreenState extends ConsumerState<ProgramEditorScreen> {
  late Program _program;
  final _nameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _program = widget.program;
    _nameController.text = _program.name;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Program _rebuild({
    int? weeks,
    int? daysPerWeek,
    bool allDays = false,
    List<ProgramDay>? days,
  }) =>
      Program(
        id: _program.id,
        name: _nameController.text.trim().isEmpty
            ? _program.name
            : _nameController.text.trim(),
        weeks: weeks ?? _program.weeks,
        restDaysAfter: _program.restDaysAfter,
        description: _program.description,
        daysPerWeek: allDays ? null : (daysPerWeek ?? _program.daysPerWeek),
        days: days ?? _program.days,
      );

  // ---- операции со структурой; percentOf-ссылки remap'ятся по индексам ----

  ExerciseSlot _slotWithRef(ExerciseSlot slot, (int, int)? ref) {
    if (slot.percentOf == null) return slot;
    return ExerciseSlot(
      exercise: slot.exercise,
      scheme: slot.scheme,
      anchor: slot.anchor,
      overrides: slot.overrides,
      percentOf: ref == null
          ? null
          : PercentRef(
              dayIndex: ref.$1,
              slotIndex: ref.$2,
              fraction: slot.percentOf!.fraction),
      note: slot.note,
    );
  }

  List<ProgramDay> _remap(
          List<ProgramDay> days, (int, int)? Function(int d, int s) f) =>
      [
        for (var d = 0; d < days.length; d++)
          ProgramDay(name: days[d].name, slots: [
            for (var s = 0; s < days[d].slots.length; s++)
              _slotWithRef(days[d].slots[s], f(d, s)),
          ]),
      ];

  void _swapDays(int a, int b) {
    final days = _remap(_program.days,
        (d, s) => d == a ? (b, s) : d == b ? (a, s) : (d, s));
    final tmp = days[a];
    days[a] = days[b];
    days[b] = tmp;
    setState(() => _program = _rebuild(days: days));
  }

  void _deleteDay(int i) {
    final days = _remap(_program.days,
        (d, s) => d == i ? null : d > i ? (d - 1, s) : (d, s));
    days.removeAt(i);
    var k = _program.daysPerWeek;
    if (k != null && k > days.length) k = days.length;
    setState(() =>
        _program = _rebuild(days: days, daysPerWeek: k, allDays: days.isEmpty));
  }

  void _swapSlots(int d, int a, int b) {
    final days = _remap(
        _program.days,
        (dd, s) => dd == d && s == a
            ? (d, b)
            : dd == d && s == b
                ? (d, a)
                : (dd, s));
    final slots = [...days[d].slots];
    final tmp = slots[a];
    slots[a] = slots[b];
    slots[b] = tmp;
    days[d] = ProgramDay(name: days[d].name, slots: slots);
    setState(() => _program = _rebuild(days: days));
  }

  void _deleteSlot(int d, int i) {
    final days = _remap(
        _program.days,
        (dd, s) => dd == d && s == i
            ? null
            : dd == d && s > i
                ? (dd, s - 1)
                : (dd, s));
    final slots = [...days[d].slots]..removeAt(i);
    days[d] = ProgramDay(name: days[d].name, slots: slots);
    setState(() => _program = _rebuild(days: days));
  }

  void _addSlot(int d, ExerciseSlot slot) {
    final days = [..._program.days];
    days[d] = ProgramDay(name: days[d].name, slots: [...days[d].slots, slot]);
    setState(() => _program = _rebuild(days: days));
  }

  void _updateSlot(int d, int i, ExerciseSlot slot) {
    final days = [..._program.days];
    final slots = [...days[d].slots];
    slots[i] = slot;
    days[d] = ProgramDay(name: days[d].name, slots: slots);
    setState(() => _program = _rebuild(days: days));
  }

  // ---- диалоги ----

  Future<String?> _textDialog({
    required String title,
    required String label,
    String initial = '',
  }) async {
    final controller = TextEditingController(text: initial);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: label),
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
    final text = controller.text.trim();
    controller.dispose();
    return saved == true && text.isNotEmpty ? text : null;
  }

  List<((int, int), String)> _percentSources(int? excludeDay, int? excludeSlot) {
    final result = <((int, int), String)>[];
    for (var d = 0; d < _program.days.length; d++) {
      for (var s = 0; s < _program.days[d].slots.length; s++) {
        final slot = _program.days[d].slots[s];
        if (d == excludeDay && s == excludeSlot) continue;
        if (slot.scheme.matrix && slot.anchor != null) {
          result.add(((d, s),
              '${_program.days[d].name}: ${slot.exercise.name}'));
        }
      }
    }
    return result;
  }

  Future<ExerciseSlot?> _slotDialog({
    ExerciseSlot? initial,
    int? dayIndex,
    int? slotIndex,
  }) async {
    final exercises = Exercises.all;
    var exerciseId = initial?.exercise.id ?? exercises.first.id;
    var schemeIndex = initial == null
        ? 0
        : _schemeChoices.indexWhere((c) =>
            c.$2.sets == initial.scheme.sets &&
            c.$2.reps == initial.scheme.reps &&
            c.$2.matrix == initial.scheme.matrix);
    if (schemeIndex < 0) schemeIndex = _schemeChoices.length;
    final setsController =
        TextEditingController(text: (initial?.scheme.sets ?? 5).toString());
    final repsController =
        TextEditingController(text: initial?.scheme.reps ?? '5');
    final initialAnchor = initial?.anchor;
    final anchorController =
        TextEditingController(text: initialAnchor == null ? '' : _fmt(initialAnchor));
    final noteController = TextEditingController(text: initial?.note ?? '');
    final initialPercent = initial?.percentOf;
    var usePercent = initialPercent != null;
    (int, int)? percentSource = initialPercent == null
        ? null
        : (initialPercent.dayIndex, initialPercent.slotIndex);
    final fractionController = TextEditingController(
        text: initialPercent == null
            ? '75'
            : (initialPercent.fraction * 100).round().toString());

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final sources = _percentSources(dayIndex, slotIndex);
          if (percentSource != null &&
              !sources.any((s) => s.$1 == percentSource)) {
            percentSource = null;
          }
          final scheme = schemeIndex < _schemeChoices.length
              ? _schemeChoices[schemeIndex].$2
              : const SetScheme(sets: 5, reps: '5', matrix: true);
          return AlertDialog(
            title: Text(initial == null ? 'Новое упражнение' : 'Упражнение'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButton<String>(
                      value: exerciseId,
                      isExpanded: true,
                      items: [
                        for (final e in exercises)
                          DropdownMenuItem(value: e.id, child: Text(e.name)),
                      ],
                      onChanged: (v) =>
                          setDialogState(() => exerciseId = v ?? exerciseId),
                    ),
                    DropdownButton<int>(
                      value: schemeIndex,
                      isExpanded: true,
                      items: [
                        for (var i = 0; i < _schemeChoices.length; i++)
                          DropdownMenuItem(
                              value: i, child: Text(_schemeChoices[i].$1)),
                        DropdownMenuItem(
                            value: _schemeChoices.length,
                            child: const Text('Своя схема')),
                      ],
                      onChanged: (v) =>
                          setDialogState(() => schemeIndex = v ?? schemeIndex),
                    ),
                    if (schemeIndex == _schemeChoices.length)
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: setsController,
                              keyboardType: TextInputType.number,
                              decoration:
                                  const InputDecoration(labelText: 'Сеты'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: repsController,
                              decoration: const InputDecoration(
                                  labelText: 'Повторения'),
                            ),
                          ),
                        ],
                      ),
                    TextField(
                      controller: anchorController,
                      enabled: scheme.matrix,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Якорь: рабочий вес 5-й недели, кг',
                      ),
                    ),
                    TextField(
                      controller: noteController,
                      decoration:
                          const InputDecoration(labelText: 'Заметка'),
                    ),
                    CheckboxListTile(
                      value: usePercent,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Вес = % от другого упражнения'),
                      onChanged: (v) =>
                          setDialogState(() => usePercent = v ?? false),
                    ),
                    if (usePercent) ...[
                      DropdownButton<(int, int)>(
                        value: percentSource,
                        isExpanded: true,
                        hint: const Text('Источник веса'),
                        items: [
                          for (final src in sources)
                            DropdownMenuItem(
                                value: src.$1, child: Text(src.$2)),
                        ],
                        onChanged: (v) =>
                            setDialogState(() => percentSource = v),
                      ),
                      TextField(
                        controller: fractionController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration:
                            const InputDecoration(labelText: 'Процент, %'),
                      ),
                    ],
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
                child: const Text('Сохранить'),
              ),
            ],
          );
        },
      ),
    );
    if (saved != true) return null;

    final scheme = schemeIndex < _schemeChoices.length
        ? _schemeChoices[schemeIndex].$2
        : SetScheme(
            sets: int.tryParse(setsController.text.trim()) ?? 5,
            reps: repsController.text.trim().isEmpty
                ? '5'
                : repsController.text.trim(),
          );
    final exercise = exercises.firstWhere((e) => e.id == exerciseId);
    final anchor = scheme.matrix
        ? double.tryParse(anchorController.text.trim().replaceAll(',', '.'))
        : null;
    PercentRef? percent;
    final source = percentSource;
    if (usePercent && source != null) {
      final fraction = (double.tryParse(
                  fractionController.text.trim().replaceAll(',', '.')) ??
              75) /
          100;
      percent = PercentRef(
          dayIndex: source.$1,
          slotIndex: source.$2,
          fraction: fraction);
    }
    final note = noteController.text.trim();
    final result = ExerciseSlot(
      exercise: exercise,
      scheme: scheme,
      anchor: anchor,
      overrides: initial?.overrides ?? const {},
      percentOf: percent,
      note: note.isEmpty ? null : note,
    );
    setsController.dispose();
    repsController.dispose();
    anchorController.dispose();
    noteController.dispose();
    fractionController.dispose();
    return result;
  }

  Future<void> _save() async {
    await ref
        .read(repositoryProvider)
        .saveProgram(_rebuild(), versionLabel: 'редактор');
    ref.invalidate(programsProvider);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final days = _program.days;
    final k = _program.daysPerWeek;
    final rotation = k != null && k < days.length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Редактор программы'),
        actions: [
          IconButton(
            onPressed: _save,
            icon: const Icon(Icons.save),
            tooltip: 'Сохранить',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _nameController,
            decoration:
                const InputDecoration(labelText: 'Название программы'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('Недель: ${_program.weeks}'),
              IconButton(
                onPressed: _program.weeks > 5
                    ? () => setState(
                        () => _program = _rebuild(weeks: _program.weeks - 1))
                    : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              IconButton(
                onPressed: _program.weeks < 26
                    ? () => setState(
                        () => _program = _rebuild(weeks: _program.weeks + 1))
                    : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          DropdownButton<int?>(
            value: rotation ? k : null,
            isExpanded: true,
            items: [
              DropdownMenuItem(value: null, child: Text('Все дни (${days.length}) каждую неделю')),
              for (var i = 1; i <= days.length; i++)
                DropdownMenuItem(value: i, child: Text('$i дн./нед')),
            ],
            onChanged: (v) => setState(() =>
                _program = _rebuild(daysPerWeek: v, allDays: v == null)),
          ),
          if (rotation)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Ротация: ${[
                  for (var w = 1; w <= 3 && w <= _program.weeks; w++)
                    'неделя $w — '
                    '${effectiveDayIndices(_program, w).map((i) => days[i].name).join(' + ')}',
                ].join('; ')}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          for (var d = 0; d < days.length; d++)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(days[d].name,
                              style: Theme.of(context).textTheme.titleSmall),
                        ),
                        IconButton(
                          tooltip: 'Переименовать день',
                          onPressed: () async {
                            final name = await _textDialog(
                              title: 'День',
                              label: 'Название дня',
                              initial: days[d].name,
                            );
                            if (name == null) return;
                            final newDays = [...days];
                            newDays[d] =
                                ProgramDay(name: name, slots: days[d].slots);
                            setState(() => _program = _rebuild(days: newDays));
                          },
                          icon: const Icon(Icons.edit, size: 18),
                        ),
                        IconButton(
                          tooltip: 'День выше',
                          onPressed: d > 0 ? () => _swapDays(d - 1, d) : null,
                          icon: const Icon(Icons.arrow_upward, size: 18),
                        ),
                        IconButton(
                          tooltip: 'День ниже',
                          onPressed: d < days.length - 1
                              ? () => _swapDays(d, d + 1)
                              : null,
                          icon: const Icon(Icons.arrow_downward, size: 18),
                        ),
                        IconButton(
                          tooltip: 'Удалить день',
                          onPressed: () => _deleteDay(d),
                          icon: const Icon(Icons.delete_outline, size: 18),
                        ),
                      ],
                    ),
                    for (var s = 0; s < days[d].slots.length; s++)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(days[d].slots[s].exercise.name),
                        subtitle: Text(
                          '${_schemeLabel(days[d].slots[s].scheme)}'
                          '${days[d].slots[s].anchor != null ? ' • якорь ${_fmt(days[d].slots[s].anchor!)}' : ''}'
                          '${days[d].slots[s].percentOf != null ? ' • ${(days[d].slots[s].percentOf!.fraction * 100).round()}% от другого' : ''}',
                        ),
                        trailing: PopupMenuButton<String>(
                          onSelected: (action) async {
                            switch (action) {
                              case 'edit':
                                final slot = await _slotDialog(
                                  initial: days[d].slots[s],
                                  dayIndex: d,
                                  slotIndex: s,
                                );
                                if (slot != null) _updateSlot(d, s, slot);
                              case 'up':
                                _swapSlots(d, s - 1, s);
                              case 'down':
                                _swapSlots(d, s, s + 1);
                              case 'delete':
                                _deleteSlot(d, s);
                            }
                          },
                          itemBuilder: (ctx) => [
                            const PopupMenuItem(
                                value: 'edit', child: Text('Изменить')),
                            PopupMenuItem(
                                value: 'up',
                                enabled: s > 0,
                                child: const Text('Выше')),
                            PopupMenuItem(
                                value: 'down',
                                enabled: s < days[d].slots.length - 1,
                                child: const Text('Ниже')),
                            const PopupMenuItem(
                                value: 'delete', child: Text('Удалить')),
                          ],
                        ),
                      ),
                    TextButton.icon(
                      onPressed: () async {
                        final slot = await _slotDialog(dayIndex: d);
                        if (slot != null) _addSlot(d, slot);
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Добавить упражнение'),
                    ),
                  ],
                ),
              ),
            ),
          FilledButton.tonalIcon(
            onPressed: () async {
              final name = await _textDialog(
                title: 'Новый день',
                label: 'Название дня',
                initial: 'День ${days.length + 1}',
              );
              if (name == null) return;
              setState(() => _program = _rebuild(days: [
                    ...days,
                    ProgramDay(name: name, slots: const []),
                  ]));
            },
            icon: const Icon(Icons.add),
            label: const Text('Добавить день'),
          ),
        ],
      ),
    );
  }
}
