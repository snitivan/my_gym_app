import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/presets.dart';
import '../core/program.dart';
import '../data/rest_notification.dart';
import 'anchor_setup_screen.dart';
import 'archive_screen.dart';
import 'five_rm_screen.dart';
import 'program_editor_screen.dart';
import 'program_screen.dart';
import 'providers.dart';
import 'template_editor_screen.dart';
import 'test_workout_screen.dart';
import 'unique_workout_screen.dart';
import 'workout_screen.dart';

class ProgramsScreen extends ConsumerWidget {
  const ProgramsScreen({super.key});

  Future<void> _confirmDelete(
      BuildContext context, WidgetRef ref, Program program) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить «${program.name}»?'),
        content: const Text(
            'Программа, её версии и планы в календаре (с напоминаниями) '
            'будут удалены. Журнал тренировок останется.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final removedPlanIds =
        await ref.read(repositoryProvider).deleteProgram(program.id);
    for (final planId in removedPlanIds) {
      await cancelPlanNotification(planId);
    }
    ref.invalidate(programsProvider);
  }

  /// Запуск шаблона как разовой тренировки: копия структуры уходит в архив,
  /// чтобы не мешать активным программам, и открывается экран тренировки.
  Future<void> _startTemplate(
      BuildContext context, WidgetRef ref, Program template) async {
    final program = Program(
      id: 'unique-template-${DateTime.now().millisecondsSinceEpoch}',
      name: template.name,
      weeks: 1,
      days: template.days,
    );
    final repo = ref.read(repositoryProvider);
    await repo.saveProgram(program, versionLabel: 'из шаблона');
    await repo.archiveProgram(program.id);
    ref.invalidate(programsProvider);
    if (!context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WorkoutScreen(
        program: program,
        initialWeek: 1,
        date: DateTime.now(),
      ),
    ));
  }

  Future<void> _confirmDeleteTemplate(
      BuildContext context, WidgetRef ref, Program template) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить шаблон «${template.name}»?'),
        content: const Text('Шаблон будет удалён. Завершённые тренировки '
            'из него останутся в истории.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(repositoryProvider).deleteTemplate(template.id);
    ref.invalidate(templatesProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final programs = ref.watch(programsProvider);
    final templates = ref.watch(templatesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Программы'),
        actions: [
          IconButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const ArchiveScreen(),
            )),
            icon: const Icon(Icons.archive_outlined),
            tooltip: 'Архив программ',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ProgramEditorScreen(
            program: Program(
              id: 'custom-${DateTime.now().millisecondsSinceEpoch}',
              name: 'Моя программа',
              weeks: 13,
              days: const [
                ProgramDay(name: 'День 1', slots: []),
                ProgramDay(name: 'День 2', slots: []),
              ],
            ),
          ),
        )),
        tooltip: 'Пустая программа',
        child: const Icon(Icons.add),
      ),
      body: programs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Ошибка: $e')),
        data: (list) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.fitness_center),
                title: const Text('Одна тренировка'),
                subtitle: const Text(
                    'Разовая тренировка со своими упражнениями и весами, '
                    'без программы'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) =>
                      UniqueWorkoutScreen(date: DateTime.now()),
                )),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.speed),
                title: const Text('Тренировка с замером 1RM'),
                subtitle: const Text(
                    'Разминочная пирамида и попытки максимума с '
                    'рекомендациями; результат — в журнал замеров'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => TestWorkoutScreen(date: DateTime.now()),
                )),
              ),
            ),
            if (list.isEmpty)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: const Text('Замер 5RM для старта цикла'),
                  subtitle: const Text(
                      'Нет истории: сессия из упражнений этапа (дни 1 и 2 '
                      'можно комбинировать), поиск рабочего веса 3×5 с нуля'),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => FiveRmScreen(date: DateTime.now()),
                  )),
                ),
              ),
            const SizedBox(height: 16),
            Text('Шаблоны тренировок',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const Icon(Icons.note_add_outlined),
                title: const Text('Создать шаблон'),
                subtitle: const Text(
                    'Своя разовая тренировка: упражнения, сеты и веса; '
                    'запускается сколько угодно раз'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const TemplateEditorScreen(),
                )),
              ),
            ),
            templates.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(8),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Padding(
                padding: const EdgeInsets.all(8),
                child: Text('Ошибка: $e'),
              ),
              data: (list) => Column(
                children: [
                  for (final template in list)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.copy_all_outlined),
                        title: Text(template.name),
                        subtitle: Text(
                            '${template.days.isEmpty ? 0 : template.days.first.slots.length} '
                            'упр. • тап: начать тренировку'),
                        onTap: () => _startTemplate(context, ref, template),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Редактировать шаблон',
                              icon: const Icon(Icons.edit),
                              onPressed: () =>
                                  Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) =>
                                    TemplateEditorScreen(template: template),
                              )),
                            ),
                            IconButton(
                              tooltip: 'Удалить шаблон',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () =>
                                  _confirmDeleteTemplate(context, ref, template),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (list.isNotEmpty) ...[
              Text('Мои программы',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final program in list)
                Card(
                  child: ListTile(
                    title: Text(program.name),
                    subtitle: Text(
                        '${program.weeks} нед. • ${program.days.length} дн./нед'),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => ProgramScreen(program: program),
                    )),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Редактор / комбинатор',
                          icon: const Icon(Icons.edit),
                          onPressed: () =>
                              Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) =>
                                ProgramEditorScreen(program: program),
                          )),
                        ),
                        IconButton(
                          tooltip: 'Удалить программу',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () =>
                              _confirmDelete(context, ref, program),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 24),
            ],
            Text('Создать из пресета',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final preset in StagePresets.all)
              Card(
                child: ListTile(
                  title: Text(preset.name),
                  subtitle: Text(preset.description),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => AnchorSetupScreen(preset: preset),
                  )),
                  trailing: IconButton(
                    tooltip: 'Редактировать пресет под себя',
                    icon: const Icon(Icons.edit),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ProgramEditorScreen(
                          program: Program(
                            id:
                                'custom-${DateTime.now().millisecondsSinceEpoch}',
                            name: preset.name,
                            weeks: preset.weeks,
                            restDaysAfter: preset.restDaysAfter,
                            description: preset.description,
                            days: preset.days,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
