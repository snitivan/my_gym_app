import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/backup.dart';
import '../data/fetch_text.dart';
import '../data/file_pick.dart';
import '../data/file_save.dart';
import 'providers.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  // Контроллеры диалогов живут до dispose экрана: диалог ещё анимируется
  // закрытием, когда код уже продолжает выполнение.
  final List<TextEditingController> _dialogControllers = [];

  TextEditingController _newController([String text = '']) {
    final controller = TextEditingController(text: text);
    _dialogControllers.add(controller);
    return controller;
  }

  @override
  void dispose() {
    for (final controller in _dialogControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _export() async {
    final json =
        await exportBackupJson(ref.read(databaseProvider));
    final now = DateTime.now();
    final name =
        'my_gym_backup_${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.json';
    final path = await saveBytes(utf8.encode(json), name);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Бэкап сохранён: $path')),
    );
  }

  Future<String?> _pasteDialog() async {
    final controller = _newController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Вставьте JSON бэкапа'),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: controller,
            maxLines: 10,
            decoration: const InputDecoration(
              hintText: '{"version": 1, ...}',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Далее'),
          ),
        ],
      ),
    );
    final text = controller.text.trim();
    return saved == true && text.isNotEmpty ? text : null;
  }

  Future<bool> _confirmReplace() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Заменить все данные?'),
        content: const Text(
            'Текущие программы, версии и журналы будут полностью заменены '
            'содержимым бэкапа.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Заменить'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _import(String json) async {
    if (!await _confirmReplace()) return;
    try {
      await importBackupJson(ref.read(databaseProvider), json);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось восстановить: $e')),
      );
      return;
    }
    ref.invalidate(programsProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Данные восстановлены из бэкапа')),
    );
  }

  Future<void> _restoreFromFile() async {
    final text = kIsWeb ? await pickJsonFile() : await _pasteDialog();
    if (text == null) return;
    await _import(text);
  }

  Future<void> _restoreFromUrl() async {
    final controller = _newController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ссылка на JSON-бэкап'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'URL',
            hintText: 'http://192.168.3.50:8080/backup_2026_extra.json',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Восстановить'),
          ),
        ],
      ),
    );
    final url = controller.text.trim();
    if (saved != true || url.isEmpty) return;
    String text;
    try {
      text = await fetchText(url);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось скачать бэкап: $e')),
      );
      return;
    }
    await _import(text);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.download),
              title: const Text('Резервная копия (JSON)'),
              subtitle: const Text(
                  'Программы, версии, журналы тренировок и настройки'),
              onTap: _export,
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.upload_file),
              title: Text(kIsWeb
                  ? 'Восстановить из файла'
                  : 'Восстановить из JSON-текста'),
              subtitle: Text(kIsWeb
                  ? 'Выбрать файл бэкапа .json'
                  : 'Вставьте содержимое файла бэкапа'),
              onTap: _restoreFromFile,
            ),
          ),
          if (!kIsWeb)
            Card(
              child: ListTile(
                leading: const Icon(Icons.link),
                title: const Text('Восстановить из ссылки (LAN)'),
                subtitle: const Text(
                    'Бэкап, раздаваемый компьютером в локальной сети'),
                onTap: _restoreFromUrl,
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Восстановление полностью заменяет текущие данные. '
            'После восстановления обновите вкладки «История» и «Рекорды» '
            'кнопкой обновления.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
