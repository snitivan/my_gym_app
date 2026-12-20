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
  const ProgramEditorScreen({
    super.key,
    required this.program,
    this.returnResult = false,
  });

  final Program program;

  /// Не сохранять в БД, а вернуть изменённую программу через Navigator.pop
  /// (используется на этапе создания программы из пресета).
  final bool returnResult;

  @override
  ConsumerState<ProgramEditorScreen> createState() =>
      _ProgramEditorScreenState();
}

class _ProgramEditorScreenState extends ConsumerState<ProgramEditorScreen> {
  late Program _program;
  final _nameController = TextEditingController();
  final _scrollController = ScrollController();
  final _listKey = GlobalKey();
  // Контроллеры диалогов живут до dispose экрана: диалог ещё анимируется
  // закрытием, когда код уже продолжает выполнение.
  final List<TextEditingController> _dialogControllers = [];

  TextEditingController _newController([String text = '']) {
    final controller = TextEditingController(text: text);
    _dialogControllers.add(controller);
    return controller;
  }

  @override
  void initState() {
    super.initState();
    _program = widget.program;
    _nameController.text = _program.name;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _scrollController.dispose();
    for (final controller in _dialogControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Автопрокрутка списка у краёв viewport, пока идёт перетаскивание:
  /// иначе дни за пределами экрана недоступны как цель броска.
  void _autoScroll(Offset globalPosition) {
    final box = _listKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !_scrollController.hasClients) return;
    final local = box.globalToLocal(globalPosition);
    const zone = 60.0;
    var delta = 0.0;
    if (local.dy < zone) {
      delta = -24;
    } else if (local.dy > box.size.height - zone) {
      delta = 24;
    }
    if (delta == 0) return;
    final pos = _scrollController.position;
    _scrollController.jumpTo(
        (pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent));
  }

  Program _rebuild({
    int? weeks,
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
      weekOffset: slot.weekOffset,
      fixedWeight: slot.fixedWeight,
      plannedSets: slot.plannedSets,
    );
  }

  /// Копия дня с сохранением дней недели/времени для календаря.
  ProgramDay _dayCopy(ProgramDay day,
          {String? name, List<ExerciseSlot>? slots}) =>
      ProgramDay(
        name: name ?? day.name,
        weekday: day.weekday,
        hour: day.hour,
        minute: day.minute,
        slots: slots ?? day.slots,
      );

  /// Перестройка структуры: f переводит КООРДИНАТЫ ЦЕЛИ percentOf-ссылки
  /// (старые → новые), null — цель удалена, ссылка снимается.
  List<ProgramDay> _remap(
          List<ProgramDay> days, (int, int)? Function(int d, int s) f) =>
      [
        for (var d = 0; d < days.length; d++)
          _dayCopy(days[d], slots: [
            for (var s = 0; s < days[d].slots.length; s++)
              _slotWithRef(
                days[d].slots[s],
                days[d].slots[s].percentOf == null
                    ? null
                    : f(days[d].slots[s].percentOf!.dayIndex,
                        days[d].slots[s].percentOf!.slotIndex),
              ),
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
    setState(() => _program = _rebuild(days: days));
  }

  /// Перенос упражнения между днями (или внутри дня) с remap percentOf.
  void _moveSlot(int fd, int fs, int td, int ts) {
    if (fd == td && (fs == ts || fs == ts - 1)) return;
    final days = _program.days;
    final slot = days[fd].slots[fs];
    var insert = ts;
    if (fd == td && fs < ts) insert--;
    final newDays = [
      for (var d = 0; d < days.length; d++)
        _dayCopy(days[d], slots: [...days[d].slots]),
    ];
    newDays[fd].slots.removeAt(fs);
    newDays[td].slots.insert(insert, slot);

    (int, int) mapOld(int d, int s) {
      if (d == fd && s == fs) return (td, insert);
      var ns = s;
      if (d == fd && s > fs) ns--;
      if (d == td && ns >= insert) ns++;
      return (d, ns);
    }

    final byNewCoord = <(int, int), ExerciseSlot>{};
    for (var d = 0; d < days.length; d++) {
      for (var s = 0; s < days[d].slots.length; s++) {
        final old = days[d].slots[s];
        final ref = old.percentOf;
        byNewCoord[mapOld(d, s)] = ref == null
            ? old
            : _slotWithRef(old, mapOld(ref.dayIndex, ref.slotIndex));
      }
    }
    setState(() => _program = _rebuild(days: [
          for (var d = 0; d < newDays.length; d++)
            _dayCopy(newDays[d], slots: [
              for (var s = 0; s < newDays[d].slots.length; s++)
                byNewCoord[(d, s)]!,
            ]),
        ]));
  }

  Future<int?> _pickDay(int exclude) => showDialog<int>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Перенести в день'),
          children: [
            for (var d = 0; d < _program.days.length; d++)
              if (d != exclude)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, d),
                  child: Text(_program.days[d].name),
                ),
          ],
        ),
      );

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
    days[d] = _dayCopy(days[d], slots: slots);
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
    days[d] = _dayCopy(days[d], slots: slots);
    setState(() => _program = _rebuild(days: days));
  }

  void _addSlot(int d, ExerciseSlot slot) {
    final days = [..._program.days];
    days[d] = _dayCopy(days[d], slots: [...days[d].slots, slot]);
    setState(() => _program = _rebuild(days: days));
  }

  void _updateSlot(int d, int i, ExerciseSlot slot) {
    final days = [..._program.days];
    final slots = [...days[d].slots];
    slots[i] = slot;
    days[d] = _dayCopy(days[d], slots: slots);
    setState(() => _program = _rebuild(days: days));
  }

  // ---- диалоги ----

  Future<String?> _textDialog({
    required String title,
    required String label,
    String initial = '',
  }) async {
    final controller = _newController(initial);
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
        _newController((initial?.scheme.sets ?? 5).toString());
    final repsController = _newController(initial?.scheme.reps ?? '5');
    final initialAnchor = initial?.anchor;
    final anchorController =
        _newController(initialAnchor == null ? '' : _fmt(initialAnchor));
    final noteController = _newController(initial?.note ?? '');
    final offsetController =
        _newController((initial?.weekOffset ?? 0).toString());
    final initialPercent = initial?.percentOf;
    var usePercent = initialPercent != null;
    (int, int)? percentSource = initialPercent == null
        ? null
        : (initialPercent.dayIndex, initialPercent.slotIndex);
    final fractionController = _newController(initialPercent == null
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
                    TextField(
                      controller: offsetController,
                      keyboardType:
                          const TextInputType.numberWithOptions(signed: true),
                      decoration: const InputDecoration(
                        labelText: 'Сдвиг недели упражнения',
                        helperText: '0 — неделя программы; +2 — на 2 недели вперёд',
                      ),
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
      weekOffset:
          int.tryParse(offsetController.text.trim()) ?? initial?.weekOffset ?? 0,
    );
    return result;
  }

  Future<void> _save() async {
    if (widget.returnResult) {
      Navigator.of(context).pop(_rebuild());
      return;
    }
    await ref
        .read(repositoryProvider)
        .saveProgram(_rebuild(), versionLabel: 'редактор');
    ref.invalidate(programsProvider);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Widget _slotTile(int d, int s) {
    final slot = _program.days[d].slots[s];
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      onTap: () async {
        final updated = await _slotDialog(
          initial: slot,
          dayIndex: d,
          slotIndex: s,
        );
        if (updated != null) _updateSlot(d, s, updated);
      },
      title: Text(slot.exercise.name),
      subtitle: Text(
        '${_schemeLabel(slot.scheme)}'
        '${slot.anchor != null ? ' • якорь ${_fmt(slot.anchor!)}' : ''}'
        '${slot.percentOf != null ? ' • ${(slot.percentOf!.fraction * 100).round()}% от другого' : ''}',
      ),
      trailing: PopupMenuButton<String>(
        onSelected: (action) async {
          switch (action) {
            case 'edit':
              final updated = await _slotDialog(
                initial: slot,
                dayIndex: d,
                slotIndex: s,
              );
              if (updated != null) _updateSlot(d, s, updated);
            case 'up':
              _swapSlots(d, s - 1, s);
            case 'down':
              _swapSlots(d, s, s + 1);
            case 'move':
              final target = await _pickDay(d);
              if (target != null) {
                _moveSlot(d, s, target, _program.days[target].slots.length);
              }
            case 'delete':
              _deleteSlot(d, s);
          }
        },
        itemBuilder: (ctx) => [
          const PopupMenuItem(value: 'edit', child: Text('Изменить')),
          PopupMenuItem(
              value: 'up', enabled: s > 0, child: const Text('Выше')),
          PopupMenuItem(
              value: 'down',
              enabled: s < _program.days[d].slots.length - 1,
              child: const Text('Ниже')),
          PopupMenuItem(
              value: 'move',
              enabled: _program.days.length > 1,
              child: const Text('Перенести в день…')),
          const PopupMenuItem(value: 'delete', child: Text('Удалить')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final days = _program.days;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Редактор программы'),
        actions: [
          IconButton(
            onPressed: _save,
            icon: Icon(widget.returnResult ? Icons.check : Icons.save),
            tooltip: widget.returnResult ? 'Готово' : 'Сохранить',
          ),
        ],
      ),
      body: ListView(
        key: _listKey,
        controller: _scrollController,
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
          Text(
            'Тап по упражнению — изменить. Зажмите и перетащите в другой '
            'день (список прокручивается сам у краёв). Либо меню «…» → '
            '«Перенести в день…».',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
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
                            newDays[d] = _dayCopy(days[d], name: name);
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
                      DragTarget<(int, int)>(
                        onWillAcceptWithDetails: (details) =>
                            details.data != (d, s),
                        onAcceptWithDetails: (details) => _moveSlot(
                            details.data.$1, details.data.$2, d, s),
                        builder: (ctx, candidate, rejected) =>
                            LongPressDraggable<(int, int)>(
                          data: (d, s),
                          onDragUpdate: (details) =>
                              _autoScroll(details.globalPosition),
                          feedback: Material(
                            elevation: 4,
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(days[d].slots[s].exercise.name),
                            ),
                          ),
                          childWhenDragging: Opacity(
                              opacity: 0.4, child: _slotTile(d, s)),
                          child: _slotTile(d, s),
                        ),
                      ),
                    DragTarget<(int, int)>(
                      onWillAcceptWithDetails: (details) => true,
                      onAcceptWithDetails: (details) => _moveSlot(
                          details.data.$1,
                          details.data.$2,
                          d,
                          days[d].slots.length),
                      builder: (ctx, candidate, rejected) => TextButton.icon(
                        onPressed: () async {
                          final slot = await _slotDialog(dayIndex: d);
                          if (slot != null) _addSlot(d, slot);
                        },
                        icon: const Icon(Icons.add, size: 18),
                        label: Text(candidate.isNotEmpty
                            ? 'Отпустите — добавить в конец дня'
                            : 'Добавить упражнение'),
                      ),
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
