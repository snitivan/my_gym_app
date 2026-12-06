import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/presets.dart';
import '../core/program.dart';
import 'anchor_setup_screen.dart';
import 'program_editor_screen.dart';
import 'program_screen.dart';
import 'providers.dart';

class ProgramsScreen extends ConsumerWidget {
  const ProgramsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final programs = ref.watch(programsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Программы')),
      floatingActionButton: FloatingActionButton.extended(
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
        icon: const Icon(Icons.add),
        label: const Text('Пустая программа'),
      ),
      body: programs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Ошибка: $e')),
        data: (list) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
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
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => ProgramScreen(program: program),
                    )),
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
                  trailing: const Icon(Icons.add),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => AnchorSetupScreen(preset: preset),
                  )),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
