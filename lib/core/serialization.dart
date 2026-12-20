import 'dart:convert';

import 'matrix.dart';
import 'program.dart';

Map<String, dynamic> exerciseToJson(Exercise e) => {
      'id': e.id,
      'name': e.name,
      'weightMode': e.weightMode.name,
      'increment': e.increment,
    };

Exercise exerciseFromJson(Map<String, dynamic> j) => Exercise(
      id: j['id'] as String,
      name: j['name'] as String,
      weightMode: WeightMode.values.byName(j['weightMode'] as String? ?? 'barbell'),
      increment: (j['increment'] as num?)?.toDouble() ?? 0,
    );

Map<String, dynamic> schemeToJson(SetScheme s) => {
      'sets': s.sets,
      'reps': s.reps,
      'matrix': s.matrix,
    };

SetScheme schemeFromJson(Map<String, dynamic> j) => SetScheme(
      sets: j['sets'] as int,
      reps: j['reps'] as String,
      matrix: j['matrix'] as bool? ?? false,
    );

Map<String, dynamic> slotToJson(ExerciseSlot s) => {
      'exercise': exerciseToJson(s.exercise),
      'scheme': schemeToJson(s.scheme),
      if (s.anchor != null) 'anchor': s.anchor,
      if (s.overrides.isNotEmpty)
        'overrides': [
          for (final MapEntry(key: (week, column), value: weight)
              in s.overrides.entries)
            {'week': week, 'column': column.name, 'weight': weight},
        ],
      if (s.percentOf != null)
        'percentOf': {
          'dayIndex': s.percentOf!.dayIndex,
          'slotIndex': s.percentOf!.slotIndex,
          'fraction': s.percentOf!.fraction,
        },
      if (s.note != null) 'note': s.note,
      if (s.weekOffset != 0) 'weekOffset': s.weekOffset,
      if (s.fixedWeight != null) 'fixedWeight': s.fixedWeight,
      if (s.plannedSets != null)
        'plannedSets': [
          for (final p in s.plannedSets!)
            {
              if (p.weight != null) 'weight': p.weight,
              'reps': p.reps,
              if (p.warmup) 'warmup': true,
              if (p.restSeconds != null) 'restSeconds': p.restSeconds,
            },
        ],
    };

ExerciseSlot slotFromJson(Map<String, dynamic> j) {
  final overridesJson = j['overrides'] as List<dynamic>? ?? [];
  final percentJson = j['percentOf'] as Map<String, dynamic>?;
  return ExerciseSlot(
    exercise: exerciseFromJson(j['exercise'] as Map<String, dynamic>),
    scheme: schemeFromJson(j['scheme'] as Map<String, dynamic>),
    anchor: (j['anchor'] as num?)?.toDouble(),
    overrides: {
      for (final o in overridesJson.cast<Map<String, dynamic>>())
        (
          o['week'] as int,
          MatrixColumn.values.byName(o['column'] as String)
        ): (o['weight'] as num).toDouble(),
    },
    percentOf: percentJson == null
        ? null
        : PercentRef(
            dayIndex: percentJson['dayIndex'] as int,
            slotIndex: percentJson['slotIndex'] as int,
            fraction: (percentJson['fraction'] as num).toDouble(),
          ),
    note: j['note'] as String?,
    weekOffset: (j['weekOffset'] as num?)?.toInt() ?? 0,
    fixedWeight: (j['fixedWeight'] as num?)?.toDouble(),
    plannedSets: j['plannedSets'] == null
        ? null
        : [
            for (final p
                in (j['plannedSets'] as List<dynamic>)
                    .cast<Map<String, dynamic>>())
              PlannedSet(
                weight: (p['weight'] as num?)?.toDouble(),
                reps: (p['reps'] as num).toInt(),
                warmup: p['warmup'] as bool? ?? false,
                restSeconds: (p['restSeconds'] as num?)?.toInt(),
              ),
          ],
  );
}

Map<String, dynamic> programToJson(Program p) => {
      'id': p.id,
      'name': p.name,
      'weeks': p.weeks,
      'restDaysAfter': p.restDaysAfter,
      'description': p.description,
      'days': [
        for (final day in p.days)
          {
            'name': day.name,
            if (day.weekday != null) 'weekday': day.weekday,
            if (day.hour != null) 'hour': day.hour,
            if (day.minute != null) 'minute': day.minute,
            'slots': [for (final slot in day.slots) slotToJson(slot)],
          },
      ],
    };

Program programFromJson(Map<String, dynamic> j) => Program(
      id: j['id'] as String,
      name: j['name'] as String,
      weeks: j['weeks'] as int,
      restDaysAfter: j['restDaysAfter'] as int? ?? 0,
      description: j['description'] as String? ?? '',
      days: [
        for (final day in (j['days'] as List<dynamic>).cast<Map<String, dynamic>>())
          ProgramDay(
            name: day['name'] as String,
            weekday: (day['weekday'] as num?)?.toInt(),
            hour: (day['hour'] as num?)?.toInt(),
            minute: (day['minute'] as num?)?.toInt(),
            slots: [
              for (final slot
                  in (day['slots'] as List<dynamic>).cast<Map<String, dynamic>>())
                slotFromJson(slot),
            ],
          ),
      ],
    );

String encodeProgram(Program p) => jsonEncode(programToJson(p));

Program decodeProgram(String json) =>
    programFromJson(jsonDecode(json) as Map<String, dynamic>);
