import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/matrix.dart';
import '../data/repository.dart';
import '../data/rest_notification.dart';
import 'calendar_screen.dart';
import 'history_screen.dart';
import 'programs_screen.dart';
import 'providers.dart';
import 'records_screen.dart';
import 'settings_screen.dart';
import 'test_guide_screen.dart';
import 'workout_detail.dart';
import 'workout_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startup());
  }

  Future<void> _startup() async {
    final repo = ref.read(repositoryProvider);
    await initNotifications();
    await syncPlanNotifications(repo);
    await _cleanStaleRestNotification(repo);
    if (!mounted) return;
    await _ensureWeightIncrement(repo);
    if (!mounted) return;
    await _checkDraft();
    if (!mounted) return;
    await _checkMissed();
  }

  /// Первый запуск: опрос о минимальном шаге веса в зале. Выбор сохраняется
  /// и позже меняется в настройках; расчётные веса округляются под него.
  Future<void> _ensureWeightIncrement(GymRepository repo) async {
    final saved = double.tryParse(await repo.setting('weightIncrement') ?? '');
    if (saved != null) {
      defaultWeightIncrement = kWeightIncrements.contains(saved) ? saved : 1;
      return;
    }
    if (!mounted) return;
    var chosen = 1.0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Минимальный шаг веса в вашем зале'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Какой минимальный шаг веса вам доступен на штанге? '
                'Расчётные веса (матрица программ и пирамида замера 1RM) '
                'будут округляться под него. Изменить можно позже '
                'в настройках.',
              ),
              const SizedBox(height: 8),
              DropdownButton<double>(
                value: chosen,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(
                      value: 0.5,
                      child: Text('0.5 кг (по 0.25 с каждой стороны)')),
                  DropdownMenuItem(
                      value: 1,
                      child: Text('1 кг (по 0.5 с каждой стороны)')),
                  DropdownMenuItem(
                      value: 2, child: Text('2 кг (по 1 кг с каждой стороны)')),
                  DropdownMenuItem(
                      value: 2.5,
                      child: Text(
                          '2.5 кг — стандарт (по 1.25 с каждой стороны)')),
                ],
                onChanged: (v) => setDialogState(() => chosen = v ?? chosen),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await repo.setSetting('weightIncrement', '$chosen');
    defaultWeightIncrement = chosen;
  }

  /// Уведомление об отдыхе не должно переживать сброшенный черновик.
  Future<void> _cleanStaleRestNotification(GymRepository repo) async {
    final drafts = await repo.allDrafts();
    final now = DateTime.now();
    for (final draft in drafts) {
      try {
        final j = jsonDecode(draft.stateJson) as Map<String, dynamic>;
        final endsAt = j['restEndsAt'] == null
            ? null
            : DateTime.tryParse(j['restEndsAt'] as String);
        if (endsAt != null && endsAt.isAfter(now)) return;
      } catch (_) {}
    }
    await cancelRestEnd();
  }

  /// Незавершённая тренировка (приложение закрыли/свернули и убили):
  /// предлагаем продолжить из черновика.
  Future<void> _checkDraft() async {
    final repo = ref.read(repositoryProvider);
    final drafts = await repo.allDrafts();
    if (drafts.isEmpty || !mounted) return;
    final programs = await repo.programs(includeArchived: true);
    final byId = {for (final p in programs) p.id: p};
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Незавершённая тренировка'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Эти тренировки не были завершены:'),
                const SizedBox(height: 8),
                for (final draft in drafts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${byId[draft.programId]?.name ?? draft.programId}'
                            ' • неделя ${draft.week}'
                            ' • ${byId[draft.programId] != null && draft.dayIndex < byId[draft.programId]!.days.length ? byId[draft.programId]!.days[draft.dayIndex].name : 'день ${draft.dayIndex + 1}'}',
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            Navigator.pop(ctx);
                            final program = byId[draft.programId];
                            if (program == null) return;
                            (int, int)? solo;
                            try {
                              final j = jsonDecode(draft.stateJson)
                                  as Map<String, dynamic>;
                              final s = j['solo'] as List<dynamic>?;
                              if (s != null) {
                                solo = (
                                  (s[0] as num).toInt(),
                                  (s[1] as num).toInt()
                                );
                              }
                            } catch (_) {}
                            Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => WorkoutScreen(
                                program: program,
                                initialWeek: draft.week,
                                initialDayIndex: draft.dayIndex,
                                solo: solo,
                                date: draft.date,
                                resume: true,
                              ),
                            ));
                          },
                          child: const Text('Продолжить'),
                        ),
                        IconButton(
                          tooltip: 'Сбросить черновик',
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () async {
                            await repo.deleteDraft(draft.key);
                            await _cleanStaleRestNotification(repo);
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Позже'),
          ),
        ],
      ),
    );
  }

  /// При открытии приложения предлагаем перенести пропущенные планы.
  Future<void> _checkMissed() async {
    final repo = ref.read(repositoryProvider);
    final plans = await repo.allPlans();
    final workouts = await repo.workouts();
    final now = DateTime.now();
    final missed = plans.where((p) {
      if (!p.date.isBefore(now)) return false;
      return !workouts.any((w) =>
          w.programId == p.programId &&
          w.week == p.week &&
          w.dayIndex == p.dayIndex &&
          w.date.year == p.date.year &&
          w.date.month == p.date.month &&
          w.date.day == p.date.day);
    }).toList();
    if (missed.isEmpty || !mounted) return;
    final programs = await repo.programs(includeArchived: true);
    final names = {for (final pr in programs) pr.id: pr.name};
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Пропущенные тренировки'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Эти планы остались невыполненными:'),
                const SizedBox(height: 8),
                for (final p in missed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${fmtDate(p.date)} ${fmtTime(p.date)}'
                      ' • ${names[p.programId] ?? p.programId}'
                      ' • неделя ${p.week}',
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Позже'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() => _index = 1);
            },
            child: const Text('В календарь'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              for (final p in missed) {
                final when = DateTime(
                    now.year, now.month, now.day + 1, p.date.hour, p.date.minute);
                await repo.updatePlan(p.id, date: when);
                await cancelPlanNotification(p.id);
                await schedulePlanNotification(
                  p.id,
                  when,
                  'Тренировка запланирована',
                  '${names[p.programId] ?? p.programId} • неделя ${p.week}'
                  ' • день ${p.dayIndex + 1}',
                );
              }
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text('Пропущенные планы перенесены на завтра')),
              );
            },
            child: const Text('Все на завтра'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          const ProgramsScreen(),
          CalendarScreen(active: _index == 1),
          HistoryScreen(active: _index == 2),
          RecordsScreen(active: _index == 3),
          const TestGuideScreen(),
          const SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        // только иконки, без текстовых подписей (по просьбе пользователя)
        labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.list_alt), label: 'Программы'),
          NavigationDestination(
              icon: Icon(Icons.calendar_month), label: 'Календарь'),
          NavigationDestination(icon: Icon(Icons.history), label: 'История'),
          NavigationDestination(
              icon: Icon(Icons.emoji_events), label: 'Рекорды'),
          NavigationDestination(
              icon: Icon(Icons.menu_book), label: 'Инструкция'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Настройки'),
        ],
      ),
    );
  }
}
