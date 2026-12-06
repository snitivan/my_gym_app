// Диагностическая веб-сборка: открывает реальную БД (drift wasm) и показывает
// результат на экране. Запуск:
//   flutter build web --release --target=tool/web_db_check.dart -o build/webcheck
//   python -m http.server 8081 --directory build/webcheck
import 'dart:js_interop';

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import 'package:my_gym_app/data/database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String status;
  try {
    final db = AppDatabase();
    final rows = await db.select(db.programs).get();
    await db.close();
    status = 'DB OK, rows=${rows.length}';
  } catch (e) {
    status = 'DB ERROR: $e';
  }
  // Сигнал в лог HTTP-сервера: не зависит от таймингов скриншотов headless.
  web.window.fetch('/__db_status__/${Uri.encodeComponent(status)}'.toJS);
  runApp(MaterialApp(
    home: Scaffold(
      body: Center(
        child: Text(status, style: const TextStyle(fontSize: 32)),
      ),
    ),
  ));
}
