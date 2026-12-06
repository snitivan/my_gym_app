import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/program.dart';
import 'program_screen.dart';
import 'providers.dart';

/// Ввод задающих чисел (якорей) при создании программы из пресета.
class AnchorSetupScreen extends ConsumerStatefulWidget {
  const AnchorSetupScreen({super.key, required this.preset});

  final Program preset;

  @override
  ConsumerState<AnchorSetupScreen> createState() => _AnchorSetupScreenState();
}

class _AnchorSetupScreenState extends ConsumerState<AnchorSetupScreen> {
  final _nameController = TextEditingController();
  final Map<String, TextEditingController> _anchorControllers = {};

  List<Exercise> get _matrixExercises {
    final seen = <String>{};
    return [
      for (final day in widget.preset.days)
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
    for (final exercise in _matrixExercises) {
      _anchorControllers[exercise.id] = TextEditingController();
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

  Future<void> _save() async {
    final anchors = <String, double>{};
    for (final exercise in _matrixExercises) {
      final text =
          _anchorControllers[exercise.id]!.text.trim().replaceAll(',', '.');
      final value = double.tryParse(text);
      if (value != null) anchors[exercise.id] = value;
    }
    final name = _nameController.text.trim();
    final program = Program(
      id: '${widget.preset.id}-${DateTime.now().millisecondsSinceEpoch}',
      name: name.isEmpty ? widget.preset.name : name,
      weeks: widget.preset.weeks,
      restDaysAfter: widget.preset.restDaysAfter,
      description: widget.preset.description,
      days: [
        for (final day in widget.preset.days)
          ProgramDay(name: day.name, slots: [
            for (final slot in day.slots)
              ExerciseSlot(
                exercise: slot.exercise,
                scheme: slot.scheme,
                anchor: anchors[slot.exercise.id] ?? slot.anchor,
                overrides: slot.overrides,
                percentOf: slot.percentOf,
                note: slot.note,
              ),
          ]),
      ],
    );
    await ref
        .read(repositoryProvider)
        .saveProgram(program, versionLabel: 'создание');
    ref.invalidate(programsProvider);
    if (!mounted) return;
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
