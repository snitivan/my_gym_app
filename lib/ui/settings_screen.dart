import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/matrix.dart';
import '../data/backup.dart';
import '../data/fetch_text.dart';
import '../data/file_pick.dart';
import '../data/file_save.dart';
import '../data/rest_notification.dart';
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
  final _restWarmupController = TextEditingController();
  final _restWorkController = TextEditingController();
  String _shiftMode = 'all';
  double _weightIncrement = 1;
  bool? _notificationsEnabled;
  bool? _exactAlarms;

  @override
  void initState() {
    super.initState();
    _loadRest();
    _loadNotificationStatus();
  }

  Future<void> _loadNotificationStatus() async {
    if (kIsWeb) return;
    final enabled = await areNotificationsEnabled();
    final exact = await canScheduleExactAlarms();
    if (!mounted) return;
    setState(() {
      _notificationsEnabled = enabled;
      _exactAlarms = exact;
    });
  }

  Future<void> _loadRest() async {
    final repo = ref.read(repositoryProvider);
    _restWarmupController.text = await repo.setting('restWarmup') ?? '180';
    _restWorkController.text = await repo.setting('restWork') ?? '300';
    _shiftMode = await repo.setting('earlyShiftMode') ?? 'all';
    final inc =
        double.tryParse(await repo.setting('weightIncrement') ?? '') ?? 1;
    _weightIncrement = kWeightIncrements.contains(inc) ? inc : 1;
    if (mounted) setState(() {});
  }

  Future<void> _saveRest() async {
    final warmup = int.tryParse(_restWarmupController.text.trim());
    final work = int.tryParse(_restWorkController.text.trim());
    if (warmup == null || work == null || warmup < 0 || work < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введите целые секунды')),
      );
      return;
    }
    final repo = ref.read(repositoryProvider);
    await repo.setSetting('restWarmup', '$warmup');
    await repo.setSetting('restWork', '$work');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Таймер отдыха сохранён')),
    );
  }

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
    _restWarmupController.dispose();
    _restWorkController.dispose();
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
            'Текущие программы, шаблоны, журналы, замеры, планы и настройки '
            'будут полностью заменены содержимым бэкапа.'),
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
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Раннее выполнение тренировки',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  DropdownButton<String>(
                    value: _shiftMode,
                    isExpanded: true,
                    items: const [
                      DropdownMenuItem(
                          value: 'all',
                          child: Text('Сдвигать все планы на дельту')),
                      DropdownMenuItem(
                          value: 'weeks',
                          child: Text('Сдвигать только на целые недели')),
                      DropdownMenuItem(
                          value: 'one',
                          child: Text('Сдвигать только следующую тренировку')),
                      DropdownMenuItem(
                          value: 'none', child: Text('Не двигать остальные планы')),
                    ],
                    onChanged: (v) async {
                      if (v == null) return;
                      setState(() => _shiftMode = v);
                      await ref
                          .read(repositoryProvider)
                          .setSetting('earlyShiftMode', v);
                    },
                  ),
                  Text(
                    'Что делать с остальными планами программы, если '
                    'тренировка выполнена раньше срока.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Таймер отдыха',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _restWarmupController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Разогрев, сек'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _restWorkController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Рабочие, сек'),
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _saveRest,
                      child: const Text('Сохранить'),
                    ),
                  ),
                  Text(
                    'По умолчанию 180 сек после разогрева и 300 сек после '
                    'рабочих сетов. Таймер продолжает идти при блокировке '
                    'экрана и в свёрнутом приложении; при возврате время '
                    'синхронизируется.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Кратность весов',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  DropdownButton<double>(
                    value: _weightIncrement,
                    isExpanded: true,
                    items: const [
                      DropdownMenuItem(
                          value: 0.5,
                          child: Text('0.5 кг (по 0.25 с каждой стороны)')),
                      DropdownMenuItem(
                          value: 1,
                          child: Text('1 кг (по 0.5 с каждой стороны)')),
                      DropdownMenuItem(
                          value: 2,
                          child: Text('2 кг (по 1 кг с каждой стороны)')),
                      DropdownMenuItem(
                          value: 2.5,
                          child: Text(
                              '2.5 кг — стандарт (по 1.25 с каждой стороны)')),
                    ],
                    onChanged: (v) async {
                      if (v == null) return;
                      setState(() => _weightIncrement = v);
                      defaultWeightIncrement = v;
                      await ref
                          .read(repositoryProvider)
                          .setSetting('weightIncrement', '$v');
                      ref.invalidate(programsProvider);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text('Кратность весов сохранена')),
                      );
                    },
                  ),
                  Text(
                    'Минимальный шаг блинов в вашем зале. Расчётные веса '
                    'матрицы и пирамида замера 1RM округляются под него; '
                    'фактические веса вы записываете как есть.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          if (!kIsWeb)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Уведомления',
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Text(
                      'Уведомления системы: '
                      '${_notificationsEnabled == null ? '…' : _notificationsEnabled! ? 'разрешены' : 'ЗАПРЕЩЕНЫ'}\n'
                      'Точные будильники: '
                      '${_exactAlarms == null ? '…' : _exactAlarms! ? 'разрешены' : 'не разрешены (будильники придут с задержкой)'}',
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () async {
                            await requestNotificationPermission();
                            await _loadNotificationStatus();
                          },
                          child: const Text('Разрешить уведомления'),
                        ),
                        OutlinedButton(
                          onPressed: () async {
                            await requestExactAlarmsPermission();
                            await _loadNotificationStatus();
                          },
                          child: const Text('Точные будильники'),
                        ),
                        FilledButton.tonal(
                          onPressed: () async {
                            final ok = await scheduleTestNotification();
                            await _loadNotificationStatus();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text(ok
                                      ? 'Тест запланирован через 5 с '
                                          '(режим: $lastScheduleMode). '
                                          'Сверните приложение и ждите.'
                                      : 'Не удалось запланировать тест: '
                                          'проверьте разрешения уведомлений '
                                          'и точных будильников выше.')),
                            );
                          },
                          child: const Text('Тест через 5 сек'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Во время отдыха работает служебное уведомление '
                      '«Отдых идёт» — оно держит таймер живым, а в конце '
                      'приходит обычное уведомление «Отдых окончен» '
                      '(без будильников). На vivo/Xiaomi/Huawei дополнительно '
                      'разрешите приложению автозапуск '
                      '(iManager/Безопасность) и снимите ограничения фоновой '
                      'работы батареи. При каждом запуске приложения '
                      'напоминания перепланируются заново.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.download),
              title: const Text('Резервная копия (JSON)'),
              subtitle: const Text(
                  'Программы, шаблоны, история, замеры, планы календаря, '
                  'фото/видео и настройки — всё для переноса на другое '
                  'устройство'),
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
