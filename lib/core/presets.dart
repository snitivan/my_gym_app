import 'program.dart';

/// Каталог упражнений программы для начинающих («Руки Титана», этапы 1–3).
abstract final class Exercises {
  static const squat = Exercise(id: 'squat', name: 'Приседания (до параллели)');
  static const bench = Exercise(id: 'bench', name: 'Жим лёжа');
  static const pulldown = Exercise(id: 'pulldown', name: 'Тяга книзу (до груди)');
  static const deadlift = Exercise(id: 'deadlift', name: 'Становая тяга');
  static const shrug = Exercise(id: 'shrug', name: 'Шраги со штангой');
  static const pullup = Exercise(
    id: 'pullup',
    name: 'Подтягивания',
    weightMode: WeightMode.bodyweight,
  );
  static const closegrip =
      Exercise(id: 'closegrip', name: 'Жим лёжа узким (40 см) хватом');
  static const behindneck =
      Exercise(id: 'behindneck', name: 'Жим из-за головы сидя');
  static const incline =
      Exercise(id: 'incline', name: 'Жим на наклонной скамье 45°');
  static const dbrow =
      Exercise(id: 'dbrow', name: 'Тяга гантели одной рукой');
  static const calfStanding =
      Exercise(id: 'calf_standing', name: 'Подъём на носки стоя');
  static const calfSeated =
      Exercise(id: 'calf_seated', name: 'Подъём на носки сидя');
  static const crunch = Exercise(
    id: 'crunch',
    name: 'Скручивания',
    weightMode: WeightMode.bodyweight,
  );
  static const sidebend = Exercise(id: 'sidebend', name: 'Наклоны в сторону');
  static const hang = Exercise(
    id: 'hang',
    name: 'Вис на перекладине',
    weightMode: WeightMode.bodyweight,
  );
  static const dip = Exercise(
    id: 'dip',
    name: 'Отжимания на брусьях',
    weightMode: WeightMode.bodyweight,
  );
  static const seatedPress =
      Exercise(id: 'seated_press', name: 'Жим штанги сидя (с груди)');

  static const all = [
    squat,
    bench,
    pulldown,
    deadlift,
    shrug,
    pullup,
    closegrip,
    behindneck,
    incline,
    dbrow,
    calfStanding,
    calfSeated,
    crunch,
    sidebend,
    hang,
    dip,
    seatedPress,
  ];
}

/// Пресеты трёх этапов. Якоря не заданы — пользователь вводит их сам
/// (рабочий вес 5-й недели для каждого упражнения).
abstract final class StagePresets {
  static const stage1 = Program(
    id: 'stage1',
    name: 'Этап 1 — базовый (2 дня/нед, 5×5)',
    weeks: 13,
    restDaysAfter: 10,
    description:
        'Пн: присед, жим лёжа, тяга книзу. Пт: становая тяга, шраги, '
        'подтягивания, жим узким хватом. Веса — по матрице.',
    days: [
      ProgramDay(name: 'Понедельник', slots: [
        ExerciseSlot(exercise: Exercises.squat, scheme: SetScheme.matrix5x5),
        ExerciseSlot(exercise: Exercises.bench, scheme: SetScheme.matrix5x5),
        ExerciseSlot(exercise: Exercises.pulldown, scheme: SetScheme.matrix5x5),
      ]),
      ProgramDay(name: 'Пятница', slots: [
        ExerciseSlot(exercise: Exercises.deadlift, scheme: SetScheme.matrix5x5),
        ExerciseSlot(exercise: Exercises.shrug, scheme: SetScheme.matrix5x5),
        ExerciseSlot(
          exercise: Exercises.pullup,
          scheme: SetScheme.matrix5x5,
          note: 'Якорь — дополнительный вес; в начале цикла свой вес/помощь',
        ),
        ExerciseSlot(exercise: Exercises.closegrip, scheme: SetScheme.matrix5x5),
      ]),
    ],
  );

  static const stage2 = Program(
    id: 'stage2',
    name: 'Этап 2 — объёмный (3 дня/нед, 5×5)',
    weeks: 12,
    restDaysAfter: 10,
    description:
        'Пн/Ср/Пт, все базовые упражнения 5×5. Пятничный присед на 20–30% '
        'легче понедельничного. В конце каждой тренировки — вис.',
    days: [
      ProgramDay(name: 'Понедельник', slots: [
        ExerciseSlot(exercise: Exercises.squat, scheme: SetScheme.matrix5x5),
        ExerciseSlot(
          exercise: Exercises.bench,
          scheme: SetScheme.matrix5x5,
          note: 'Хват 65 см',
        ),
        ExerciseSlot(exercise: Exercises.pulldown, scheme: SetScheme.matrix5x5),
        ExerciseSlot(exercise: Exercises.behindneck, scheme: SetScheme.matrix5x5),
        ExerciseSlot(
          exercise: Exercises.calfStanding,
          scheme: SetScheme(sets: 2, reps: '20'),
          note: 'Вес неизменный',
        ),
        ExerciseSlot(
          exercise: Exercises.crunch,
          scheme: SetScheme(sets: 1, reps: '40-50'),
        ),
        ExerciseSlot(exercise: Exercises.hang, scheme: SetScheme(sets: 1, reps: 'max')),
      ]),
      ProgramDay(name: 'Среда', slots: [
        ExerciseSlot(exercise: Exercises.incline, scheme: SetScheme.matrix5x5),
        ExerciseSlot(
          exercise: Exercises.dbrow,
          scheme: SetScheme.matrix5x5,
          note: 'Для каждой руки',
        ),
        ExerciseSlot(exercise: Exercises.shrug, scheme: SetScheme.matrix5x5),
        ExerciseSlot(
          exercise: Exercises.crunch,
          scheme: SetScheme(sets: 1, reps: '40-50'),
        ),
        ExerciseSlot(
          exercise: Exercises.sidebend,
          scheme: SetScheme(sets: 1, reps: '30-40'),
          note: 'В каждую сторону',
        ),
        ExerciseSlot(exercise: Exercises.hang, scheme: SetScheme(sets: 1, reps: 'max')),
      ]),
      ProgramDay(name: 'Пятница', slots: [
        ExerciseSlot(
          exercise: Exercises.squat,
          scheme: SetScheme.matrix5x5,
          percentOf: PercentRef(dayIndex: 0, slotIndex: 0, fraction: 0.75),
          note: 'На 20–30% легче понедельничного',
        ),
        ExerciseSlot(exercise: Exercises.closegrip, scheme: SetScheme.matrix5x5),
        ExerciseSlot(
          exercise: Exercises.deadlift,
          scheme: SetScheme.matrix5x5,
          note: 'На согнутых ногах',
        ),
        ExerciseSlot(
          exercise: Exercises.calfSeated,
          scheme: SetScheme(sets: 2, reps: '20'),
          note: 'Вес неизменный',
        ),
        ExerciseSlot(
          exercise: Exercises.crunch,
          scheme: SetScheme(sets: 2, reps: '40-50'),
        ),
        ExerciseSlot(exercise: Exercises.hang, scheme: SetScheme(sets: 1, reps: 'max')),
      ]),
    ],
  );

  // В книге для этапа 3 указано «5 сетов по 6 повторений»: 2 разогревочных
  // + 3 рабочих (фраза «три разогревочных» в тексте — опечатка, 3+3≠5).
  static const stage3 = Program(
    id: 'stage3',
    name: 'Этап 3 — блиц (2 дня/нед, 5×6)',
    weeks: 12,
    restDaysAfter: 10,
    description:
        'Пн: присед, брусья, подтягивания, шраги. Пт: становая, жим лёжа, '
        'тяга книзу, жим сидя. Все ключевые упражнения 5×6.',
    days: [
      ProgramDay(name: 'Понедельник', slots: [
        ExerciseSlot(exercise: Exercises.squat, scheme: SetScheme.matrix5x6),
        ExerciseSlot(
          exercise: Exercises.dip,
          scheme: SetScheme.matrix5x6,
          note: 'При болях в плечах — жим лёжа узким хватом',
        ),
        ExerciseSlot(
          exercise: Exercises.pullup,
          scheme: SetScheme.matrix5x6,
          note: 'Ладони от себя, хват средний',
        ),
        ExerciseSlot(exercise: Exercises.shrug, scheme: SetScheme.matrix5x6),
        ExerciseSlot(
          exercise: Exercises.calfStanding,
          scheme: SetScheme(sets: 4, reps: '10-15'),
        ),
        ExerciseSlot(
          exercise: Exercises.crunch,
          scheme: SetScheme(sets: 1, reps: '40-50'),
        ),
        ExerciseSlot(
          exercise: Exercises.hang,
          scheme: SetScheme(sets: 1, reps: 'max'),
          note: 'Полотенце на перекладине',
        ),
      ]),
      ProgramDay(name: 'Пятница', slots: [
        ExerciseSlot(exercise: Exercises.deadlift, scheme: SetScheme.matrix5x6),
        ExerciseSlot(exercise: Exercises.bench, scheme: SetScheme.matrix5x6),
        ExerciseSlot(exercise: Exercises.pulldown, scheme: SetScheme.matrix5x6),
        ExerciseSlot(exercise: Exercises.seatedPress, scheme: SetScheme.matrix5x6),
        ExerciseSlot(
          exercise: Exercises.calfSeated,
          scheme: SetScheme(sets: 4, reps: '15-20'),
          note: 'Или с партнёром на спине',
        ),
        ExerciseSlot(
          exercise: Exercises.crunch,
          scheme: SetScheme(sets: 1, reps: '80-100'),
          note: 'Без отягощений',
        ),
        ExerciseSlot(
          exercise: Exercises.hang,
          scheme: SetScheme(sets: 1, reps: 'max'),
          note: 'Полотенце на перекладине',
        ),
      ]),
    ],
  );

  static const all = [stage1, stage2, stage3];
}
