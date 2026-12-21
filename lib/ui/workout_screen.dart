import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/program.dart';
import '../core/progression.dart';
import '../data/database.dart';
import '../data/repository.dart';
import '../data/rest_notification.dart';
import 'providers.dart';
import 'video_player_dialog.dart';

enum _SetKind { warmup, work, plain, extra }

/// Подход упражнения: тип, план веса и запись факта. Порядок и состав
/// списка изменяются пользователем (перенос/удаление подходов).
class _SetItem {
  _SetItem({
    required this.kind,
    this.planned,
    this.plannedReps,
    this.plannedRest,
    this.weight,
    this.reps,
    this.forced = false,
    this.logged = false,
  });

  final _SetKind kind;
  double? planned;

  /// Индивидуальный план повторений сета (пирамида замера); null — по схеме.
  final int? plannedReps;

  /// Отдых после сета из лестницы замера; null — настройки таймера.
  final int? plannedRest;
  double? weight;
  int? reps;
  bool forced;
  bool logged;
}

/// Экран «Сегодня»: предписанные веса на неделю, запись факта, таймер отдыха,
/// завершение с правилом прогрессии. Поддерживает отдельную тренировку одного
/// упражнения (solo), дополнительные/удаляемые подходы, порядок подходов,
/// свою неделю упражнения, фото, комментарии и черновик для продолжения
/// после случайного закрытия приложения.
class WorkoutScreen extends ConsumerStatefulWidget {
  const WorkoutScreen({
    super.key,
    required this.program,
    this.initialWeek = 1,
    this.initialDayIndex = 0,
    this.solo,
    this.date,
    this.resume = false,
  });

  final Program program;
  final int initialWeek;
  final int initialDayIndex;

  /// (день, слот) — тренировать только это упражнение отдельно.
  final (int, int)? solo;

  /// Дата записи (из календаря можно добавить тренировку задним числом).
  final DateTime? date;

  /// Восстановить незавершённую тренировку из черновика.
  final bool resume;

  @override
  ConsumerState<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends ConsumerState<WorkoutScreen>
    with WidgetsBindingObserver {
  late Program _program = widget.program;
  late int _week = widget.initialWeek.clamp(1, _program.weeks);
  late int _dayIndex = widget.solo?.$1 ??
      widget.initialDayIndex
          .clamp(0, _program.days.isEmpty ? 0 : _program.days.length - 1);
  final Map<int, List<_SetItem>> _sets = {};
  final Map<int, TextEditingController> _commentControllers = {};
  final Map<String, List<int>> _photosByExercise = {};
  final Map<int, Uint8List> _photoBytes = {};
  final Map<int, String> _mediaKind = {};
  Timer? _restTimer;
  int _restSeconds = 0;
  DateTime? _restEndsAt;
  int _restWarmup = 180;
  int _restWork = 300;
  late GymRepository _repo;
  Timer? _draftDebounce;
  bool _finished = false;
  bool _canPop = false;
  bool _abandoned = false;
  // Контроллеры диалогов живут до dispose экрана: диалог ещё анимируется
  // закрытием, когда код уже продолжает выполнение.
  final List<TextEditingController> _dialogControllers = [];

  TextEditingController _newController([String text = '']) {
    final controller = TextEditingController(text: text);
    _dialogControllers.add(controller);
    return controller;
  }

  String get _draftKey => widget.solo != null
      ? '${_program.id}/solo:${widget.solo!.$1}:${widget.solo!.$2}'
      : _program.id;

  List<int> get _visibleSlots {
    final solo = widget.solo;
    if (solo != null) return [solo.$2];
    final day = _program.days[_dayIndex];
    return [for (var s = 0; s < day.slots.length; s++) s];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _repo = ref.read(repositoryProvider);
    _loadRestSettings();
    if (_program.days.isNotEmpty) {
      _initSets();
      if (widget.resume) {
        _restoreDraft();
      } else {
        // новый заход — старый черновик этой программы больше не актуален
        _repo.deleteDraft(_draftKey);
      }
    }
  }

  Future<void> _loadRestSettings() async {
    final warmup = int.tryParse(await _repo.setting('restWarmup') ?? '');
    final work = int.tryParse(await _repo.setting('restWork') ?? '');
    if (!mounted) return;
    setState(() {
      _restWarmup = warmup ?? 180;
      _restWork = work ?? 300;
    });
  }

  List<_SetItem> _freshSets(int s) {
    final slot = _program.days[_dayIndex].slots[s];
    final scheme = slot.scheme;
    final plannedSets = slot.plannedSets;
    if (plannedSets != null) {
      return [
        for (final p in plannedSets)
          _SetItem(
            kind: p.warmup ? _SetKind.warmup : _SetKind.work,
            planned: p.weight,
            plannedReps: p.reps,
            plannedRest: p.restSeconds,
          ),
      ];
    }
    final weights = resolveWeek(_program, _week)[_dayIndex][s].weights;
    return [
      for (var i = 0; i < scheme.sets; i++)
        _SetItem(
          kind: scheme.matrix
              ? (i < scheme.sets - 3 ? _SetKind.warmup : _SetKind.work)
              : _SetKind.plain,
          planned: i < weights.length ? weights[i] : weights.last,
        ),
    ];
  }

  void _initSets() {
    for (final s in _visibleSlots) {
      _sets[s] = _freshSets(s);
    }
  }

  // ---- черновик: автосохранение и восстановление ----

  void _saveDraft() {
    if (_finished || _abandoned) return;
    _draftDebounce?.cancel();
    _draftDebounce = Timer(const Duration(milliseconds: 300), _writeDraft);
  }

  Future<void> _writeDraft() async {
    if (_finished || _abandoned || _program.days.isEmpty) return;
    final state = {
      'week': _week,
      'dayIndex': _dayIndex,
      'solo': widget.solo == null ? null : [widget.solo!.$1, widget.solo!.$2],
      'restEndsAt': _restEndsAt?.toIso8601String(),
      'slots': {
        for (final s in _visibleSlots)
          '$s': {
            'sets': [
              for (final item in _sets[s] ?? <_SetItem>[])
                {
                  'kind': item.kind.name,
                  'planned': item.planned,
                  'plannedReps': item.plannedReps,
                  'plannedRest': item.plannedRest,
                  'weight': item.weight,
                  'reps': item.reps,
                  'forced': item.forced,
                  'logged': item.logged,
                },
            ],
            'comment': _commentControllers[s]?.text ?? '',
          },
      },
      'photos': _photosByExercise,
    };
    try {
      await _repo.saveDraft(
        key: _draftKey,
        programId: _program.id,
        week: _week,
        dayIndex: _dayIndex,
        date: widget.date,
        stateJson: jsonEncode(state),
      );
    } catch (e) {
      // автосохранение не должно ронять экран (например, БД уже закрыта)
      debugPrint('draft save: $e');
    }
  }

  Future<void> _restoreDraft() async {
    final row = await _repo.draftByKey(_draftKey);
    if (row == null || !mounted) return;
    final j = jsonDecode(row.stateJson) as Map<String, dynamic>;
    final week = (j['week'] as num).toInt().clamp(1, _program.weeks);
    final dayIndex = widget.solo != null
        ? _dayIndex
        : (j['dayIndex'] as num)
            .toInt()
            .clamp(0, _program.days.length - 1);
    final slotsJson = (j['slots'] as Map<String, dynamic>? ?? {});
    final photosJson = (j['photos'] as Map<String, dynamic>? ?? {});
    final restEndsAt = j['restEndsAt'] == null
        ? null
        : DateTime.tryParse(j['restEndsAt'] as String);
    setState(() {
      _week = week;
      _dayIndex = dayIndex;
      _sets.clear();
      for (final s in _visibleSlots) {
        final slotJson = slotsJson['$s'] as Map<String, dynamic>?;
        if (slotJson == null) {
          _sets[s] = _freshSets(s);
          continue;
        }
        _sets[s] = [
          for (final raw in (slotJson['sets'] as List<dynamic>? ?? []))
            _SetItem(
              kind: _SetKind.values.byName((raw as Map)['kind'] as String),
              planned: (raw['planned'] as num?)?.toDouble(),
              plannedReps: (raw['plannedReps'] as num?)?.toInt(),
              plannedRest: (raw['plannedRest'] as num?)?.toInt(),
              weight: (raw['weight'] as num?)?.toDouble(),
              reps: (raw['reps'] as num?)?.toInt(),
              forced: raw['forced'] as bool? ?? false,
              logged: raw['logged'] as bool? ?? false,
            ),
        ];
        final comment = slotJson['comment'] as String? ?? '';
        if (comment.isNotEmpty) {
          _commentControllers
              .putIfAbsent(s, () => TextEditingController())
              .text = comment;
        }
      }
      _photosByExercise.clear();
      for (final entry in photosJson.entries) {
        _photosByExercise[entry.key] = [
          for (final id in entry.value as List<dynamic>) (id as num).toInt(),
        ];
      }
      if (restEndsAt != null && restEndsAt.isAfter(clock.now())) {
        _restEndsAt = restEndsAt;
        _syncRest();
        _ensureTicker();
        scheduleRestEnd(restEndsAt);
      }
    });
    final photos = await _repo.photosForDraft(_draftKey);
    if (!mounted) return;
    setState(() {
      for (final p in photos) {
        _photoBytes[p.id] = p.bytes;
        _mediaKind[p.id] = p.kind;
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Таймер НЕ останавливается в фоне и при блокировке экрана: отсчёт привязан
    // к настенному времени, при возврате синхронизируем отображение.
    if (state == AppLifecycleState.resumed && _restEndsAt != null) {
      _syncRest();
      _ensureTicker();
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _draftDebounce?.cancel();
      _writeDraft();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _restTimer?.cancel();
    // уведомление об отдыхе НЕ отменяем: оно должно дожить до момента
    // доставки даже если пользователь вышел с экрана тренировки
    if (_draftDebounce?.isActive ?? false) {
      _draftDebounce?.cancel();
      _writeDraft();
    }
    for (final controller in _dialogControllers) {
      controller.dispose();
    }
    for (final controller in _commentControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  int _targetReps(String reps) {
    final plain = int.tryParse(reps);
    if (plain != null) return plain;
    final range = reps.split('-');
    if (range.length == 2) return int.tryParse(range[0]) ?? 1;
    return 1; // 'max' — до отказа, любой записанный результат считается
  }

  bool _itemDone(int s, _SetItem item) {
    if (!item.logged) return false;
    if (item.forced) return true;
    if (item.reps == null) return false;
    final scheme = _program.days[_dayIndex].slots[s].scheme;
    final target = item.plannedReps ?? _targetReps(scheme.reps);
    return item.reps! >= target;
  }

  /// Прогрессия считается только по матричным (основным) упражнениям;
  /// удалённые подходы не учитываются.
  bool _allWorkSetsCompleted() {
    for (final s in _visibleSlots) {
      final scheme = _program.days[_dayIndex].slots[s].scheme;
      if (!scheme.matrix) continue;
      for (final item in _sets[s] ?? <_SetItem>[]) {
        if (item.kind != _SetKind.work) continue;
        if (!_itemDone(s, item)) return false;
      }
    }
    return true;
  }

  bool _pastWorkSetsCompleted(
      Program program, int dayIndex, List<SetLogRow> logs) {
    final day = program.days[dayIndex];
    for (var s = 0; s < day.slots.length; s++) {
      final scheme = day.slots[s].scheme;
      if (!scheme.matrix) continue;
      final target = _targetReps(scheme.reps);
      final exLogs =
          logs.where((l) => l.exerciseId == day.slots[s].exercise.id).toList();
      if (exLogs.any((l) => l.isWork != null)) {
        for (final log in exLogs.where((l) => l.isWork == true)) {
          if (!log.forced && (log.reps == null || log.reps! < target)) {
            return false;
          }
        }
        continue;
      }
      // старые записи без признака рабочего сета — по индексам схемы
      for (var i = scheme.sets - 3; i < scheme.sets; i++) {
        SetLogRow? log;
        for (final l in exLogs) {
          if (l.setIndex == i) {
            log = l;
            break;
          }
        }
        if (log == null) return false;
        if (!log.forced && (log.reps == null || log.reps! < target)) {
          return false;
        }
      }
    }
    return true;
  }

  void _startRest({required bool work, int? seconds}) {
    final seconds0 = seconds ?? (work ? _restWork : _restWarmup);
    _restEndsAt = clock.now().add(Duration(seconds: seconds0));
    setState(() => _restSeconds = seconds0);
    _ensureTicker();
    scheduleRestEnd(_restEndsAt!);
    _saveDraft();
  }

  void _ensureTicker() {
    _restTimer?.cancel();
    _restTimer = Timer.periodic(const Duration(seconds: 1), (_) => _syncRest());
  }

  /// Ручная правка отдыха: сдвиг конца таймера и перепланирование
  /// уведомления; минус до нуля завершает отдых, как «Пропустить».
  void _adjustRest(int deltaSeconds) {
    final endsAt = _restEndsAt;
    if (endsAt == null) return;
    final newEndsAt = endsAt.add(Duration(seconds: deltaSeconds));
    final remaining =
        (newEndsAt.difference(clock.now()).inMilliseconds / 1000).ceil();
    if (remaining <= 0) {
      _restTimer?.cancel();
      _restEndsAt = null;
      cancelRestEnd();
      setState(() => _restSeconds = 0);
    } else {
      _restEndsAt = newEndsAt;
      setState(() => _restSeconds = remaining);
      _ensureTicker();
      scheduleRestEnd(newEndsAt);
    }
    _saveDraft();
  }

  void _syncRest() {
    final endsAt = _restEndsAt;
    if (endsAt == null) return;
    final remaining =
        (endsAt.difference(clock.now()).inMilliseconds / 1000).ceil();
    if (remaining <= 0) {
      _restTimer?.cancel();
      _restEndsAt = null;
      // уведомление не отменяем: оно одноразовое и должно прийти само,
      // иначе отмена в этот момент убивает его до доставки (vivo запаздывает)
      if (mounted) setState(() => _restSeconds = 0);
    } else if (mounted && remaining != _restSeconds) {
      setState(() => _restSeconds = remaining);
    }
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  Future<void> _logSet(int slotIndex, int setIndex) async {
    final slot = _program.days[_dayIndex].slots[slotIndex];
    final item = _sets[slotIndex]![setIndex];
    final weightController = _newController(item.logged && item.weight != null
        ? _fmt(item.weight!)
        : (item.planned == null ? '' : _fmt(item.planned!)));
    final repsController = _newController(item.logged && item.reps != null
        ? item.reps.toString()
        : (item.plannedReps ?? _targetReps(slot.scheme.reps)).toString());
    var forced = item.forced;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('${slot.exercise.name} • сет ${setIndex + 1}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: weightController,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Вес, кг',
                  helperText: 'Пусто — свой вес / без отягощения',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: repsController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Повторения'),
              ),
              CheckboxListTile(
                value: forced,
                contentPadding: EdgeInsets.zero,
                title: const Text('Зачесть выполненным'),
                subtitle: const Text(' даже с меньшим числом повторений'),
                onChanged: (v) =>
                    setDialogState(() => forced = v ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      final weight =
          double.tryParse(weightController.text.trim().replaceAll(',', '.'));
      final reps = int.tryParse(repsController.text.trim());
      setState(() {
        item
          ..weight = weight
          ..reps = reps
          ..forced = forced
          ..logged = true;
      });
      _startRest(
          work: item.kind == _SetKind.work, seconds: item.plannedRest);
      _saveDraft();
    }
  }

  // ---- операции с подходами: порядок, удаление, добавление ----

  void _moveSet(int s, int index, int delta) {
    final items = _sets[s]!;
    final target = index + delta;
    if (target < 0 || target >= items.length) return;
    setState(() {
      final tmp = items[index];
      items[index] = items[target];
      items[target] = tmp;
    });
    _saveDraft();
  }

  Future<void> _deleteSet(int s, int index) async {
    final item = _sets[s]![index];
    if (item.logged) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Удалить подход?'),
          content: const Text('Запись факта этого подхода будет удалена.'),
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
    }
    setState(() => _sets[s]!.removeAt(index));
    _saveDraft();
  }

  void _addSet(int s) {
    final items = _sets[s]!;
    double? planned;
    for (final item in items.reversed) {
      if (item.kind == _SetKind.work || item.kind == _SetKind.plain) {
        planned = item.planned;
        break;
      }
    }
    planned ??= items.isEmpty ? null : items.last.planned;
    setState(() => items.add(_SetItem(kind: _SetKind.extra, planned: planned)));
    _saveDraft();
  }

  // ---- неделя упражнения ----

  Program _withSlot(int dayIndex, int slotIndex, ExerciseSlot newSlot) {
    final p = _program;
    return Program(
      id: p.id,
      name: p.name,
      weeks: p.weeks,
      restDaysAfter: p.restDaysAfter,
      description: p.description,
      days: [
        for (var d = 0; d < p.days.length; d++)
          ProgramDay(
            name: p.days[d].name,
            weekday: p.days[d].weekday,
            hour: p.days[d].hour,
            minute: p.days[d].minute,
            slots: [
              for (var s = 0; s < p.days[d].slots.length; s++)
                d == dayIndex && s == slotIndex
                    ? newSlot
                    : p.days[d].slots[s],
            ],
          ),
      ],
    );
  }

  Future<void> _pickExerciseWeek(int s) async {
    final slot = _program.days[_dayIndex].slots[s];
    var chosen = (_week + slot.weekOffset).clamp(1, _program.weeks);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Неделя • ${slot.exercise.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<int>(
                value: chosen,
                isExpanded: true,
                items: [
                  for (var w = 1; w <= _program.weeks; w++)
                    DropdownMenuItem(value: w, child: Text('Неделя $w')),
                ],
                onChanged: (v) => setDialogState(() => chosen = v ?? chosen),
              ),
              const SizedBox(height: 8),
              Text(
                'Неделя программы: $_week. Выбор сохранится в программе: '
                'в следующие тренировки упражнение будет прогрессировать '
                'от выбранной недели по расписанию. Записи подходов '
                'упражнения сбросятся.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final offset = chosen - _week;
    final newSlot = ExerciseSlot(
      exercise: slot.exercise,
      scheme: slot.scheme,
      anchor: slot.anchor,
      overrides: slot.overrides,
      percentOf: slot.percentOf,
      note: slot.note,
      weekOffset: offset,
      fixedWeight: slot.fixedWeight,
      plannedSets: slot.plannedSets,
    );
    setState(() {
      _program = _withSlot(_dayIndex, s, newSlot);
      _sets[s] = _freshSets(s);
    });
    await _repo.saveProgram(_program, versionLabel: 'неделя упражнения');
    ref.invalidate(programsProvider);
    _saveDraft();
  }

  // ---- фото ----

  Future<void> _addPhoto(int s) async {
    final slot = _program.days[_dayIndex].slots[s];
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('Камера'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Галерея'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1280,
        imageQuality: 70,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final id = await _repo.addPhoto(
        draftKey: _draftKey,
        exerciseId: slot.exercise.id,
        bytes: bytes,
      );
      if (!mounted) return;
      setState(() {
        _photosByExercise.putIfAbsent(slot.exercise.id, () => []).add(id);
        _photoBytes[id] = bytes;
      });
      _saveDraft();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось добавить фото: $e')),
      );
    }
  }

  Future<void> _viewPhoto(int id) async {
    final bytes = _photoBytes[id];
    if (bytes == null) return;
    final deleted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Image.memory(bytes),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
    if (deleted != true || !mounted) return;
    await _repo.deletePhoto(id);
    setState(() {
      for (final list in _photosByExercise.values) {
        list.remove(id);
      }
      _photoBytes.remove(id);
      _mediaKind.remove(id);
    });
    _saveDraft();
  }

  Future<void> _addVideo(int s) async {
    final slot = _program.days[_dayIndex].slots[s];
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.videocam),
              title: const Text('Снять видео'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.video_library),
              title: const Text('Из галереи'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    try {
      final file = await ImagePicker().pickVideo(
        source: source,
        maxDuration: const Duration(seconds: 60),
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final id = await _repo.addPhoto(
        draftKey: _draftKey,
        exerciseId: slot.exercise.id,
        bytes: bytes,
        kind: 'video',
      );
      if (!mounted) return;
      setState(() {
        _photosByExercise.putIfAbsent(slot.exercise.id, () => []).add(id);
        _photoBytes[id] = bytes;
        _mediaKind[id] = 'video';
      });
      _saveDraft();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось добавить видео: $e')),
      );
    }
  }

  Future<void> _viewVideo(int id) async {
    final bytes = _photoBytes[id];
    if (bytes == null) return;
    final deleted =
        await showVideoPlayerDialog(context, bytes, allowDelete: true);
    if (!deleted || !mounted) return;
    await _repo.deletePhoto(id);
    setState(() {
      for (final list in _photosByExercise.values) {
        list.remove(id);
      }
      _photoBytes.remove(id);
      _mediaKind.remove(id);
    });
    _saveDraft();
  }

  Future<void> _finish() async {
    final program = _program;
    final day = program.days[_dayIndex];
    final repo = _repo;
    final solo = widget.solo;

    final sets = <LoggedSet>[];
    for (final s in _visibleSlots) {
      final items = _sets[s] ?? <_SetItem>[];
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        sets.add(LoggedSet(
          exerciseId: day.slots[s].exercise.id,
          setIndex: i,
          plannedWeight: item.planned,
          weight: item.weight,
          reps: item.reps,
          forced: item.forced,
          isWork: item.kind == _SetKind.work,
        ));
      }
    }
    final comments = <String, String>{
      for (final s in _visibleSlots)
        day.slots[s].exercise.id: _commentControllers[s]?.text ?? '',
    };

    final completed = _allWorkSetsCompleted();
    var pastFailures = 0;
    if (!completed && solo == null) {
      final past = await repo.workouts(programId: program.id);
      for (final workout in past
          .where((w) => w.week == _week && w.dayIndex == _dayIndex)) {
        final logs = await repo.setsForWorkout(workout.id);
        if (_pastWorkSetsCompleted(program, workout.dayIndex, logs)) break;
        pastFailures++;
        if (pastFailures >= 2) break;
      }
    }
    final action = decideProgression(
      allWorkSetsCompleted: completed,
      consecutiveFailures: completed ? 0 : pastFailures + 1,
    );

    final workoutDate = widget.date ?? DateTime.now();
    final workoutId = await repo.logWorkout(
      programId: program.id,
      week: _week,
      dayIndex: _dayIndex,
      date: workoutDate,
      sets: sets,
      comments: comments,
    );
    await repo.attachPhotosToWorkout(_draftKey, workoutId);
    _finished = true;
    _draftDebounce?.cancel();
    await repo.deleteDraft(_draftKey);
    await repo.setCycleStart(program.id, workoutDate);
    // выполненный план снимается вместе с напоминанием
    final removedPlans = await repo.deletePlansFor(
        program.id, _week, _dayIndex, workoutDate);
    for (final planId in removedPlans) {
      await cancelPlanNotification(planId);
    }
    // выполнение раньше срока: будущий план этого дня снимается, а остальные
    // планы сдвигаются согласно настройке earlyShiftMode
    var shiftedDays = 0;
    var shiftedOne = false;
    var shiftMode = 'all';
    if (solo == null) {
      shiftMode = await repo.setting('earlyShiftMode') ?? 'all';
      final sameSlot = await repo.plansForProgramWeekDay(
          program.id, _week, _dayIndex);
      for (final p in sameSlot) {
        final planDay = DateTime(p.date.year, p.date.month, p.date.day);
        final workoutDay =
            DateTime(workoutDate.year, workoutDate.month, workoutDate.day);
        final delta = planDay.difference(workoutDay).inDays;
        if (delta <= 0) continue;
        await repo.deletePlan(p.id);
        await cancelPlanNotification(p.id);
        final later = await repo.plansAfter(program.id, p.date);
        final List<PlannedWorkoutRow> toShift;
        int shiftDays;
        switch (shiftMode) {
          case 'none':
            toShift = const [];
            shiftDays = 0;
          case 'weeks':
            shiftDays = (delta ~/ 7) * 7;
            toShift = shiftDays > 0 ? later : const [];
          case 'one':
            shiftDays = delta;
            toShift = later.isEmpty ? const [] : [later.first];
            shiftedOne = true;
          default:
            shiftDays = delta;
            toShift = later;
        }
        for (final o in toShift) {
          final when = o.date.subtract(Duration(days: shiftDays));
          await repo.updatePlan(o.id, date: when);
          await cancelPlanNotification(o.id);
          await schedulePlanNotification(
            o.id,
            when,
            'Тренировка запланирована',
            '${program.name} • неделя ${o.week} • '
            '${program.days[o.dayIndex].name}',
          );
        }
        shiftedDays = shiftDays;
      }
    }
    final cycleDone = solo == null &&
        action == ProgressionAction.advanceWeek &&
        _week >= program.weeks &&
        _dayIndex >= program.days.length - 1;
    if (cycleDone) {
      await repo.completeCycle(program.id, workoutDate);
    }
    cancelRestEnd();
    ref.invalidate(programsProvider);

    var (title, message) = solo != null
        ? (
            'Упражнение записано',
            '${day.slots[solo.$2].exercise.name}: ${sets.length} сетов '
                'записано в журнал. Неделя программы не изменена.',
          )
        : program.id.startsWith('unique-')
            ? (
                'Тренировка записана',
                'Уникальная тренировка сохранена в журнал и архив.',
              )
            : switch (action) {
            ProgressionAction.advanceWeek => _week >= program.weeks
                ? (
                    'Цикл завершён!',
                    'Программа отправлена в архив. Отдых '
                        '${program.restDaysAfter} дней, затем новый цикл '
                        'с новыми якорями (архив → «Новый цикл»).',
                  )
                : _dayIndex < program.days.length - 1
                    ? (
                        'Неделя выполнена!',
                        'Осталась тренировка «${program.days[_dayIndex + 1].name}» '
                            'недели $_week. Неделя сменится после неё.',
                      )
                    : (
                        'Неделя выполнена!',
                        'Следующая неделя: ${_week + 1}. Веса вырастут по матрице.',
                      ),
            ProgressionAction.repeatWeek => (
                'Неделя не завершена',
                'Не все рабочие сеты сделаны. Повторите неделю $_week '
                    'на следующей тренировке.',
              ),
            ProgressionAction.deload => (
                'Пора на делоад',
                '3 неудачи подряд. Снизьте якоря незавершённых упражнений '
                    'на 10% в экране программы и повторите неделю.',
              ),
          };
    if (shiftedDays > 0) {
      final suffix = shiftedOne
          ? 'Следующая тренировка сдвинута на $shiftedDays дн. раньше.'
          : shiftMode == 'weeks'
              ? 'Расписание сдвинуто на ${shiftedDays ~/ 7} нед. раньше.'
              : 'Расписание сдвинуто на $shiftedDays дн. раньше.';
      message = '$message $suffix';
    }
    if (solo == null) {
      // Неделя программы растёт только после последнего дня недели.
      final nextWeek = action == ProgressionAction.advanceWeek &&
              _dayIndex >= program.days.length - 1
          ? (_week + 1).clamp(1, program.weeks)
          : _week;
      await repo.setSetting('currentWeek:${program.id}', '$nextWeek');
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
    _canPop = true;
    if (mounted) Navigator.of(context).pop();
  }

  /// Выход со экрана (назад/жест): подтверждаем сброс тренировки.
  /// «Закончить» удаляет черновик и гасит уведомление отдыха,
  /// «Отмена» оставляет тренировку открытой.
  Future<void> _confirmExit() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Закончить тренировку?'),
        content: const Text('Данные будут утеряны.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Закончить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _abandoned = true;
      _canPop = true;
    });
    _draftDebounce?.cancel();
    await _repo.deleteDraft(_draftKey);
    await cancelRestEnd();
    if (mounted) Navigator.of(context).pop();
  }

  String _setLabel(int s, int index) {
    final items = _sets[s]!;
    final item = items[index];
    final n = items.take(index + 1).where((e) => e.kind == item.kind).length;
    return switch (item.kind) {
      _SetKind.warmup => 'Разогрев $n',
      _SetKind.work => 'Рабочий $n',
      _SetKind.plain => 'Сет $n',
      _SetKind.extra => 'Доп. подход $n',
    };
  }

  Widget _setRow(int s, int index) {
    final items = _sets[s]!;
    final item = items[index];
    final slot = _program.days[_dayIndex].slots[s];
    final done = _itemDone(s, item);
    final label = _setLabel(s, index);
    final weightText =
        item.planned == null ? 'свой вес' : '${_fmt(item.planned!)} кг';
    return ListTile(
      dense: true,
      leading: Icon(
        done ? Icons.check_circle : Icons.radio_button_unchecked,
        color: done ? Colors.green : null,
      ),
      title: Text('$label • $weightText × '
          '${item.plannedReps ?? slot.scheme.reps}'),
      subtitle: !item.logged
          ? null
          : Text(
              'Факт: ${item.weight == null ? 'свой вес' : '${_fmt(item.weight!)} кг'}'
              ' × ${item.reps ?? '—'}'
              '${item.forced ? ' • зачтено' : ''}',
            ),
      onTap: () => _logSet(s, index),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Подход выше',
            icon: const Icon(Icons.arrow_upward, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: index > 0 ? () => _moveSet(s, index, -1) : null,
          ),
          IconButton(
            tooltip: 'Подход ниже',
            icon: const Icon(Icons.arrow_downward, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed:
                index < items.length - 1 ? () => _moveSet(s, index, 1) : null,
          ),
          IconButton(
            tooltip: 'Удалить подход',
            icon: const Icon(Icons.delete_outline, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: () => _deleteSet(s, index),
          ),
        ],
      ),
    );
  }

  Widget _exerciseCard(int s) {
    final slot = _program.days[_dayIndex].slots[s];
    final items = _sets[s] ?? <_SetItem>[];
    final commentController = _commentControllers.putIfAbsent(
        s, () => TextEditingController());
    final mediaIds = _photosByExercise[slot.exercise.id] ?? const [];
    final photoIds = [
      for (final id in mediaIds)
        if (_mediaKind[id] != 'video') id,
    ];
    final videoIds = [
      for (final id in mediaIds)
        if (_mediaKind[id] == 'video') id,
    ];
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    slot.exercise.name,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _pickExerciseWeek(s),
                  icon: const Icon(Icons.calendar_view_week, size: 16),
                  label: Text('Неделя ${_week + slot.weekOffset}'),
                ),
              ],
            ),
          ),
          if (slot.weekOffset != 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'Сдвиг недели ${slot.weekOffset > 0 ? '+' : ''}'
                '${slot.weekOffset} → тренируется неделя '
                '${_week + slot.weekOffset}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (slot.note != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                slot.note!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          for (var i = 0; i < items.length; i++) _setRow(s, i),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: commentController,
              onChanged: (_) => _saveDraft(),
              decoration: const InputDecoration(
                labelText: 'Комментарий к упражнению',
                isDense: true,
              ),
            ),
          ),
          if (photoIds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final id in photoIds)
                    if (_photoBytes[id] != null)
                      GestureDetector(
                        onTap: () => _viewPhoto(id),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.memory(
                            _photoBytes[id]!,
                            width: 64,
                            height: 64,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                ],
              ),
            ),
          if (videoIds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final id in videoIds)
                    ActionChip(
                      avatar: const Icon(Icons.play_circle_outline, size: 18),
                      label: const Text('Видео'),
                      onPressed: () => _viewVideo(id),
                    ),
                ],
              ),
            ),
          Row(
            children: [
              TextButton.icon(
                onPressed: () => _addSet(s),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Добавить подход'),
              ),
              TextButton.icon(
                onPressed: () => _addPhoto(s),
                icon: const Icon(Icons.photo_camera, size: 18),
                label: const Text('Фото'),
              ),
              TextButton.icon(
                onPressed: () => _addVideo(s),
                icon: const Icon(Icons.videocam, size: 18),
                label: const Text('Видео'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _restAdjustButton(int delta) => TextButton(
        onPressed: () => _adjustRest(delta),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          minimumSize: const Size(36, 36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(delta > 0 ? '+$delta' : '$delta'),
      );

  @override
  Widget build(BuildContext context) {
    final program = _program;
    final restText =
        '${_restSeconds ~/ 60}:${(_restSeconds % 60).toString().padLeft(2, '0')}';
    if (program.days.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text('Тренировка • неделя $_week')),
        body: const Center(
            child: Text('В программе нет дней — добавьте их в редакторе')),
      );
    }
    return PopScope(
      canPop: _canPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
      appBar: AppBar(
          title: Text(widget.solo != null
              ? 'Отдельно • неделя $_week'
              : 'Тренировка • неделя $_week')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButton<int>(
                    value: _week,
                    isExpanded: true,
                    items: [
                      for (var w = 1; w <= program.weeks; w++)
                        DropdownMenuItem(value: w, child: Text('Неделя $w')),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _week = value;
                        _sets.clear();
                        _initSets();
                      });
                      _saveDraft();
                    },
                  ),
                ),
                if (widget.solo == null) ...[
                  const SizedBox(width: 16),
                  Expanded(
                    child: DropdownButton<int>(
                      value: _dayIndex,
                      isExpanded: true,
                      items: [
                        for (var d = 0; d < program.days.length; d++)
                          DropdownMenuItem(
                              value: d, child: Text(program.days[d].name)),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() {
                          _dayIndex = value;
                          _sets.clear();
                          _initSets();
                          for (final c in _commentControllers.values) {
                            c.clear();
                          }
                        });
                        _saveDraft();
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (_restSeconds > 0)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.secondaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(child: Text('Отдых $restText')),
                  _restAdjustButton(-30),
                  _restAdjustButton(-10),
                  _restAdjustButton(10),
                  _restAdjustButton(30),
                  TextButton(
                    onPressed: () {
                      _restTimer?.cancel();
                      _restEndsAt = null;
                      cancelRestEnd();
                      setState(() => _restSeconds = 0);
                      _saveDraft();
                    },
                    child: const Text('Пропустить'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final s in _visibleSlots) _exerciseCard(s),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _finish,
            child: const Text('Завершить тренировку'),
          ),
        ),
      ),
      ),
    );
  }
}
