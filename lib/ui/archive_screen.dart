import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/program.dart';
import '../data/repository.dart';
import 'program_screen.dart';
import 'providers.dart';

String _fmtDate(DateTime? d) => d == null
    ? '—'
    : '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// Архив завершённых и вручную отправленных в архив программ:
/// даты цикла, новый цикл, возврат.
class ArchiveScreen extends ConsumerStatefulWidget {
  const ArchiveScreen({super.key});

  @override
  ConsumerState<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends ConsumerState<ArchiveScreen> {
  List<(Program, ProgramMeta)> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await ref.read(repositoryProvider).archivedPrograms();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _newCycle(Program program) async {
    final repo = ref.read(repositoryProvider);
    final copy = Program(
      id: 'cycle-${DateTime.now().millisecondsSinceEpoch}',
      name: '${program.name} (новый цикл)',
      weeks: program.weeks,
      restDaysAfter: program.restDaysAfter,
      description: program.description,
      days: program.days,
    );
    await repo.saveProgram(copy, versionLabel: 'новый цикл из архива');
    await repo.setSetting('currentWeek:${copy.id}', '1');
    ref.invalidate(programsProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Создан новый цикл: ${copy.name}')),
    );
    Navigator.of(context).pop();
  }

  Future<void> _unarchive(Program program) async {
    await ref.read(repositoryProvider).unarchiveProgram(program.id);
    ref.invalidate(programsProvider);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('«${program.name}» возвращена из архива')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Архив программ')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? const Center(
                  child: Text(
                      'Архив пуст. Завершённые циклы попадают сюда автоматически.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final (program, meta) in _items)
                      Card(
                        child: ListTile(
                          title: Text(program.name),
                          subtitle: Text(
                            'Цикл: старт ${_fmtDate(meta.startedAt)}'
                            ' • завершён ${_fmtDate(meta.completedAt)}'
                            ' • ${program.weeks} нед.',
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ProgramScreen(program: program),
                            ),
                          ),
                          trailing: PopupMenuButton<String>(
                            onSelected: (action) {
                              if (action == 'cycle') _newCycle(program);
                              if (action == 'back') _unarchive(program);
                            },
                            itemBuilder: (ctx) => [
                              const PopupMenuItem(
                                  value: 'cycle',
                                  child: Text('Новый цикл на основе')),
                              const PopupMenuItem(
                                  value: 'back',
                                  child: Text('Вернуть из архива')),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}
