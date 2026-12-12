import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/program.dart';
import '../data/calendar_fill.dart';
import 'program_editor_screen.dart';
import 'program_screen.dart';
import 'providers.dart';

const _wdNames = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

String _fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// Ввод задающих чисел (якорей) при создании программы из пресета.
/// Сразу выбирается дата старта и дни недели — цикл раскладывается в календарь.
/// Структуру (дни/упражнения) можно перенастроить в редакторе до создания —
/// например, перераспределить упражнения на 2 дня вместо 3.
class AnchorSetupScreen extends ConsumerStatefulWidget {
  const AnchorSetupScreen({super.key, required this.preset});

  final Program preset;

  @override
  ConsumerState<AnchorSetupScreen> createState() => _AnchorSetupScreenState();
}

class _AnchorSetupScreenState extends ConsumerState<AnchorSetupScreen> {
  final _nameController = TextEditingController();
  final Map<String, TextEditingController> _anchorControllers = {};
  DateTime _startDate = DateTime.now();
  int _hour = 18;
  int _minute = 0;
  late List<ProgramDay> _days;
  late List<int> _weekdays;
  late List<int> _dayHours;
  late List<int> _dayMinutes;

  List<Exercise> get _matrixExercises {
    final seen = <String>{};
    return [
      for (final day in _days)
        for (final slot in day.slots)
          if (slot.scheme.matrix &&
              slot.percentOf == null &&
              seen.add(slot.exercise.id))
            slot.exercise,
    ];
  }

  @override
  void initState() {
    super.initState();
    _nameController.text = widget.preset.name;
    _days = widget.preset.days;
    _weekdays = [
      for (var i = 0; i < _days.length; i++)
        _days[i].weekday ??
            weekdayFromName(_days[i].name) ??
            ((DateTime.now().weekday + i - 1) % 7 + 1),
    ];
    _dayHours = [for (final day in _days) day.hour ?? 18];
    _dayMinutes = [for (final day in _days) day.minute ?? 0];
    _ensureAnchorControllers();
  }

  void _ensureAnchorControllers() {
    for (final exercise in _matrixExercises) {
      _anchorControllers.putIfAbsent(
          exercise.id, () => TextEditingController());
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    for (final controller in _anchorControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Map<String, double> _currentAnchors() {
    final anchors = <String, double>{};
    for (final exercise in _matrixExercises) {
      final text =
          _anchorControllers[exercise.id]!.text.trim().replaceAll(',', '.');
      final value = double.tryParse(text);
      if (value != null) anchors[exercise.id] = value;
    }
    return anchors;
  }

  Program _buildProgram() {
    final anchors = _currentAnchors();
    final name = _nameController.text.trim();
    return Program(
      id: '${widget.preset.id}-${DateTime.now().millisecondsSinceEpoch}',
      name: name.isEmpty ? widget.preset.name : name,
      weeks: widget.preset.weeks,
      restDaysAfter: widget.preset.restDaysAfter,
      description: widget.preset.description,
      days: [
        for (var i = 0; i < _days.length; i++)
          ProgramDay(
            name: _days[i].name,
            weekday: i < _weekdays.length ? _weekdays[i] : null,
            hour: i < _dayHours.length ? _dayHours[i] : null,
            minute: i < _dayMinutes.length ? _dayMinutes[i] : null,
            slots: [
              for (final slot in _days[i].slots)
                ExerciseSlot(
                  exercise: slot.exercise,
                  scheme: slot.scheme,
                  anchor: anchors[slot.exercise.id] ?? slot.anchor,
                  overrides: slot.overrides,
                  percentOf: slot.percentOf,
                  note: slot.note,
                  weekOffset: slot.weekOffset,
                ),
            ],
          ),
      ],
    );
  }

  /// Редактор структуры до создания: перенос упражнений между днями,
  /// удаление лишнего дня. Результат возвращается без записи в БД —
  /// календарь заполнится только после «Создать программу».
  Future<void> _editStructure() async {
    final edited = await Navigator.of(context).push<Program>(MaterialPageRoute(
      builder: (_) => ProgramEditorScreen(
        program: _buildProgram(),
        returnResult: true,
      ),
    ));
    if (edited == null || !mounted) return;
    setState(() {
      _days = edited.days;
      while (_weekdays.length < _days.length) {
        final i = _weekdays.length;
        _weekdays.add(_days[i].weekday ??
            weekdayFromName(_days[i].name) ??
            ((DateTime.now().weekday + i - 1) % 7 + 1));
        _dayHours.add(_days[i].hour ?? 18);
        _dayMinutes.add(_days[i].minute ?? 0);
      }
      if (_weekdays.length > _days.length) {
        _weekdays.removeRange(_days.length, _weekdays.length);
        _dayHours.removeRange(_days.length, _dayHours.length);
        _dayMinutes.removeRange(_days.length, _dayMinutes.length);
      }
      _ensureAnchorControllers();
    });
  }

  Future<void> _save() async {
    final program = _buildProgram();
    final repo = ref.read(repositoryProvider);
    await repo.saveProgram(program, versionLabel: 'создание');
    final count =
        await fillCalendar(repo, program, _startDate, _hour, _minute);
    ref.invalidate(programsProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('В календарь добавлено тренировок: $count')),
    );
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => ProgramScreen(program: program),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Новая программа')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Название программы'),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Дата старта: ${_fmtDate(_startDate)}'),
            trailing: const Icon(Icons.event),
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _startDate,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (picked != null) setState(() => _startDate = picked);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
                'Время тренировок: ${_hour.toString().padLeft(2, '0')}:'
                '${_minute.toString().padLeft(2, '0')}'),
            trailing: const Icon(Icons.access_time),
            onTap: () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(hour: _hour, minute: _minute),
              );
              if (picked != null) {
                setState(() {
                  _hour = picked.hour;
                  _minute = picked.minute;
                });
              }
            },
          ),
          for (var i = 0; i < _days.length; i++)
            Row(
              children: [
                Expanded(child: Text(_days[i].name)),
                DropdownButton<int>(
                  value: _weekdays[i],
                  items: [
                    for (var wd = 1; wd <= 7; wd++)
                      DropdownMenuItem(value: wd, child: Text(_wdNames[wd - 1])),
                  ],
                  onChanged: (v) =>
                      setState(() => _weekdays[i] = v ?? _weekdays[i]),
                ),
                TextButton(
                  onPressed: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                          hour: _dayHours[i], minute: _dayMinutes[i]),
                    );
                    if (picked != null) {
                      setState(() {
                        _dayHours[i] = picked.hour;
                        _dayMinutes[i] = picked.minute;
                      });
                    }
                  },
                  child: Text(
                      '${_dayHours[i].toString().padLeft(2, '0')}:'
                      '${_dayMinutes[i].toString().padLeft(2, '0')}'),
                ),
              ],
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _editStructure,
            icon: const Icon(Icons.edit_calendar),
            label: const Text('Настроить дни и упражнения'),
          ),
          Text(
            'Можно перераспределить упражнения по дням (например, на 2 дня '
            'вместо 3) и удалить лишние дни до создания программы. '
            'Все тренировки цикла сразу добавятся в календарь по датам '
            'с напоминаниями; выполнение отмечается по дням.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Text(
            'Задающие числа: рабочий вес 3×5 на 5-й неделе. '
            'Остальные веса рассчитаются по матрице. Можно оставить пустыми '
            'и заполнить позже.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          for (final exercise in _matrixExercises)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: TextField(
                controller: _anchorControllers[exercise.id],
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: exercise.name,
                  suffixText: 'кг',
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _save,
            child: const Text('Создать программу'),
          ),
        ),
      ),
    );
  }
}
