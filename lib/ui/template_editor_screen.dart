import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/presets.dart';
import '../core/program.dart';
import 'providers.dart';

class _TemplateSlot {
  _TemplateSlot({
    this.exerciseId = '',
    String sets = '3',
    String reps = '5',
    String weight = '',
  })  : sets = TextEditingController(text: sets),
        reps = TextEditingController(text: reps),
        weight = TextEditingController(text: weight) {
    if (exerciseId.isEmpty) exerciseId = Exercises.all.first.id;
  }

  String exerciseId;
  final TextEditingController sets;
  final TextEditingController reps;
  final TextEditingController weight;

  void dispose() {
    sets.dispose();
    reps.dispose();
    weight.dispose();
  }
}

/// Создание/редактирование шаблона разовой тренировки: упражнения,
/// сеты×повторения и вес на упражнение (как «Одна тренировка»).
class TemplateEditorScreen extends ConsumerStatefulWidget {
  const TemplateEditorScreen({super.key, this.template});

  /// Существующий шаблон для редактирования; null — новый.
  final Program? template;

  @override
  ConsumerState<TemplateEditorScreen> createState() =>
      _TemplateEditorScreenState();
}

class _TemplateEditorScreenState extends ConsumerState<TemplateEditorScreen> {
  late final TextEditingController _nameController;
  late final List<_TemplateSlot> _slots;

  @override
  void initState() {
    super.initState();
    final template = widget.template;
    _nameController =
        TextEditingController(text: template?.name ?? 'Мой шаблон');
    if (template == null || template.days.isEmpty) {
      _slots = [_TemplateSlot()];
    } else {
      _slots = [
        for (final slot in template.days.first.slots)
          _TemplateSlot(
            exerciseId: slot.exercise.id,
            sets: '${slot.scheme.sets}',
            reps: slot.scheme.reps,
            weight: slot.fixedWeight == null ? '' : '${slot.fixedWeight}',
          ),
      ];
      if (_slots.isEmpty) _slots.add(_TemplateSlot());
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    for (final s in _slots) {
      s.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final slots = <ExerciseSlot>[];
    for (final s in _slots) {
      final sets = int.tryParse(s.sets.text.trim());
      final reps = s.reps.text.trim();
      final weight =
          double.tryParse(s.weight.text.trim().replaceAll(',', '.'));
      if (sets == null || sets < 1 || reps.isEmpty) continue;
      final exercise = Exercises.all.firstWhere((e) => e.id == s.exerciseId);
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
        ? 'Мой шаблон'
        : _nameController.text.trim();
    final template = Program(
      id: widget.template?.id ??
          'template-${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      weeks: 1,
      days: [ProgramDay(name: 'Шаблон', slots: slots)],
    );
    await ref.read(repositoryProvider).saveTemplate(template);
    ref.invalidate(templatesProvider);
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Шаблон «$name» сохранён')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.template == null
            ? 'Новый шаблон'
            : 'Шаблон: ${widget.template!.name}'),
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
            'Упражнения, сеты × повторения и вес на все сеты упражнения. '
            'Пусто в весе — свой вес. Шаблон запускается как разовая '
            'тренировка.',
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
                            onChanged: (v) => setState(() =>
                                _slots[i].exerciseId =
                                    v ?? _slots[i].exerciseId),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Убрать упражнение',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () =>
                              setState(() => _slots.removeAt(i)),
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
            onPressed: () => setState(() => _slots.add(_TemplateSlot())),
            icon: const Icon(Icons.add),
            label: const Text('Добавить упражнение'),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _save,
            child: const Text('Сохранить шаблон'),
          ),
        ),
      ),
    );
  }
}
