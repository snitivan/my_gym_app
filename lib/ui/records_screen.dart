import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/presets.dart';
import '../core/records.dart';
import 'max_screen.dart';
import 'progress_chart.dart';
import 'providers.dart';

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

String _fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

class RecordsScreen extends ConsumerStatefulWidget {
  const RecordsScreen({super.key});

  @override
  ConsumerState<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends ConsumerState<RecordsScreen> {
  List<String> _exerciseIds = [];
  String? _exerciseId;
  List<SetLog> _logs = [];
  Map<String, List<SetLog>> _all = {};
  Map<String, String> _sources = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final repo = ref.read(repositoryProvider);
    final ids = await repo.loggedExerciseIds();
    final all = <String, List<SetLog>>{};
    for (final id in ids) {
      all[id] = await repo.setsForExercise(id);
    }
    final programs = await repo.programs(includeArchived: true);
    if (!mounted) return;
    setState(() {
      _exerciseIds = ids;
      _all = all;
      _sources = {for (final p in programs) p.id: p.name};
      _exerciseId = ids.isEmpty ? null : ids.first;
    });
    if (_exerciseId != null) await _load(_exerciseId!);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _load(String exerciseId) async {
    final logs =
        await ref.read(repositoryProvider).setsForExercise(exerciseId);
    if (!mounted) return;
    setState(() {
      _exerciseId = exerciseId;
      _logs = logs;
    });
  }

  String _exerciseName(String id) {
    for (final e in Exercises.all) {
      if (e.id == id) return e.name;
    }
    return id;
  }

  /// Максимальный вес сета за каждую тренировку (по дате).
  List<(DateTime, double)> _chartPoints() {
    final byDay = <DateTime, double>{};
    for (final log in _logs) {
      final day = DateTime(log.date.year, log.date.month, log.date.day);
      final current = byDay[day];
      if (current == null || log.weight > current) byDay[day] = log.weight;
    }
    final days = byDay.keys.toList()..sort();
    return [for (final day in days) (day, byDay[day]!)];
  }

  Widget _statCard(String label, String value) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Text(label,
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text(value, style: Theme.of(context).textTheme.titleMedium),
              ],
            ),
          ),
        ),
      );

  Widget _prCard(String id) {
    final logs = _all[id] ?? const <SetLog>[];
    final heaviest = heaviestSet(logs);
    final best = bestEstimated1Rm(logs);
    String source(SetLog? log) => log?.programId == null
        ? ''
        : '\nИсточник: ${_sources[log!.programId] ?? log.programId}';
    return Card(
      child: ListTile(
        dense: true,
        title: Text(_exerciseName(id)),
        subtitle: Text(
          'Макс вес: ${heaviest == null ? '—' : '${_fmt(heaviest.weight)} кг × ${heaviest.reps} • ${_fmtDate(heaviest.date)}'}'
          '${source(heaviest)}\n'
          'Лучший 1RM: ${best == null ? '—' : '${_fmt(epley1Rm(best.weight, best.reps))} кг • ${_fmtDate(best.date)}'}'
          '${source(best)}',
        ),
        onTap: () => _load(id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final heaviest = heaviestSet(_logs);
    final best1Rm = bestEstimated1Rm(_logs);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Личные рекорды'),
        actions: [
          IconButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const MaxScreen(),
            )),
            icon: const Icon(Icons.calculate),
            tooltip: 'Калькулятор и замеры',
          ),
          IconButton(
            onPressed: _init,
            icon: const Icon(Icons.refresh),
            tooltip: 'Обновить',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _exerciseIds.isEmpty
              ? const Center(
                  child: Text('Нет записей — завершите хотя бы одну тренировку'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text('Личные рекорды по упражнениям',
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    for (final id in _exerciseIds) _prCard(id),
                    const SizedBox(height: 16),
                    DropdownButton<String>(
                      value: _exerciseId,
                      isExpanded: true,
                      items: [
                        for (final id in _exerciseIds)
                          DropdownMenuItem(
                              value: id, child: Text(_exerciseName(id))),
                      ],
                      onChanged: (v) {
                        if (v != null) _load(v);
                      },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _statCard('Макс вес',
                            heaviest == null ? '—' : '${_fmt(heaviest.weight)} кг'),
                        _statCard('Лучший 1RM',
                            best1Rm == null ? '—' : _fmt(epley1Rm(best1Rm.weight, best1Rm.reps))),
                        _statCard('Последний вес',
                            _logs.isEmpty ? '—' : '${_fmt(_logs.last.weight)} кг'),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('Максимальный вес сета по тренировкам',
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    ProgressChart(points: _chartPoints()),
                    const SizedBox(height: 16),
                    Text('Последние сеты',
                        style: Theme.of(context).textTheme.titleSmall),
                    for (final log in _logs.reversed.take(10))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                            '${log.date.day.toString().padLeft(2, '0')}.${log.date.month.toString().padLeft(2, '0')}.${log.date.year}'),
                        trailing: Text(
                            '${_fmt(log.weight)} кг × ${log.reps}'),
                      ),
                  ],
                ),
    );
  }
}
