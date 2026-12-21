import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/program.dart';
import '../data/database.dart';
import '../data/repository.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final repositoryProvider = Provider<GymRepository>(
  (ref) => GymRepository(ref.watch(databaseProvider)),
);

// One-shot загрузка + ref.invalidate после изменений: drift watch()-стримы
// зависают в widget-тестах (таймеры стрима живут в зоне создания БД).
final programsProvider = FutureProvider<List<Program>>(
  (ref) => ref.watch(repositoryProvider).programs(),
);

final templatesProvider = FutureProvider<List<Program>>(
  (ref) => ref.watch(repositoryProvider).templates(),
);
