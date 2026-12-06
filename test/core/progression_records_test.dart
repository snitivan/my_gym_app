import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/progression.dart';
import 'package:my_gym_app/core/records.dart';

void main() {
  group('Прогрессия', () {
    test('все рабочие сеты выполнены → следующая неделя', () {
      expect(
        decideProgression(allWorkSetsCompleted: true),
        ProgressionAction.advanceWeek,
      );
      expect(
        decideProgression(allWorkSetsCompleted: true, consecutiveFailures: 5),
        ProgressionAction.advanceWeek,
      );
    });

    test('неудача → повтор недели', () {
      expect(
        decideProgression(allWorkSetsCompleted: false),
        ProgressionAction.repeatWeek,
      );
      expect(
        decideProgression(allWorkSetsCompleted: false, consecutiveFailures: 2),
        ProgressionAction.repeatWeek,
      );
    });

    test('3 неудачи подряд → делоад', () {
      expect(
        decideProgression(allWorkSetsCompleted: false, consecutiveFailures: 3),
        ProgressionAction.deload,
      );
    });

    test('делоад: якорь −10%', () {
      expect(deloadAnchor(100), 90);
      expect(deloadAnchor(85, fraction: 0.15), closeTo(72.25, 1e-9));
      expect(() => deloadAnchor(100, fraction: 1), throwsArgumentError);
      expect(() => deloadAnchor(100, fraction: -0.1), throwsArgumentError);
    });
  });

  group('Рекорды', () {
    test('Эпли: 1 повторение — сам вес', () {
      expect(epley1Rm(100, 1), 100);
    });

    test('Эпли: 100×5 ≈ 116.67', () {
      expect(epley1Rm(100, 5), closeTo(116.6667, 0.001));
      expect(epley1Rm(0, 5), 0);
      expect(() => epley1Rm(100, 0), throwsArgumentError);
    });

    final d = DateTime(2026, 12, 6);
    final logs = [
      SetLog(weight: 100, reps: 5, date: d),
      SetLog(weight: 110, reps: 1, date: d),
      SetLog(weight: 90, reps: 8, date: d),
    ];

    test('максимальный вес', () {
      expect(heaviestSet(logs)!.weight, 110);
      expect(heaviestSet([]), isNull);
    });

    test('при равном весе больше повторений', () {
      final tie = [
        SetLog(weight: 100, reps: 3, date: d),
        SetLog(weight: 100, reps: 5, date: d),
      ];
      expect(heaviestSet(tie)!.reps, 5);
    });

    test('лучший расчётный 1RM: 100×5 (116.7) сильнее 110×1', () {
      expect(bestEstimated1Rm(logs)!.weight, 100);
      expect(bestEstimated1Rm([]), isNull);
    });
  });
}
