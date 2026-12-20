import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/presets.dart';
import '../core/program.dart';
import '../core/records.dart';
import '../data/database.dart';
import 'providers.dart';
import 'test_workout_screen.dart';

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

String _formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// Экран «1RM»: калькулятор максимума на 1 раз + журнал замеров на максимум.
class MaxScreen extends ConsumerStatefulWidget {
  const MaxScreen({super.key});

  @override
  ConsumerState<MaxScreen> createState() => _MaxScreenState();
}

class _MaxScreenState extends ConsumerState<MaxScreen> {
  final _weightController = TextEditingController(text: '100');
  final _repsController = TextEditingController(text: '5');
  String _exerciseId = Exercises.all.first.id;
  List<MaxTestRow> _tests = [];
  final List<TextEditingController> _dialogControllers = [];

  TextEditingController _newController([String text = '']) {
    final controller = TextEditingController(text: text);
    _dialogControllers.add(controller);
    return controller;
  }

  @override
  void initState() {
    super.initState();
    _loadTests();
  }

  @override
  void dispose() {
    _weightController.dispose();
    _repsController.dispose();
    for (final controller in _dialogControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadTests() async {
    final tests =
        await ref.read(repositoryProvider).maxTests(exerciseId: _exerciseId);
    if (!mounted) return;
    setState(() => _tests = tests);
  }

  double? get _weight =>
      double.tryParse(_weightController.text.trim().replaceAll(',', '.'));
  int? get _reps => int.tryParse(_repsController.text.trim());

  String _exerciseName(String id) {
    for (final e in Exercises.all) {
      if (e.id == id) return e.name;
    }
    return id;
  }

  Future<void> _addTest() async {
    final weightController = _newController();
    final repsController = _newController('1');
    final noteController = _newController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Замер: ${_exerciseName(_exerciseId)}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
              decoration: const InputDecoration(
                labelText: 'Повторения',
                helperText: '1 — чистый максимум',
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
            child: const Text('Записать'),
          ),
        ],
      ),
    );
    if (saved != true) return;
    final weight =
        double.tryParse(weightController.text.trim().replaceAll(',', '.'));
    final reps = int.tryParse(repsController.text.trim());
    if (weight == null || reps == null || reps < 1) return;
    await ref.read(repositoryProvider).addMaxTest(
          exerciseId: _exerciseId,
          weight: weight,
          reps: reps,
          date: DateTime.now(),
          note: noteController.text.trim(),
        );
    await _loadTests();
  }

  Future<void> _applyAnchor(double anchor) async {
    final repo = ref.read(repositoryProvider);
    final programs = await repo.programs();
    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(
            'Якорь ${_fmt(anchor)} кг для «${_exerciseName(_exerciseId)}»'),
        children: [
          for (final p in programs)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, p.id),
              child: Text(p.name),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, '__new__'),
            child: const Text('Новая программа (этап 1)'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    if (choice == '__new__') {
      final preset = StagePresets.stage1;
      final program = Program(
        id: 'anchor-${DateTime.now().millisecondsSinceEpoch}',
        name: 'Из замера: ${_exerciseName(_exerciseId)}',
        weeks: preset.weeks,
        restDaysAfter: preset.restDaysAfter,
        description: preset.description,
        days: [
          for (final day in preset.days)
            ProgramDay(name: day.name, slots: [
              for (final slot in day.slots)
                ExerciseSlot(
                  exercise: slot.exercise,
                  scheme: slot.scheme,
                  anchor:
                      slot.exercise.id == _exerciseId ? anchor : slot.anchor,
                  overrides: slot.overrides,
                  percentOf: slot.percentOf,
                  note: slot.note,
                  weekOffset: slot.weekOffset,
                  plannedSets: slot.plannedSets,
                ),
            ]),
        ],
      );
      await repo.saveProgram(program, versionLabel: 'якорь из замера');
    } else {
      final program = programs.firstWhere((p) => p.id == choice);
      final updated = Program(
        id: program.id,
        name: program.name,
        weeks: program.weeks,
        restDaysAfter: program.restDaysAfter,
        description: program.description,
        days: [
          for (final day in program.days)
            ProgramDay(name: day.name, slots: [
              for (final slot in day.slots)
                slot.exercise.id == _exerciseId && slot.scheme.matrix
                    ? ExerciseSlot(
                        exercise: slot.exercise,
                        scheme: slot.scheme,
                        anchor: anchor,
                        overrides: slot.overrides,
                        percentOf: slot.percentOf,
                        note: slot.note,
                        weekOffset: slot.weekOffset,
                        plannedSets: slot.plannedSets,
                      )
                    : slot,
            ]),
        ],
      );
      await repo.saveProgram(updated, versionLabel: 'якорь из замера');
    }
    ref.invalidate(programsProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Якорь ${_fmt(anchor)} кг применён')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final weight = _weight;
    final reps = _reps;
    final valid = weight != null && reps != null && reps >= 1 && reps < 37;
    return Scaffold(
      appBar: AppBar(title: const Text('Максимум на 1 раз')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Калькулятор 1RM',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _weightController,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration:
                              const InputDecoration(labelText: 'Вес, кг'),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _repsController,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Повторения'),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (valid) ...[
                    Text('Эпли: ${_fmt(epley1Rm(weight, reps))} кг'),
                    Text('Бжицки: ${_fmt(brzycki1Rm(weight, reps))} кг'),
                    Text('Ломбарди: ${_fmt(lombardi1Rm(weight, reps))} кг'),
                    const SizedBox(height: 8),
                    Text('Проценты от Эпли:',
                        style: Theme.of(context).textTheme.bodySmall),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final p in [100, 95, 90, 85, 80, 75, 70, 60, 50])
                          Chip(
                            label: Text(
                                '$p% = ${_fmt(epley1Rm(weight, reps) * p / 100)}'),
                          ),
                      ],
                    ),
                  ] else
                    const Text('Введите вес и повторения (1–36)'),
                ],
              ),
            ),
          ),
          if (valid) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Якорь матрицы (максимум на 5 повторений)',
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Text(
                      reps == 5
                          ? 'Замер 5RM: ${_fmt(weight)} кг — это и есть якорь '
                              '(рабочий вес 3×5 на 5-й неделе).'
                          : 'Расчётный 5RM из замера на $reps повторений: '
                              '${_fmt(anchorFromTest(weight, reps))} кг.',
                    ),
                    Text('Якорь: ${_fmt(anchorFromTest(weight, reps))} кг'),
                    const SizedBox(height: 8),
                    FilledButton.tonal(
                      onPressed: () =>
                          _applyAnchor(anchorFromTest(weight, reps)),
                      child: const Text('Применить как якорь'),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Запишите замер кнопкой «Замер» ниже, затем примените '
                      'якорь к упражнению в существующей программе или '
                      'создайте новую программу этапа 1.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => TestWorkoutScreen(date: DateTime.now()),
            )),
            icon: const Icon(Icons.fitness_center),
            label: const Text('Тренировка с замером 1RM'),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: DropdownButton<String>(
                  value: _exerciseId,
                  isExpanded: true,
                  items: [
                    for (final e in Exercises.all)
                      DropdownMenuItem(value: e.id, child: Text(e.name)),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _exerciseId = v);
                    _loadTests();
                  },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: _addTest,
                icon: const Icon(Icons.add),
                label: const Text('Замер'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_tests.isEmpty)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Замеров пока нет — запишите первый подход на максимум.'),
            ),
          for (final test in _tests)
            Card(
              child: ListTile(
                dense: true,
                title: Text(
                    '${_formatDate(test.date)} • ${_fmt(test.weight)} кг × ${test.reps}'),
                subtitle: Text(
                  '1RM (Эпли): ${_fmt(epley1Rm(test.weight, test.reps))} кг'
                  '${test.note.isEmpty ? '' : ' • ${test.note}'}',
                ),
                trailing: IconButton(
                  tooltip: 'Удалить замер',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () async {
                    await ref
                        .read(repositoryProvider)
                        .deleteMaxTest(test.id);
                    await _loadTests();
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
