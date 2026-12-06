import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/matrix.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/core/serialization.dart';

void main() {
  test('полный round-trip этапа 2 (якоря, правки, percentOf, заметки)', () {
    final original = Program(
      id: 'stage2-custom',
      name: 'Этап 2 под себя',
      weeks: 12,
      restDaysAfter: 10,
      description: 'тест',
      days: [
        for (final day in StagePresets.stage2.days)
          ProgramDay(name: day.name, slots: [
            for (final slot in day.slots)
              ExerciseSlot(
                exercise: slot.exercise,
                scheme: slot.scheme,
                anchor: slot.scheme.matrix ? 100 : null,
                overrides: slot.exercise.id == 'squat'
                    ? const {(7, MatrixColumn.warmup1): 75.5}
                    : const {},
                percentOf: slot.percentOf,
                note: slot.note,
              ),
          ]),
      ],
    );

    final restored = decodeProgram(encodeProgram(original));

    expect(restored.id, original.id);
    expect(restored.name, original.name);
    expect(restored.weeks, original.weeks);
    expect(restored.restDaysAfter, original.restDaysAfter);
    expect(restored.days.length, original.days.length);
    for (var d = 0; d < original.days.length; d++) {
      expect(restored.days[d].name, original.days[d].name);
      expect(restored.days[d].slots.length, original.days[d].slots.length);
    }
    for (var week = 1; week <= 12; week++) {
      final a = resolveWeek(original, week);
      final b = resolveWeek(restored, week);
      for (var d = 0; d < a.length; d++) {
        for (var s = 0; s < a[d].length; s++) {
          expect(b[d][s].weights, a[d][s].weights,
              reason: 'неделя $week, день $d, упражнение $s');
          expect(b[d][s].slot.note, a[d][s].slot.note);
          expect(b[d][s].slot.exercise.weightMode,
              a[d][s].slot.exercise.weightMode);
        }
      }
    }
  });

  test('daysPerWeek сохраняется и ротация работает после round-trip', () {
    final p = Program(
      id: 'rot',
      name: 'Ротация',
      weeks: 12,
      days: StagePresets.stage2.days,
      daysPerWeek: 2,
    );
    final restored = decodeProgram(encodeProgram(p));
    expect(restored.daysPerWeek, 2);
    expect(effectiveDayIndices(restored, 2), [2, 0]);
  });

  test('round-trip пресета без якорей', () {
    for (final preset in StagePresets.all) {
      final restored = decodeProgram(encodeProgram(preset));
      expect(encodeProgram(restored), encodeProgram(preset),
          reason: preset.id);
    }
  });
}
