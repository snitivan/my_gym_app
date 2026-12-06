import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/matrix.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';

/// Якоря из «Тренировки 2026 (3).xlsx» — как тестовые фикстуры.
const _fileAnchors = {
  'squat': 107.0,
  'bench': 85.0,
  'pulldown': 75.0,
  'deadlift': 125.0,
  'shrug': 100.0,
  'pullup': 20.0,
  'closegrip': 97.0,
};

Program _withAnchors(Program program, Map<String, double> anchors) => Program(
      id: program.id,
      name: program.name,
      weeks: program.weeks,
      restDaysAfter: program.restDaysAfter,
      description: program.description,
      days: [
        for (final day in program.days)
          ProgramDay(name: day.name, slots: [
            for (final slot in day.slots)
              ExerciseSlot(
                exercise: slot.exercise,
                scheme: slot.scheme,
                anchor: anchors[slot.exercise.id] ?? slot.anchor,
                overrides: slot.overrides,
                percentOf: slot.percentOf,
                note: slot.note,
              ),
          ]),
      ],
    );

void main() {
  group('Пресеты этапов', () {
    test('этап 1: 2 дня, 13 недель, отдых 10 дней, 7 упражнений', () {
      const p = StagePresets.stage1;
      expect(p.days.length, 2);
      expect(p.weeks, 13);
      expect(p.restDaysAfter, 10);
      expect(p.days[0].slots.length, 3); // Пн: присед, жим, тяга книзу
      expect(p.days[1].slots.length, 4); // Пт: тяга, шраги, подтягивания, жим узким
    });

    test('этап 2: 3 дня, пятничный присед ссылается на понедельничный', () {
      const p = StagePresets.stage2;
      expect(p.days.length, 3);
      final fridaySquat = p.days[2].slots[0];
      expect(fridaySquat.percentOf, isNotNull);
      expect(fridaySquat.percentOf!.dayIndex, 0);
      expect(fridaySquat.percentOf!.fraction, 0.75);
    });

    test('этап 3: 2 дня, все матричные упражнения 5×6', () {
      const p = StagePresets.stage3;
      expect(p.days.length, 2);
      for (final day in p.days) {
        for (final slot in day.slots) {
          if (slot.scheme.matrix) {
            expect(slot.scheme.sets, 5);
            expect(slot.scheme.reps, '6');
          }
        }
      }
    });

    test('без якорей расчётных весов нет (старт с чистого листа)', () {
      final week = resolveWeek(StagePresets.stage1, 1);
      for (final day in week) {
        for (final prescription in day) {
          expect(prescription.weights.every((w) => w == null), isTrue);
        }
      }
    });
  });

  group('resolveWeek: этап 1 с якорями из файла', () {
    final program = _withAnchors(StagePresets.stage1, _fileAnchors);

    test('неделя 1, понедельник', () {
      final monday = resolveWeek(program, 1)[0];
      expect(monday[0].weights, [82, 88, 97, 97, 97]); // присед
      expect(monday[1].weights, [60, 66, 75, 75, 75]); // жим
      expect(monday[2].weights, [50, 56, 65, 65, 65]); // тяга книзу
    });

    test('неделя 1, пятница', () {
      final friday = resolveWeek(program, 1)[1];
      expect(friday[0].weights, [100, 106, 115, 115, 115]); // становая
      expect(friday[1].weights, [75, 81, 90, 90, 90]); // шраги
      expect(friday[2].weights, [-5, 1, 10, 10, 10]); // подтягивания
      expect(friday[3].weights, [72, 78, 87, 87, 87]); // жим узким
    });

    test('неделя 5: жим = якорь 85 в рабочих сетах', () {
      final monday = resolveWeek(program, 5)[0];
      expect(monday[1].weights, [68, 77, 85, 85, 85]);
    });

    test('неделя 14 (расширение): жим 98', () {
      final monday = resolveWeek(program, 14)[0];
      expect(monday[1].weights, [70, 85, 98, 98, 98]);
    });
  });

  group('resolveWeek: этап 2', () {
    test('пятничный присед = 75% понедельничного (все сеты)', () {
      final program = _withAnchors(StagePresets.stage2, {'squat': 100});
      final week = resolveWeek(program, 5);
      expect(week[0][0].weights, [83, 92, 100, 100, 100]);
      expect(week[2][0].weights, [62.25, 69, 75, 75, 75]);
    });

    test('правка ячейки процентного слота важнее процента', () {
      final base = _withAnchors(StagePresets.stage2, {'squat': 100});
      final program = Program(
        id: base.id,
        name: base.name,
        weeks: base.weeks,
        days: [
          base.days[0],
          base.days[1],
          ProgramDay(name: base.days[2].name, slots: [
            ExerciseSlot(
              exercise: Exercises.squat,
              scheme: SetScheme.matrix5x5,
              percentOf: const PercentRef(dayIndex: 0, slotIndex: 0, fraction: 0.75),
              overrides: const {(5, MatrixColumn.work): 80},
            ),
            ...base.days[2].slots.skip(1),
          ]),
        ],
      );
      final week = resolveWeek(program, 5);
      expect(week[2][0].weights, [62.25, 69, 80, 80, 80]);
    });

    test('икры/пресс/вис — без расчётных весов', () {
      final program = _withAnchors(StagePresets.stage2, {'squat': 100});
      final monday = resolveWeek(program, 1)[0];
      final calf = monday.firstWhere((p) => p.slot.exercise.id == 'calf_standing');
      expect(calf.weights, [null, null]);
      final hang = monday.firstWhere((p) => p.slot.exercise.id == 'hang');
      expect(hang.weights, [null]);
    });
  });

  group('Ротация дней (комбинатор)', () {
    Program withRotation(Program p, int k) => Program(
          id: p.id,
          name: p.name,
          weeks: p.weeks,
          restDaysAfter: p.restDaysAfter,
          days: p.days,
          daysPerWeek: k,
        );

    test('3 дня → 2 дн./нед: чередование по кругу', () {
      final p = withRotation(StagePresets.stage2, 2);
      expect(effectiveDayIndices(p, 1), [0, 1]);
      expect(effectiveDayIndices(p, 2), [2, 0]);
      expect(effectiveDayIndices(p, 3), [1, 2]);
      expect(effectiveDayIndices(p, 4), [0, 1]);
    });

    test('null и >= числа дней — все дни каждую неделю', () {
      expect(effectiveDayIndices(StagePresets.stage2, 1), [0, 1, 2]);
      expect(
          effectiveDayIndices(withRotation(StagePresets.stage2, 3), 1), [0, 1, 2]);
    });

    test('resolveWeek возвращает только тренируемые дни недели', () {
      final p = withRotation(StagePresets.stage2, 2);
      final week2 = resolveWeek(p, 2);
      expect(week2.length, 2);
      expect(week2[0].first.slot.percentOf, isNotNull); // пятница
      expect(week2[1].first.slot.percentOf, isNull); // понедельник
    });

    test('процентная ссылка работает, когда день-источник не тренируется', () {
      final p = withRotation(
          _withAnchors(StagePresets.stage2, {'squat': 100}), 2);
      final week2 = resolveWeek(p, 2);
      // понедельник нед2: 76/85/92; пятничный присед = 75%: 57/63.75/69
      expect(week2[0].first.weights, [57, 63.75, 69, 69, 69]);
    });
  });

  test('правки ячеек проходят через resolveWeek', () {
    final program = _withAnchors(StagePresets.stage1, _fileAnchors);
    final withOverride = Program(
      id: program.id,
      name: program.name,
      weeks: program.weeks,
      days: [
        ProgramDay(name: program.days[0].name, slots: [
          ExerciseSlot(
            exercise: Exercises.squat,
            scheme: SetScheme.matrix5x5,
            anchor: 107,
            overrides: const {(7, MatrixColumn.warmup1): 75},
          ),
          ...program.days[0].slots.skip(1),
        ]),
        program.days[1],
      ],
    );
    final monday = resolveWeek(withOverride, 7)[0];
    expect(monday[0].weights, [75, 104, 110, 110, 110]);
  });
}
