import 'matrix.dart';
import 'test_workout.dart';

/// Упражнения, для которых есть подробная инструкция замера 1RM.
const List<String> kGuideExerciseIds = ['bench', 'squat', 'deadlift'];

/// Текстовые блоки инструкции, специфичные для упражнения.
class GuideContent {
  const GuideContent({
    required this.generalWarmup,
    required this.technique,
    required this.noSpotter,
    required this.after,
  });

  final List<String> generalWarmup;
  final List<String> technique;
  final String noSpotter;
  final List<String> after;
}

const Map<String, GuideContent> kGuideContent = {
  'bench': GuideContent(
    generalWarmup: [
      '3–4 мин лёгкого кардио',
      'Вращения плеч, band pull-apart 2×15',
      'Отжимания 1×8',
      'Лёгкая мобилизация грудного отдела; статику не тяни',
    ],
    technique: [
      'Те же условия, что в рабочих подходах: тот же гриф, скамья, высота '
          'съёма, хват по рискам, обувь. Пояс/бинты — только если обычно в них '
          'жмёшь, иначе цифра несравнима.',
      'Страхующий обязателен. Команда одна: «помогай» → он берёт гриф сразу. '
          'Съём — без помощи или по слову «снимаю».',
      'Сетап: глаза под грифом, лопатки сведены и опущены, ноги упёрты всей '
          'стопой, умеренный прогиб, кисти над локтями. Съём на прямые руки → '
          '1–2 с стабилизации.',
      'Дыхание: вдох на 70–80% объёма, жёсткий корпус на 360°, задержка на '
          'весь повтор. Опускание 1–1.5 с — контролируемо, но не медленно.',
      'Касание низа груди без отбива и без длинной паузы, локти ~45–70°, '
          'таз не отрывается.',
      'Жим: «толкаю себя от штанги», ноги давят в пол (leg drive), гриф вверх '
          'и чуть назад к стойкам. Выдох — после мёртвой точки.',
      'Гриф встал и 2–3 с нет движения — «помогай». Не доводи до отказа с '
          'развалом техники: следующий подход после такого не считается.',
      'Между тяжёлыми синглами 3–5 мин полного отдыха: ходи, лёгкие вращения '
          'плеч. Каждый тяжёлый подход — на видео сбоку.',
    ],
    noSpotter:
        'Не иди в true 1RM. Мерь 2RM: лестница та же, но после калибровки '
        'сингл 90%, затем 94%×2. Если 94%×2 чисто → 1RM ≈ +4–6 кг. Либо 3RM '
        '(90%×3). Ограничители в раме на уровне груди обязательны.',
    after: [
      'Бэк-офф: 70–76% нового 1RM × 5, 2 подхода — и жим закончен.',
      'Узкий жим пропустить (трицепс уже отработал максимум).',
      'Шраги 2×5 по 90, тяга книзу 3×5 по 65–70, подтягивания 2 подхода не до '
          'отказа, икры 2×20 легко.',
      'Никаких других максимумов и интервалов в беге в этот день; за 48 ч до '
          'замера — только лёгкий бег. Кофеин, если привычен, за 40–60 мин; '
          'сон 7–9 ч, еда за 1.5–2 ч.',
    ],
  ),
  'squat': GuideContent(
    generalWarmup: [
      '3–4 мин лёгкого кардио (велосипед/дорожка)',
      'Мобилизация голеностопа и тазобедренных: выпады 1×8 на ногу',
      'Приседания с собственным весом 2×10, пауза 2 с внизу',
      'Ягодичный мост 1×12; статику не тяни',
    ],
    technique: [
      'Те же условия, что в рабочих подходах: стойки на той же высоте, '
          'обувь, пояс/бинты только если обычно в них приседаешь.',
      'Гриф на трапециях (не на шее), хват чуть шире плеч, лопатки сведены, '
          'локтями вниз — жёсткая «полка».',
      'Съём: 2 шага назад, стопы на ширине плеч, носки ~30° наружу. '
          'Вдох на 70–80%, корпус на 360°.',
      'Вниз: таз назад и вниз, колени по направлению носков, спина нейтральна. '
          'Глубина — до параллели бедра с полом (твой стандарт).',
      'Вверх: «толкаю пол», таз и грудь поднимаются вместе, без «кивка» '
          'тазом и без завала коленей внутрь.',
      'Выдох после мёртвой точки. Каждый повтор — с полной остановкой '
          'вверху, без отбива внизу.',
      'Страхующий сзади или ограничители в раме на уровне чуть ниже нижней '
          'точки. Не смог встать — присед на ограничители, не скручивайся.',
      'Между тяжёлыми синглами 3–5 мин: ходи, не сиди. Видео сбоку и спереди.',
    ],
    noSpotter:
        'Без страхующего обязательны ограничители в раме. Если рамы нет — '
        'мерь 2RM: после калибровки сингл 90%, затем 94%×2; чисто → 1RM ≈ '
        '+4–6 кг. True 1RM без рамы и страхующего не делай.',
    after: [
      'Бэк-офф: 70–76% нового 1RM × 5, 2 подхода — и присед закончен.',
      'Тяжёлые тяги и выпады в этот день пропустить.',
      'Тяга книзу 3×5 по 65–70, подтягивания 2 подхода не до отказа, '
          'икры 2×20 легко, пресс без фанатизма.',
      'Никаких других максимумов и интервалов в беге; за 48 ч до замера — '
          'только лёгкий бег. Сон 7–9 ч, еда за 1.5–2 ч.',
    ],
  ),
  'deadlift': GuideContent(
    generalWarmup: [
      '3–4 мин лёгкого кардио',
      'Cat-cow 1×10, hip hinge с палкой 1×10',
      'Ягодичный мост 1×12, bird-dog 1×8 на сторону',
      'Статику не тяни',
    ],
    technique: [
      'Те же условия, что в рабочих подходах: обувь без мягкой подошвы, '
          'пояс только если обычно в нём тянешь.',
      'Гриф над серединой стопы (~шнурки), стопы на ширине таза, носки '
          'чуть наружу.',
      'Хват на ширине плеч (замок/разнохват только если обычно так тянешь), '
          'руки прямые, лопатки над грифом.',
      'Выбрать люфт: потянуть гриф до щелчка блинов, напрячь широчайшие '
          '(«сломай гриф об колени»), грудь вверх, спина нейтральна.',
      'Тяга: «толкаю пол ногами», гриф скользит по бёдрам, таз и плечи '
          'поднимаются вместе. В локауте не переразгибаться назад.',
      'Опускание контролируемо, но без медленной эксцентрики: таз назад, '
          'гриф по бёдрам. Каждый повтор — с полной остановкой на полу '
          '(без touch-and-go).',
      'Сорвало спину в округление — подход закончен, вес не повторять.',
      'Между тяжёлыми синглами 3–5 мин полного отдыха. Видео сбоку.',
    ],
    noSpotter:
        'Страхующий не нужен: неудачную тягу можно безопасно опустить. '
        'Но без помоста/блинов-амортизаторов не бросай гриф сверху. '
        'Если зал запрещает шум — мерь 2RM (94%×2) вместо 1RM.',
    after: [
      'Бэк-офф: 70–76% нового 1RM × 3, 2 подхода — и тяга закончена.',
      'Шраги и тяжёлые тяги/гиперэкстензии в этот день пропустить.',
      'Тяга книзу 3×5 по 65–70, подтягивания 2 подхода не до отказа, '
          'икры 2×20 легко.',
      'Никаких других максимумов и интервалов в беге; за 48 ч до замера — '
          'только лёгкий бег. Сон 7–9 ч, еда за 1.5–2 ч.',
    ],
  ),
};

/// Блины на одну сторону для веса штанги (гриф 20 кг): жадный набор от
/// крупных к мелким, мельчайший блин = половина кратности зала.
List<double> platesPerSide(
  double weight, {
  double barWeight = 20,
  double increment = 2.5,
}) {
  const available = <double>[25, 20, 15, 10, 5, 2.5, 1.25, 1, 0.5, 0.25];
  final minPlate = increment > 0 ? increment / 2 : 0.25;
  var side = (weight - barWeight) / 2;
  final result = <double>[];
  for (final plate in available) {
    if (plate < minPlate) continue;
    while (side >= plate - 1e-9) {
      result.add(plate);
      side -= plate;
    }
  }
  return result;
}

String platesText(List<double> plates) =>
    plates.isEmpty ? 'гриф' : plates.map((p) => _num(p)).join('+');

String _num(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

/// Пересчёт программы под новый 1RM: рабочий 3×5 ≈ 84%, разогревы 70/83%
/// от рабочего, бэк-офф 70–76% от 1RM.
({double work, double warm1, double warm2, double backLow, double backHigh})
    recalcRow(double oneRm, double increment) {
  final work = roundToIncrement(oneRm * 0.84, increment);
  return (
    work: work,
    warm1: roundToIncrement(work * 0.70, increment),
    warm2: roundToIncrement(work * 0.83, increment),
    backLow: roundToIncrement(oneRm * 0.70, increment),
    backHigh: roundToIncrement(oneRm * 0.76, increment),
  );
}

/// Строки пересчёта для коридора результатов вокруг замера.
List<({double oneRm, double work, double warm1, double warm2, double backLow,
        double backHigh})>
    recalcTable(double result, double increment) {
  final rows = <({double oneRm, double work, double warm1, double warm2,
      double backLow, double backHigh})>[];
  for (final delta in [-5.0, -2.5, 0, 2.5, 5]) {
    final oneRm = roundToIncrement(result + delta, increment);
    if (oneRm <= 0) continue;
    final r = recalcRow(oneRm, increment);
    rows.add((
      oneRm: oneRm,
      work: r.work,
      warm1: r.warm1,
      warm2: r.warm2,
      backLow: r.backLow,
      backHigh: r.backHigh,
    ));
  }
  return rows;
}

/// Неделя следующего блока: работа и бэк-офф; null work — разгрузка/замер
/// описаны в note.
class BlockWeek {
  const BlockWeek({
    required this.week,
    required this.scheme,
    this.work,
    this.backWeight,
    this.backScheme,
    this.note = '',
  });

  final int week;
  final String scheme;
  final double? work;
  final double? backWeight;
  final String? backScheme;
  final String note;
}

/// Вариант «объём»: 4 недели 3×5 с шагом +2.5 кг и бэк-оффом 2×8…2×6,
/// 5-я — разгрузка, 6-я — повторный замер. Нужна история тренировок.
List<BlockWeek> volumeBlock(double oneRm, double increment) {
  final start = roundToIncrement(oneRm * 0.80, increment);
  final weeks = <BlockWeek>[];
  const backReps = [8, 8, 7, 6];
  for (var i = 0; i < 4; i++) {
    final work = roundToIncrement(start + 2.5 * i, increment);
    weeks.add(BlockWeek(
      week: i + 1,
      scheme: '3×5',
      work: work,
      backWeight: roundToIncrement(work - 15, increment),
      backScheme: '2×${backReps[i]}',
    ));
  }
  weeks.add(BlockWeek(
    week: 5,
    scheme: '3×5',
    work: roundToIncrement(oneRm * 0.68, increment),
    note: 'разгрузка',
  ));
  weeks.add(const BlockWeek(week: 6, scheme: 'замер', note: 'повторный замер 1RM'));
  return weeks;
}

/// Вариант «интенсивность»: 3 недели 3×3 с шагом +2.5 кг и бэк-оффом 2×6,
/// 4-я — разгрузка, 5-я — замер. Не требует истории.
List<BlockWeek> intensityBlock(double oneRm, double increment) {
  final start = roundToIncrement(oneRm * 0.86, increment);
  final weeks = <BlockWeek>[];
  for (var i = 0; i < 3; i++) {
    final work = roundToIncrement(start + 2.5 * i, increment);
    weeks.add(BlockWeek(
      week: i + 1,
      scheme: '3×3',
      work: work,
      backWeight: roundToIncrement(work - 17.5, increment),
      backScheme: '2×6',
    ));
  }
  weeks.add(BlockWeek(
    week: 4,
    scheme: '3×5',
    work: roundToIncrement(oneRm * 0.68, increment),
    note: 'разгрузка',
  ));
  weeks.add(const BlockWeek(week: 5, scheme: 'замер', note: 'замер 1RM'));
  return weeks;
}

/// Веса дерева решений: калибровка 84%, сингл 90%, попытка 1 = 96%,
/// «летит» → 98% (пропуск попытки 1), «тяжело» → 94% и стоп;
/// после попытки 1: чисто → +2 шага, продавливание → +1 шаг.
({double calibration, double single90, double attempt1, double fastNext,
        double slowNext, double cleanPlus, double grindPlus})
    decisionWeights(double target, double increment) {
  final attempt1 = roundToIncrement(target * 0.96, increment);
  final step = increment > 0 ? increment : 2.5;
  return (
    calibration: roundToIncrement(target * 0.84, increment),
    single90: roundToIncrement(target * 0.90, increment),
    attempt1: attempt1,
    fastNext: roundToIncrement(target * 0.98, increment),
    slowNext: roundToIncrement(target * 0.94, increment),
    cleanPlus: roundToIncrement(attempt1 + 2 * step, increment),
    grindPlus: roundToIncrement(attempt1 + step, increment),
  );
}

/// Минутная отметка шага лестницы: накопленный отдых + ~1 мин на подход.
List<int> ladderMinutes(List<TestWorkoutStep> steps) {
  final minutes = <int>[];
  var acc = 0.0;
  for (final s in steps) {
    minutes.add(acc.round());
    acc += s.restAfterSeconds / 60 + 1;
  }
  return minutes;
}
