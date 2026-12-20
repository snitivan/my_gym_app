import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/matrix.dart';
import '../core/presets.dart';
import '../core/program.dart';
import '../core/records.dart';
import '../core/test_guide.dart';
import '../core/test_workout.dart';
import 'providers.dart';
import 'test_workout_screen.dart';

String _fmt(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  final s = v.toStringAsFixed(2);
  return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
}

/// Вкладка «Инструкция»: подробный план замера 1RM (жим/присед/становая):
/// лестница с отдыхом и блинами, дерево решений по скорости грифа,
/// стоп-правила, техника, вариант без страхующего, после замера,
/// пересчёт программы и следующие блоки. Цель 1RM — из истории/замеров
/// или вручную.
class TestGuideScreen extends ConsumerStatefulWidget {
  const TestGuideScreen({super.key, this.initialExerciseId, this.initialTarget});

  final String? initialExerciseId;
  final double? initialTarget;

  @override
  ConsumerState<TestGuideScreen> createState() => _TestGuideScreenState();
}

class _TestGuideScreenState extends ConsumerState<TestGuideScreen> {
  String _exerciseId = 'bench';
  final _targetController = TextEditingController();
  bool _hasHistory = false;
  String _sourceText = 'Истории пока нет — укажите цель вручную.';

  Exercise get _exercise =>
      Exercises.all.firstWhere((e) => e.id == _exerciseId);

  double? get _target =>
      double.tryParse(_targetController.text.trim().replaceAll(',', '.'));

  @override
  void initState() {
    super.initState();
    _exerciseId = widget.initialExerciseId ?? 'bench';
    if (widget.initialTarget != null) {
      _targetController.text = _fmt(widget.initialTarget!);
    }
    _load();
  }

  @override
  void dispose() {
    _targetController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    final sets = await repo.setsForExercise(_exerciseId);
    final tests = await repo.maxTests(exerciseId: _exerciseId);
    if (!mounted) return;
    double? suggestion;
    String source;
    if (tests.isNotEmpty) {
      final t = tests.first;
      suggestion = epley1Rm(t.weight, t.reps);
      source = 'Последний замер: ${_fmt(t.weight)} кг × ${t.reps} '
          '→ расчётный 1RM ${_fmt(suggestion)} кг.';
    } else if (sets.isNotEmpty) {
      final best = bestEstimated1Rm(sets)!;
      suggestion = epley1Rm(best.weight, best.reps);
      source = 'Лучший подход из истории: ${_fmt(best.weight)} кг × '
          '${best.reps} → расчётный 1RM ${_fmt(suggestion)} кг.';
    } else {
      source = 'Истории по упражнению пока нет — укажите цель вручную.';
    }
    setState(() {
      _hasHistory = sets.isNotEmpty;
      _sourceText = source;
      if (widget.initialTarget == null && suggestion != null) {
        _targetController.text =
            _fmt(roundToIncrement(suggestion, _exercise.effectiveIncrement));
      }
    });
  }

  Widget _card(String title, List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              ...children,
            ],
          ),
        ),
      );

  Widget _bullets(List<String> items) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('• $item'),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final target = _target;
    final inc = _exercise.effectiveIncrement;
    final content = kGuideContent[_exerciseId]!;
    final steps = target == null || target <= 0
        ? <TestWorkoutStep>[]
        : testWorkoutPlan(target, increment: inc);
    final minutes = ladderMinutes(steps);
    final dw = target == null || target <= 0
        ? null
        : decisionWeights(target, inc);
    return Scaffold(
      appBar: AppBar(title: const Text('Инструкция замера 1RM')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButton<String>(
            value: _exerciseId,
            isExpanded: true,
            items: [
              for (final id in kGuideExerciseIds)
                DropdownMenuItem(
                    value: id,
                    child: Text(Exercises.all
                        .firstWhere((e) => e.id == id)
                        .name)),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() => _exerciseId = v);
              _load();
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _targetController,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Желаемый 1RM, кг',
              helperText:
                  'Из замеров/истории; можно указать вручную свой желаемый',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          _card('Откуда цифры', [
            Text(_sourceText),
            const SizedBox(height: 4),
            Text(
              'После недели отдыха ЦНС свежая — расчётный 1RM обычно на '
              '2–5 кг выше последнего расчётного. Цель можно править вручную.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ]),
          _card('Когда мерить', [
            _bullets([
              'Сразу в первой тренировке после отдыха — можно: неделя не '
                  'отнимает силу. Обязателен калибровочный сингл 84% и '
                  'удлинённая лестница: техника после паузы «плывёт».',
              'Надёжнее: Пн — реактивация (лёгкие 3×5 быстро, без отказа), '
                  'Чт или Сб — замер. Если плечи/локти/спина «деревянные» — '
                  'бери этот вариант.',
            ]),
          ]),
          _card('Общая разминка (5–6 мин)', [
            _bullets(content.generalWarmup),
          ]),
          if (steps.isEmpty)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Укажите цель 1RM — лестница рассчитается сама.'),
            )
          else ...[
            _card('Лестница на штанге (проценты от цели, гриф 20 кг)', [
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '~${minutes[i]} мин • ${_fmt(steps[i].weight)} кг × '
                        '${steps[i].reps} • ${steps[i].label}'
                        '${steps[i].optional ? ' (опция)' : ''}',
                        style: steps[i].warmup
                            ? null
                            : Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        'Отдых после: ${steps[i].restAfterSeconds} с • '
                        'на сторону: '
                        '${platesText(platesPerSide(steps[i].weight, increment: inc))}'
                        '${steps[i].cue.isEmpty ? '' : ' • ${steps[i].cue}'}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              Text(
                'Итого ~30 повторов разминки — утомления почти нет, а нервная '
                'система прошита под тяжёлый сингл. Привычные рабочие сеты в '
                'этот день не нужны: их заменяет лестница.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ]),
            _card('Дерево решений: читай скорость, не угадывай вес', [
              Text('После калибровки ${_fmt(dw!.calibration)}×1:'),
              _bullets([
                'Летит, RPE ≤6 → ${_fmt(dw.single90)}, затем сразу '
                    '${_fmt(dw.fastNext)} (попытку 1 пропускаем), затем опция.',
                'Нормально, RPE 7 → по плану: ${_fmt(dw.single90)} → '
                    '${_fmt(dw.attempt1)} → цель.',
                'Тяжело/медленно, RPE 8–9 → сегодня потолок ниже: '
                    '${_fmt(dw.single90)} → ${_fmt(dw.slowNext)} → стоп. '
                    'Это не провал, это калибровка.',
              ]),
              const SizedBox(height: 4),
              Text('После попытки 1 (${_fmt(dw.attempt1)}):'),
              _bullets([
                'Мёртвая точка ≤1–2 с, техника цела → ${_fmt(dw.cleanPlus)}.',
                '3–4 с продавливания, но чисто → ${_fmt(dw.grindPlus)}.',
                'Застряла / перекос / таз оторвался → тот же вес ещё раз '
                    'только через 5 мин и только если техника была нормальной. '
                    'Иначе — стоп: лучший успешный вес и есть результат.',
              ]),
            ]),
          ],
          _card('Стоп-правила', [
            _bullets([
              'Максимум 3 подхода ≥95% и не больше 5 тяжёлых синглов.',
              'Два неудачных подхода на одном весе — заканчиваем.',
              'Резкая боль в плече/локте/спине — конец теста.',
            ]),
          ]),
          _card('Как выполнять сам максимум', [
            for (var i = 0; i < content.technique.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('${i + 1}. ${content.technique[i]}'),
              ),
          ]),
          _card('Нет страхующего?', [Text(content.noSpotter)]),
          _card('После замера (в тот же день)', [
            _bullets(content.after),
            const SizedBox(height: 4),
            Text(
              'В лог: вес, RPE, скорость грифа, видео, вес тела, сон. '
              'Это точка отсчёта на 6–8 недель.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ]),
          if (target != null && target > 0) ...[
            _card('Пересчёт программы под новый 1RM', [
              Text(
                'Рабочий 3×5 ≈ 84% 1RM; разогревы 1×5 ≈ 70% и 83% от '
                'рабочего; бэк-офф 70–76% 1RM.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              for (final row in recalcTable(target, inc))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${_fmt(row.oneRm)} → 3×5 ${_fmt(row.work)}; '
                    '1×5 ${_fmt(row.warm1)} / ${_fmt(row.warm2)}; '
                    'бэк-офф ${_fmt(row.backLow)}–${_fmt(row.backHigh)}',
                    style: row.oneRm == target
                        ? Theme.of(context).textTheme.titleSmall
                        : null,
                  ),
                ),
            ]),
            _card('Следующий блок: вес растёт только если все подходы чисто', [
              if (_hasHistory) ...[
                Text('Вариант «объём» (рекомендуется после плато)',
                    style: Theme.of(context).textTheme.titleSmall),
                for (final w in volumeBlock(target, inc))
                  Text('н.${w.week}: ${w.work == null ? w.note : '${_fmt(w.work!)}×${w.scheme}'}'
                      '${w.backWeight == null ? '' : ' + ${_fmt(w.backWeight!)}×${w.backScheme}'}'
                      '${w.note.isEmpty || w.work == null ? '' : ' • ${w.note}'}'),
                const SizedBox(height: 8),
              ] else
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Для варианта «объём» нужна история тренировок — '
                    'потренируйтесь.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              Text('Вариант «интенсивность»',
                  style: Theme.of(context).textTheme.titleSmall),
              for (final w in intensityBlock(target, inc))
                Text('н.${w.week}: ${w.work == null ? w.note : '${_fmt(w.work!)}×${w.scheme}'}'
                    '${w.backWeight == null ? '' : ' + ${_fmt(w.backWeight!)}×${w.backScheme}'}'
                    '${w.note.isEmpty || w.work == null ? '' : ' • ${w.note}'}'),
            ]),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: target == null || target <= 0
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => TestWorkoutScreen(
                        date: DateTime.now(),
                        initialExerciseId: _exerciseId,
                        initialTarget: target,
                      ),
                    )),
            child: const Text('Начать тренировку с этой целью'),
          ),
        ),
      ),
    );
  }
}
