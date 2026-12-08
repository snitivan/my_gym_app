import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/presets.dart';
import '../core/program.dart';
import 'providers.dart';
import 'workout_screen.dart';

class _CustomSlot {
  _CustomSlot()
      : exerciseId = Exercises.all.first.id,
        sets = TextEditingController(text: '3'),
        reps = TextEditingController(text: '5'),
        weight = TextEditingController(text: '60');

  String exerciseId;
  final TextEditingController sets;
  final TextEditingController reps;
  final TextEditingController weight;
}

/// Уникальная разовая тренировка: свои упражнения, сеты, повторения и веса,
/// без матрицы. Программа создаётся сразу в архиве (не мешать активным).
class UniqueWorkoutScreen extends ConsumerStatefulWidget {
  const UniqueWorkoutScreen({super.key, required this.date});

  final DateTime date;

  @override
  ConsumerState<UniqueWorkoutScreen> createState() =>
      _UniqueWorkoutScreenState();
}

class _UniqueWorkoutScreenState extends ConsumerState<UniqueWorkoutScreen> {
  final _nameController = TextEditingController(text: 'Уникальная тренировка');
  final List<_CustomSlot> _slots = [_CustomSlot()];

  @override
  void dispose() {
    _nameController.dispose();
    for (final s in _slots) {
      s.sets.dispose();
      s.reps.dispose();
      s.weight.dispose();
    }
    super.dispose();
  }

  Future<void> _create() async {
    final slots = <ExerciseSlot>[];
    for (final s in _slots) {
      final sets = int.tryParse(s.sets.text.trim());
      final reps = s.reps.text.trim();
      final weight =
          double.tryParse(s.weight.text.trim().replaceAll(',', '.'));
      if (sets == null || sets < 1 || reps.isEmpty) continue;
      final exercise =
          Exercises.all.firstWhere((e) => e.id == s.exerciseId);
      slots.add(ExerciseSlot(
        exercise: exercise,
        scheme: SetScheme(sets: sets, reps: reps),
        fixedWeight: weight,
      ));
    }
    if (slots.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Добавьте хотя бы одно упражнение')),
      );
      return;
    }
    final name = _nameController.text.trim().isEmpty
        ? 'Уникальная тренировка'
        : _nameController.text.trim();
    final program = Program(
      id: 'unique-${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      weeks: 1,
      days: [ProgramDay(name: 'Уникальная', slots: slots)],
    );
    final repo = ref.read(repositoryProvider);
    await repo.saveProgram(program, versionLabel: 'уникальная тренировка');
    await repo.archiveProgram(program.id);
    ref.invalidate(programsProvider);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => WorkoutScreen(
        program: program,
        initialWeek: 1,
        date: widget.date,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
            'Уникальная на ${widget.date.day.toString().padLeft(2, '0')}.'
            '${widget.date.month.toString().padLeft(2, '0')}.'
            '${widget.date.year}'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Название'),
          ),
          const SizedBox(height: 8),
          Text(
            'Свои упражнения и веса без матрицы: сеты × повторения и вес '
            'на все сеты упражнения. Пусто в весе — свой вес.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          for (var i = 0; i < _slots.length; i++)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButton<String>(
                            value: _slots[i].exerciseId,
                            isExpanded: true,
                            items: [
                              for (final e in Exercises.all)
                                DropdownMenuItem(
                                    value: e.id, child: Text(e.name)),
                            ],
                            onChanged: (v) => setState(
                                () => _slots[i].exerciseId = v ?? _slots[i].exerciseId),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Убрать упражнение',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => setState(() => _slots.removeAt(i)),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _slots[i].sets,
                            keyboardType: TextInputType.number,
                            decoration:
                                const InputDecoration(labelText: 'Сеты'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _slots[i].reps,
                            decoration: const InputDecoration(
                                labelText: 'Повторения'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _slots[i].weight,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration:
                                const InputDecoration(labelText: 'Вес, кг'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          TextButton.icon(
            onPressed: () => setState(() => _slots.add(_CustomSlot())),
            icon: const Icon(Icons.add),
            label: const Text('Добавить упражнение'),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _create,
            child: const Text('Создать и открыть'),
          ),
        ),
      ),
    );
  }
}
