import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/rest_notification.dart';
import 'calendar_screen.dart';
import 'history_screen.dart';
import 'programs_screen.dart';
import 'providers.dart';
import 'records_screen.dart';
import 'settings_screen.dart';
import 'workout_detail.dart';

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
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkMissed());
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
        children: const [
          ProgramsScreen(),
          CalendarScreen(),
          HistoryScreen(),
          RecordsScreen(),
          SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.list_alt), label: 'Программы'),
          NavigationDestination(
              icon: Icon(Icons.calendar_month), label: 'Календарь'),
          NavigationDestination(icon: Icon(Icons.history), label: 'История'),
          NavigationDestination(
              icon: Icon(Icons.emoji_events), label: 'Рекорды'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Настройки'),
        ],
      ),
    );
  }
}
